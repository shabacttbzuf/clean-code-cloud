-- Correct expected drawer cash for customer collections and payroll cash disbursements.
-- The public RPC remains SECURITY INVOKER; only the aggregate implementation is private.
-- Historical closed sessions are not rewritten.
BEGIN;

CREATE OR REPLACE FUNCTION private.compute_cash_session_expected_balance(_session_id uuid)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_session public.cash_sessions%rowtype;
  v_expected numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_session FROM public.cash_sessions WHERE id = _session_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') THEN
    RAISE EXCEPTION 'Permission denied: cash.close' USING ERRCODE = '42501';
  END IF;
  IF NOT private.can_access_branch(auth.uid(), v_session.tenant_id, v_session.branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() <> v_session.cashier_id
     AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id) THEN
    RAISE EXCEPTION 'You cannot inspect this cashier session' USING ERRCODE = '42501';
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

  RETURN v_expected;
END;
$function$;

REVOKE ALL ON FUNCTION private.compute_cash_session_expected_balance(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.compute_cash_session_expected_balance(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_cash_session_expected_balance(_session_id uuid)
RETURNS numeric
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_session public.cash_sessions%rowtype;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_session FROM public.cash_sessions WHERE id = _session_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') THEN
    RAISE EXCEPTION 'Permission denied: cash.close' USING ERRCODE = '42501';
  END IF;
  IF NOT private.can_access_branch(auth.uid(), v_session.tenant_id, v_session.branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() <> v_session.cashier_id
     AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id) THEN
    RAISE EXCEPTION 'You cannot inspect this cashier session' USING ERRCODE = '42501';
  END IF;

  RETURN private.compute_cash_session_expected_balance(v_session.id);
END;
$function$;

REVOKE ALL ON FUNCTION public.get_cash_session_expected_balance(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_cash_session_expected_balance(uuid) TO authenticated, service_role;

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

  v_expected := private.compute_cash_session_expected_balance(v_session.id);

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
