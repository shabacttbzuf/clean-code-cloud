-- Link ordinary cash expenses to their originating open cash session.
-- Payroll disbursements remain in the dedicated payroll ledger and are not double-counted.
BEGIN;

-- Reuse the existing payment_method/cash_session_id columns and FK. The old
-- constraint only permitted those fields for payroll-linked rows.
ALTER TABLE public.expenses
  DROP CONSTRAINT expenses_payroll_payment_details_check,
  ADD CONSTRAINT expenses_payroll_payment_details_check CHECK (
    (payroll_run_id IS NULL AND (
      (payment_method IS NULL AND cash_session_id IS NULL AND payment_reference IS NULL)
      OR (payment_method = 'cash' AND cash_session_id IS NOT NULL AND branch_id IS NOT NULL AND payment_reference IS NULL)
      OR (payment_method IN ('card', 'transfer') AND cash_session_id IS NULL)
    ))
    OR (payroll_run_id IS NOT NULL AND payment_method = 'cash'
        AND cash_session_id IS NOT NULL AND payment_reference IS NULL)
    OR (payroll_run_id IS NOT NULL AND payment_method IN ('card', 'transfer')
        AND cash_session_id IS NULL AND payment_reference IS NOT NULL)
  );

CREATE INDEX IF NOT EXISTS expenses_cash_session_reconciliation_idx
  ON public.expenses (tenant_id, branch_id, cash_session_id)
  WHERE payroll_run_id IS NULL AND payment_method = 'cash' AND cash_session_id IS NOT NULL;

CREATE OR REPLACE FUNCTION private.create_expense_idempotent(
  _tenant_id uuid, _branch_id uuid, _user_id uuid, _amount numeric,
  _category_id uuid, _description text, _paid_at date, _idempotency_key uuid,
  _payment_method public.payment_method, _cash_session_id uuid
)
RETURNS public.expenses
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_expense_id uuid := gen_random_uuid();
  v_expense public.expenses;
  v_session public.cash_sessions%rowtype;
BEGIN
  IF v_actor_id IS NULL OR _user_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Expense creator must match the authenticated user' USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL OR _payment_method IS NULL
     OR _payment_method NOT IN ('cash', 'card', 'transfer') THEN
    RAISE EXCEPTION 'Expense idempotency key and supported payment method are required' USING ERRCODE = '22023';
  END IF;
  IF _tenant_id IS NULL OR _amount IS NULL OR _amount <= 0
     OR _amount::text IN ('NaN', 'Infinity', '-Infinity') OR _paid_at IS NULL THEN
    RAISE EXCEPTION 'Invalid expense amount or date' USING ERRCODE = '22023';
  END IF;
  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'expenses.create')
    OR public.has_permission(v_actor_id, _tenant_id, 'expenses.manage')
  ) THEN
    RAISE EXCEPTION 'Missing expense create permission' USING ERRCODE = '42501';
  END IF;

  IF _branch_id IS NOT NULL THEN
    IF NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id)
       OR NOT EXISTS (SELECT 1 FROM public.branches b WHERE b.id = _branch_id AND b.tenant_id = _tenant_id) THEN
      RAISE EXCEPTION 'Expense branch is outside the authenticated user scope' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT private.can_manage_expenses(v_actor_id, _tenant_id)
     OR NOT private.can_access_creator_company(_tenant_id, v_actor_id) THEN
    RAISE EXCEPTION 'Company-wide expense is outside the authenticated user scope' USING ERRCODE = '42501';
  END IF;

  IF _payment_method = 'cash' THEN
    IF _branch_id IS NULL OR _cash_session_id IS NULL THEN
      RAISE EXCEPTION 'Cash expenses require a branch and an open cash session' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_session FROM public.cash_sessions
     WHERE id = _cash_session_id AND tenant_id = _tenant_id AND branch_id = _branch_id
     FOR UPDATE;
    IF NOT FOUND OR v_session.status <> 'open' THEN
      RAISE EXCEPTION 'Cash session is not open for this expense branch' USING ERRCODE = '55000';
    END IF;
    IF v_session.cashier_id <> v_actor_id
       AND NOT private.is_tenant_admin(v_actor_id, _tenant_id)
       AND NOT public.is_super_owner(v_actor_id) THEN
      RAISE EXCEPTION 'Cannot record an expense against another cashier session' USING ERRCODE = '42501';
    END IF;
  ELSIF _cash_session_id IS NOT NULL THEN
    RAISE EXCEPTION 'Non-cash expenses cannot reference a cash session' USING ERRCODE = '22023';
  END IF;

  IF _category_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.expense_categories ec WHERE ec.id = _category_id AND ec.tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Expense category does not belong to this tenant' USING ERRCODE = '23503';
  END IF;

  v_request_hash := private.expense_request_hash(
    _tenant_id, _branch_id, _user_id, _amount, _category_id, _description, _paid_at
  ) || ':' || encode(extensions.digest(convert_to(jsonb_build_object(
    'payment_method', _payment_method,
    'cash_session_id', _cash_session_id
  )::text, 'UTF8'), 'sha256'), 'hex');

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':expense:' || _user_id::text || ':' || _idempotency_key::text, 0
  ));
  SELECT e.* INTO v_expense FROM public.expenses e
   WHERE e.tenant_id = _tenant_id AND e.user_id = _user_id AND e.idempotency_key = _idempotency_key
   FOR UPDATE;
  IF FOUND THEN
    IF v_expense.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Expense idempotency key was already used with a different request' USING ERRCODE = '22023';
    END IF;
    RETURN v_expense;
  END IF;

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.expenses.insert', v_expense_id);
  INSERT INTO public.expenses (
    id, tenant_id, branch_id, user_id, amount, category_id, description, paid_at,
    payment_method, cash_session_id
  ) VALUES (
    v_expense_id, _tenant_id, _branch_id, _user_id, _amount, _category_id,
    NULLIF(btrim(_description), ''), _paid_at, _payment_method, _cash_session_id
  ) RETURNING * INTO v_expense;

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.expenses', v_expense.id);
  UPDATE public.expenses e SET idempotency_key = _idempotency_key, idempotency_hash = v_request_hash
   WHERE e.id = v_expense.id AND e.tenant_id = _tenant_id AND e.user_id = _user_id
  RETURNING e.* INTO v_expense;
  IF NOT FOUND THEN RAISE EXCEPTION 'Could not persist expense idempotency key' USING ERRCODE = '40001'; END IF;
  RETURN v_expense;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_expense_idempotent(
  _tenant_id uuid, _branch_id uuid, _user_id uuid, _amount numeric,
  _category_id uuid, _description text, _paid_at date, _idempotency_key uuid,
  _payment_method public.payment_method, _cash_session_id uuid
)
RETURNS public.expenses
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_expense_idempotent($1,$2,$3,$4,$5,$6,$7,$8,$9,$10);
$function$;
REVOKE ALL ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid,public.payment_method,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.get_cash_session_expected(_session_id uuid)
RETURNS numeric
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_session public.cash_sessions%rowtype;
  v_expected numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  SELECT * INTO v_session FROM public.cash_sessions WHERE id = _session_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002'; END IF;
  IF v_session.status <> 'open' THEN RAISE EXCEPTION 'Cash session is already closed' USING ERRCODE = '55000'; END IF;
  IF NOT public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') THEN
    RAISE EXCEPTION 'Permission denied: cash.close' USING ERRCODE = '42501';
  END IF;
  IF NOT private.can_access_branch(auth.uid(), v_session.tenant_id, v_session.branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() <> v_session.cashier_id
     AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id)
     AND NOT public.is_super_owner(auth.uid()) THEN
    RAISE EXCEPTION 'You cannot view this cashier session balance' USING ERRCODE = '42501';
  END IF;
  SELECT round(
      v_session.opening_balance
      + coalesce((SELECT sum(p.amount) FROM public.payments p JOIN public.sales s ON s.id = p.sale_id
        WHERE s.session_id = v_session.id AND s.tenant_id = v_session.tenant_id
          AND s.status IN ('completed','refunded') AND p.method = 'cash'), 0)
      - coalesce((SELECT sum(r.total) FROM public.sale_refunds r
        WHERE r.cash_session_id = v_session.id AND r.tenant_id = v_session.tenant_id AND r.refund_method = 'cash'), 0)
      - coalesce((SELECT sum(sp.amount) FROM public.supplier_payments sp
        WHERE sp.cash_session_id = v_session.id AND sp.tenant_id = v_session.tenant_id
          AND sp.branch_id = v_session.branch_id AND sp.payment_method = 'cash'), 0)
      + coalesce((SELECT sum(cp.amount) FROM public.customer_payments cp
        WHERE cp.cash_session_id = v_session.id AND cp.tenant_id = v_session.tenant_id
          AND cp.branch_id = v_session.branch_id AND cp.method = 'cash'), 0)
      - coalesce((SELECT sum(pr.total_net) FROM public.payroll_runs pr
        WHERE pr.cash_session_id = v_session.id AND pr.tenant_id = v_session.tenant_id
          AND pr.branch_id = v_session.branch_id AND pr.status = 'paid' AND pr.payment_method = 'cash'), 0)
      - coalesce((SELECT sum(e.amount) FROM public.expenses e
        WHERE e.cash_session_id = v_session.id AND e.tenant_id = v_session.tenant_id
          AND e.branch_id = v_session.branch_id AND e.payment_method = 'cash'
          AND e.payroll_run_id IS NULL), 0),
      2
    ) INTO v_expected;
  RETURN v_expected;
END;
$function$;
REVOKE ALL ON FUNCTION private.get_cash_session_expected(uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION private.get_cash_session_expected(uuid) TO authenticated;

-- Disable the legacy eight-argument entry point: it cannot classify the
-- payment method/session and would bypass the cash reconciliation ledger.
REVOKE ALL ON FUNCTION private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_cash_session_expected(_session_id uuid)
RETURNS numeric LANGUAGE sql SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$ SELECT private.get_cash_session_expected(_session_id); $function$;
REVOKE ALL ON FUNCTION public.get_cash_session_expected(uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_cash_session_expected(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.close_cash_session(_session_id uuid, _closing_balance numeric)
RETURNS public.cash_sessions
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_session public.cash_sessions%rowtype;
  v_expected numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF _closing_balance IS NULL OR _closing_balance < 0 OR _closing_balance = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Closing balance must be zero or greater' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_session FROM public.cash_sessions WHERE id = _session_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') THEN
    RAISE EXCEPTION 'Permission denied: cash.close' USING ERRCODE = '42501';
  END IF;
  IF v_session.status <> 'open' THEN RAISE EXCEPTION 'Cash session is already closed' USING ERRCODE = '55000'; END IF;
  IF NOT private.can_access_branch(auth.uid(), v_session.tenant_id, v_session.branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() <> v_session.cashier_id
     AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id)
     AND NOT public.is_super_owner(auth.uid()) THEN
    RAISE EXCEPTION 'You cannot close this cashier session' USING ERRCODE = '42501';
  END IF;
  SELECT round(
      v_session.opening_balance
      + coalesce((SELECT sum(p.amount) FROM public.payments p JOIN public.sales s ON s.id = p.sale_id
        WHERE s.session_id = v_session.id AND s.tenant_id = v_session.tenant_id
          AND s.status IN ('completed','refunded') AND p.method = 'cash'), 0)
      - coalesce((SELECT sum(r.total) FROM public.sale_refunds r
        WHERE r.cash_session_id = v_session.id AND r.tenant_id = v_session.tenant_id AND r.refund_method = 'cash'), 0)
      - coalesce((SELECT sum(sp.amount) FROM public.supplier_payments sp
        WHERE sp.cash_session_id = v_session.id AND sp.tenant_id = v_session.tenant_id
          AND sp.branch_id = v_session.branch_id AND sp.payment_method = 'cash'), 0)
      + coalesce((SELECT sum(cp.amount) FROM public.customer_payments cp
        WHERE cp.cash_session_id = v_session.id AND cp.tenant_id = v_session.tenant_id AND cp.branch_id = v_session.branch_id
          AND cp.method = 'cash'), 0)
      - coalesce((SELECT sum(pr.total_net) FROM public.payroll_runs pr
        WHERE pr.cash_session_id = v_session.id AND pr.tenant_id = v_session.tenant_id AND pr.branch_id = v_session.branch_id
          AND pr.status = 'paid' AND pr.payment_method = 'cash'), 0)
      - coalesce((SELECT sum(e.amount) FROM public.expenses e
        WHERE e.cash_session_id = v_session.id AND e.tenant_id = v_session.tenant_id AND e.branch_id = v_session.branch_id
          AND e.payment_method = 'cash' AND e.payroll_run_id IS NULL), 0),
      2
    ) INTO v_expected;
  UPDATE public.cash_sessions SET status = 'closed', closing_balance = _closing_balance,
    expected_cash = v_expected, cash_difference = round(_closing_balance - v_expected, 2),
    closed_at = now(), updated_at = now()
   WHERE id = v_session.id RETURNING * INTO v_session;
  RETURN v_session;
END;
$function$;

COMMIT;
