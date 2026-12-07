-- Serialize cash payroll disbursements with cash-session close operations.
-- This prevents a payroll expense from being recorded against a session after it closes.
BEGIN;

CREATE OR REPLACE FUNCTION private.mark_payroll_paid(_tenant_id uuid, _run_id uuid, _payment_method payment_method, _cash_session_id uuid, _payment_reference text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_run public.payroll_runs%rowtype;
  v_session public.cash_sessions%ROWTYPE;
  v_reference text := nullif(btrim(_payment_reference), '');
  v_expense_category_id uuid;
  v_expense_id uuid;
  v_expense_amount numeric;
  v_expense_method public.payment_method;
  v_expense_session_id uuid;
  v_expense_reference text;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.has_permission(v_actor, _tenant_id, 'payroll.approve') THEN
    RAISE EXCEPTION 'Permission denied: payroll.approve' USING ERRCODE = '42501';
  END IF;
  IF _payment_method NOT IN ('cash', 'card', 'transfer') THEN
    RAISE EXCEPTION 'Unsupported payroll payment method' USING ERRCODE = '22023';
  END IF;
  IF v_reference IS NOT NULL AND length(v_reference) > 120 THEN
    RAISE EXCEPTION 'Payment reference is too long' USING ERRCODE = '22023';
  END IF;
  IF _payment_method IN ('card', 'transfer') AND v_reference IS NULL THEN
    RAISE EXCEPTION 'A payment reference is required for card and bank transfer payments' USING ERRCODE = '22023';
  END IF;
  IF _payment_method <> 'cash' AND _cash_session_id IS NOT NULL THEN
    RAISE EXCEPTION 'Only cash payroll payments may use a cash session' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_run
    FROM public.payroll_runs
   WHERE id = _run_id
     AND tenant_id = _tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payroll run not found in this tenant' USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_payroll_run_record(_tenant_id, _run_id) THEN
    RAISE EXCEPTION 'Payroll run access denied' USING ERRCODE = '42501';
  END IF;

  IF v_run.status = 'paid' THEN
    IF v_run.payment_method = _payment_method
       AND v_run.cash_session_id IS NOT DISTINCT FROM _cash_session_id
       AND v_run.payment_reference IS NOT DISTINCT FROM v_reference THEN
      SELECT e.id INTO v_expense_id
        FROM public.expenses e
       WHERE e.tenant_id = _tenant_id
         AND e.payroll_run_id = _run_id;
      RETURN jsonb_build_object(
        'run_id', v_run.id,
        'status', v_run.status,
        'paid_at', v_run.paid_at,
        'expense_id', v_expense_id,
        'already_paid', true
      );
    END IF;
    RAISE EXCEPTION 'Payroll run has already been paid with different payment details'
      USING ERRCODE = '55000';
  END IF;

  IF v_run.status <> 'approved' THEN
    RAISE EXCEPTION 'Only an approved payroll run can be paid' USING ERRCODE = '55000';
  END IF;
  PERFORM private.assert_payroll_run_reconciled(_tenant_id, _run_id);
  IF v_run.total_net IS NULL OR v_run.total_net <= 0 OR v_run.total_net::text IN ('NaN', 'Infinity', '-Infinity') THEN
    RAISE EXCEPTION 'Payroll net amount must be greater than zero' USING ERRCODE = '22023';
  END IF;

  IF _payment_method = 'cash' THEN
    IF v_run.branch_id IS NULL OR _cash_session_id IS NULL THEN
      RAISE EXCEPTION 'Cash payroll payments require a branch-specific open cash session' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_session
      FROM public.cash_sessions cs
     WHERE cs.id = _cash_session_id
       AND cs.tenant_id = _tenant_id
       AND cs.branch_id = v_run.branch_id
     FOR UPDATE;
    IF NOT FOUND OR v_session.status <> 'open' THEN
      RAISE EXCEPTION 'Cash session is not open for this payroll branch' USING ERRCODE = '55000';
    END IF;
    IF v_session.cashier_id IS DISTINCT FROM v_actor
       AND NOT private.is_tenant_admin(v_actor, _tenant_id)
       AND NOT public.is_super_owner(v_actor) THEN
      RAISE EXCEPTION 'Cannot use another cashier session for payroll disbursement' USING ERRCODE = '42501';
    END IF;
  END IF;

  INSERT INTO public.expense_categories (tenant_id, name, sort_order)
  VALUES (_tenant_id, 'الرواتب والأجور', 0)
  ON CONFLICT (tenant_id, name) DO NOTHING;

  SELECT ec.id INTO v_expense_category_id
    FROM public.expense_categories ec
   WHERE ec.tenant_id = _tenant_id
     AND ec.name = 'الرواتب والأجور';

  INSERT INTO public.expenses (
    tenant_id, branch_id, category_id, user_id, amount, description, paid_at,
    payroll_run_id, payment_method, cash_session_id, payment_reference
  ) VALUES (
    _tenant_id, v_run.branch_id, v_expense_category_id, v_actor, v_run.total_net,
    format('صرف رواتب شهر %s/%s', lpad(v_run.period_month::text, 2, '0'), v_run.period_year),
    current_date, v_run.id, _payment_method, _cash_session_id, v_reference
  )
  ON CONFLICT (tenant_id, payroll_run_id) WHERE payroll_run_id IS NOT NULL
  DO NOTHING
  RETURNING id INTO v_expense_id;

  IF v_expense_id IS NULL THEN
    SELECT e.id, e.amount, e.payment_method, e.cash_session_id, e.payment_reference
      INTO v_expense_id, v_expense_amount, v_expense_method,
           v_expense_session_id, v_expense_reference
      FROM public.expenses e
     WHERE e.tenant_id = _tenant_id
       AND e.payroll_run_id = _run_id
     FOR UPDATE;
    IF NOT FOUND
       OR v_expense_amount IS DISTINCT FROM v_run.total_net
       OR v_expense_method IS DISTINCT FROM _payment_method
       OR v_expense_session_id IS DISTINCT FROM _cash_session_id
       OR v_expense_reference IS DISTINCT FROM v_reference THEN
      RAISE EXCEPTION 'Existing payroll expense does not match the requested disbursement'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  UPDATE public.payroll_runs
     SET status = 'paid',
         paid_at = now(),
         paid_by = v_actor,
         payment_method = _payment_method,
         payment_reference = v_reference,
         cash_session_id = _cash_session_id,
         updated_at = now()
   WHERE id = v_run.id
     AND tenant_id = v_run.tenant_id;

  RETURN jsonb_build_object(
    'run_id', v_run.id,
    'status', 'paid',
    'paid_at', now(),
    'expense_id', v_expense_id,
    'already_paid', false
  );
END;
$function$


COMMIT;
