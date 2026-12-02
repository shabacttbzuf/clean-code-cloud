-- Record the actual payroll disbursement atomically with the paid state.
-- Cash disbursements are included in cash-session close calculations.
BEGIN;

-- One authoritative reconciliation check is shared by the RPC and trigger,
-- preventing both normal and direct status updates from paying corrupt runs.
CREATE OR REPLACE FUNCTION private.assert_payroll_run_reconciled(
  _tenant_id uuid,
  _run_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_run public.payroll_runs%rowtype;
  v_item_count integer;
  v_items_gross numeric;
  v_items_net numeric;
  v_items_bonuses numeric;
  v_items_deductions numeric;
  v_invalid_items integer;
BEGIN
  SELECT * INTO v_run
    FROM public.payroll_runs
   WHERE id = _run_id
     AND tenant_id = _tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payroll run not found in the requested tenant'
      USING ERRCODE = 'P0002';
  END IF;

  SELECT count(*)::integer,
         round(coalesce(sum(pi.gross), 0), 2),
         round(coalesce(sum(pi.net), 0), 2),
         round(coalesce(sum(pi.bonuses_total), 0), 2),
         round(coalesce(sum(pi.deductions_total), 0), 2),
         count(*) FILTER (
           WHERE round(pi.net, 2) IS DISTINCT FROM round(pi.gross - pi.deductions_total, 2)
         )::integer
    INTO v_item_count, v_items_gross, v_items_net,
         v_items_bonuses, v_items_deductions, v_invalid_items
  FROM public.payroll_items pi
  WHERE pi.payroll_run_id = _run_id
    AND pi.tenant_id = _tenant_id;

  IF v_item_count = 0 THEN
    RAISE EXCEPTION 'Payroll cannot be paid without employee item snapshots'
      USING ERRCODE = '23514';
  END IF;

  IF v_items_gross IS DISTINCT FROM round(v_run.total_gross, 2)
     OR v_items_net IS DISTINCT FROM round(v_run.total_net, 2)
     OR v_items_bonuses IS DISTINCT FROM round(v_run.total_bonuses, 2)
     OR v_items_deductions IS DISTINCT FROM round(v_run.total_deductions, 2)
     OR v_invalid_items > 0 THEN
    RAISE EXCEPTION 'Payroll totals must reconcile with employee snapshots before payment'
      USING ERRCODE = '23514';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION private.assert_payroll_run_reconciled(uuid, uuid)
  FROM PUBLIC, anon, authenticated, service_role;

ALTER TABLE public.payroll_runs
  ADD COLUMN paid_by uuid,
  ADD COLUMN payment_method public.payment_method,
  ADD COLUMN payment_reference text,
  ADD COLUMN cash_session_id uuid;

ALTER TABLE public.payroll_runs
  ADD CONSTRAINT payroll_runs_paid_by_fkey
    FOREIGN KEY (paid_by) REFERENCES auth.users(id) ON DELETE RESTRICT,
  ADD CONSTRAINT payroll_runs_cash_session_scope_fkey
    FOREIGN KEY (cash_session_id, tenant_id, branch_id)
    REFERENCES public.cash_sessions(id, tenant_id, branch_id) ON DELETE RESTRICT,
  ADD CONSTRAINT payroll_runs_payment_method_check
    CHECK (payment_method IS NULL OR payment_method IN ('cash', 'card', 'transfer')),
  ADD CONSTRAINT payroll_runs_payment_reference_length
    CHECK (payment_reference IS NULL OR length(payment_reference) <= 120);

CREATE OR REPLACE FUNCTION private.guard_payroll_paid_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_session public.cash_sessions%rowtype;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status = 'paid' THEN
      RAISE EXCEPTION 'Payroll runs must be approved and paid through the validated payment flow'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.status = 'paid' THEN
    IF NEW.status IS DISTINCT FROM OLD.status
       OR NEW.paid_at IS DISTINCT FROM OLD.paid_at
       OR NEW.paid_by IS DISTINCT FROM OLD.paid_by
       OR NEW.payment_method IS DISTINCT FROM OLD.payment_method
       OR NEW.payment_reference IS DISTINCT FROM OLD.payment_reference
       OR NEW.cash_session_id IS DISTINCT FROM OLD.cash_session_id THEN
      RAISE EXCEPTION 'Paid payroll history is immutable; record a compensating transaction instead'
        USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.status = 'paid' THEN
    IF OLD.status <> 'approved' THEN
      RAISE EXCEPTION 'Only an approved payroll run can be paid'
        USING ERRCODE = '55000';
    END IF;
    PERFORM private.assert_payroll_run_reconciled(NEW.tenant_id, NEW.id);
    IF auth.uid() IS NULL OR NEW.paid_by IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'Payroll payment actor must match the authenticated user'
        USING ERRCODE = '42501';
    END IF;
    IF NOT public.has_permission(auth.uid(), NEW.tenant_id, 'payroll.approve') THEN
      RAISE EXCEPTION 'Permission denied: payroll.approve'
        USING ERRCODE = '42501';
    END IF;
    IF NEW.paid_at IS NULL OR NEW.payment_method IS NULL THEN
      RAISE EXCEPTION 'Payroll payment timestamp and method are required'
        USING ERRCODE = '22023';
    END IF;

    IF NEW.payment_method = 'cash' THEN
      IF NEW.branch_id IS NULL OR NEW.cash_session_id IS NULL THEN
        RAISE EXCEPTION 'Cash payroll payments require a branch-specific open cash session'
          USING ERRCODE = '22023';
      END IF;

      SELECT * INTO v_session
        FROM public.cash_sessions
       WHERE id = NEW.cash_session_id
         AND tenant_id = NEW.tenant_id
         AND branch_id = NEW.branch_id
       FOR UPDATE;

      IF NOT FOUND OR v_session.status <> 'open' THEN
        RAISE EXCEPTION 'Payroll cash session is not open for this branch'
          USING ERRCODE = '55000';
      END IF;
      IF v_session.cashier_id <> auth.uid()
         AND NOT private.is_tenant_admin(auth.uid(), NEW.tenant_id)
         AND NOT public.is_super_owner(auth.uid()) THEN
        RAISE EXCEPTION 'You cannot use another cashier cash session'
          USING ERRCODE = '42501';
      END IF;
      IF NOT private.can_access_branch(auth.uid(), NEW.tenant_id, NEW.branch_id) THEN
        RAISE EXCEPTION 'Payroll branch access denied'
          USING ERRCODE = '42501';
      END IF;
      IF NEW.payment_reference IS NOT NULL AND length(NEW.payment_reference) > 120 THEN
        RAISE EXCEPTION 'Payment reference is too long'
          USING ERRCODE = '22023';
      END IF;
    ELSIF NEW.payment_method IN ('card', 'transfer') THEN
      IF NEW.cash_session_id IS NOT NULL OR nullif(btrim(NEW.payment_reference), '') IS NULL THEN
        RAISE EXCEPTION 'Non-cash payroll payments require a reference and cannot use a cash session'
          USING ERRCODE = '22023';
      END IF;
    ELSE
      RAISE EXCEPTION 'Unsupported payroll payment method'
        USING ERRCODE = '22023';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER payroll_runs_guard_paid_transition
BEFORE INSERT OR UPDATE OF status, paid_at, paid_by, payment_method, payment_reference, cash_session_id
ON public.payroll_runs
FOR EACH ROW
EXECUTE FUNCTION private.guard_payroll_paid_transition();

CREATE OR REPLACE FUNCTION private.mark_payroll_paid(
  _tenant_id uuid,
  _run_id uuid,
  _payment_method public.payment_method,
  _cash_session_id uuid,
  _payment_reference text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_run public.payroll_runs%rowtype;
  v_reference text := nullif(btrim(_payment_reference), '');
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
    IF v_run.paid_by = v_actor
       AND v_run.payment_method = _payment_method
       AND v_run.cash_session_id IS NOT DISTINCT FROM _cash_session_id
       AND v_run.payment_reference IS NOT DISTINCT FROM v_reference THEN
      RETURN jsonb_build_object(
        'run_id', v_run.id,
        'status', v_run.status,
        'paid_at', v_run.paid_at,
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
  IF v_run.total_net IS NULL OR v_run.total_net <= 0 OR v_run.total_net = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Payroll net amount must be greater than zero' USING ERRCODE = '22023';
  END IF;

  IF _payment_method = 'cash' THEN
    IF v_run.branch_id IS NULL OR _cash_session_id IS NULL THEN
      RAISE EXCEPTION 'Cash payroll payments require a branch-specific open cash session' USING ERRCODE = '22023';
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
    'already_paid', false
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_payroll_paid(
  _tenant_id uuid,
  _run_id uuid,
  _payment_method public.payment_method,
  _cash_session_id uuid,
  _payment_reference text
)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.mark_payroll_paid(
    _tenant_id, _run_id, _payment_method, _cash_session_id, _payment_reference
  );
$function$;

REVOKE ALL ON FUNCTION private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)
  TO authenticated;

REVOKE ALL ON FUNCTION public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)
  TO authenticated;

CREATE OR REPLACE FUNCTION private.close_cash_session(
  _session_id uuid,
  _closing_balance numeric
)
RETURNS public.cash_sessions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_session public.cash_sessions%rowtype;
  v_expected numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF _closing_balance IS NULL OR _closing_balance < 0 OR _closing_balance = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Closing balance must be zero or greater' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_session
    FROM public.cash_sessions
   WHERE id = _session_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') THEN
    RAISE EXCEPTION 'Permission denied: cash.close' USING ERRCODE = '42501';
  END IF;
  IF v_session.status <> 'open' THEN
    RAISE EXCEPTION 'Cash session is already closed' USING ERRCODE = '55000';
  END IF;
  IF NOT private.can_access_branch(auth.uid(), v_session.tenant_id, v_session.branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() <> v_session.cashier_id
     AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id) THEN
    RAISE EXCEPTION 'You cannot close this cashier session' USING ERRCODE = '42501';
  END IF;

  SELECT round(
      v_session.opening_balance
      + coalesce((SELECT sum(p.amount) FROM public.payments p
        JOIN public.sales s ON s.id = p.sale_id
        WHERE s.session_id = v_session.id AND s.tenant_id = v_session.tenant_id
          AND s.status IN ('completed','refunded') AND p.method = 'cash'), 0)
      - coalesce((SELECT sum(r.total) FROM public.sale_refunds r
        WHERE r.cash_session_id = v_session.id AND r.tenant_id = v_session.tenant_id
          AND r.refund_method = 'cash'), 0)
      - coalesce((SELECT sum(sp.amount) FROM public.supplier_payments sp
        WHERE sp.cash_session_id = v_session.id AND sp.tenant_id = v_session.tenant_id
          AND sp.branch_id = v_session.branch_id AND sp.payment_method = 'cash'), 0)
      + coalesce((SELECT sum(cp.amount) FROM public.customer_payments cp
        WHERE cp.cash_session_id = v_session.id AND cp.tenant_id = v_session.tenant_id
          AND cp.branch_id = v_session.branch_id AND cp.method = 'cash'), 0)
      - coalesce((SELECT sum(pr.total_net) FROM public.payroll_runs pr
        WHERE pr.cash_session_id = v_session.id AND pr.tenant_id = v_session.tenant_id
          AND pr.branch_id = v_session.branch_id AND pr.status = 'paid'
          AND pr.payment_method = 'cash'), 0),
      2
    ) INTO v_expected;

  UPDATE public.cash_sessions
     SET status = 'closed',
         closing_balance = _closing_balance,
         expected_cash = v_expected,
         cash_difference = round(_closing_balance - v_expected, 2),
         closed_at = now(),
         updated_at = now()
   WHERE id = v_session.id
  RETURNING * INTO v_session;

  RETURN v_session;
END;
$function$;

COMMIT;
