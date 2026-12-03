-- Harden cash session preview/close Super Owner checks and ensure no
-- authenticated-callable SECURITY DEFINER functions remain exposed in public.
BEGIN;

CREATE OR REPLACE FUNCTION private.get_cash_session_expected(_session_id uuid)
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

  SELECT * INTO v_session
    FROM public.cash_sessions
   WHERE id = _session_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002';
  END IF;
  IF v_session.status <> 'open' THEN
    RAISE EXCEPTION 'Cash session is already closed' USING ERRCODE = '55000';
  END IF;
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

REVOKE ALL ON FUNCTION private.get_cash_session_expected(uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION private.get_cash_session_expected(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_cash_session_expected(_session_id uuid)
RETURNS numeric
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.get_cash_session_expected(_session_id);
$function$;

REVOKE ALL ON FUNCTION public.get_cash_session_expected(uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_cash_session_expected(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.close_cash_session(
  _session_id uuid,
  _closing_balance numeric
)
RETURNS public.cash_sessions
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
     AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id)
     AND NOT public.is_super_owner(auth.uid()) THEN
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

CREATE OR REPLACE FUNCTION private.create_tenant_with_owner(
  _name text,
  _currency text,
  _tax_rate numeric
)
RETURNS public.tenants
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_tenant public.tenants%ROWTYPE;
  v_profile_rows integer;
  v_name text := btrim(COALESCE(_name, ''));
  v_currency text := upper(btrim(COALESCE(_currency, '')));
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF length(v_name) < 2 OR length(v_name) > 100 THEN
    RAISE EXCEPTION 'Tenant name must contain 2 to 100 characters'
      USING ERRCODE = '22023';
  END IF;

  IF v_currency !~ '^[A-Z]{3,5}$' THEN
    RAISE EXCEPTION 'Currency code must contain 3 to 5 uppercase letters'
      USING ERRCODE = '22023';
  END IF;

  IF _tax_rate IS NULL OR _tax_rate < 0 OR _tax_rate > 100 THEN
    RAISE EXCEPTION 'Tax rate must be between 0 and 100'
      USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.user_roles WHERE user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'This account already belongs to a tenant'
      USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.tenants (name, currency, tax_rate, owner_id)
  VALUES (v_name, v_currency, _tax_rate, v_user_id)
  RETURNING * INTO v_tenant;

  INSERT INTO public.companies (tenant_id, name)
  VALUES (v_tenant.id, v_tenant.name);

  INSERT INTO public.user_roles (user_id, tenant_id, role)
  VALUES (v_user_id, v_tenant.id, 'owner');

  UPDATE public.profiles
     SET tenant_id = v_tenant.id,
         branch_id = NULL
   WHERE id = v_user_id;

  GET DIAGNOSTICS v_profile_rows = ROW_COUNT;
  IF v_profile_rows = 0 THEN
    RAISE EXCEPTION 'Profile row is missing for the authenticated user'
      USING ERRCODE = 'P0002';
  END IF;

  RETURN v_tenant;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_tenant_with_owner(text, text, numeric) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION private.create_tenant_with_owner(text, text, numeric) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_tenant_with_owner(
  _name text,
  _currency text,
  _tax_rate numeric
)
RETURNS public.tenants
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_tenant_with_owner(_name, _currency, _tax_rate);
$function$;

REVOKE ALL ON FUNCTION public.create_tenant_with_owner(text, text, numeric) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.create_tenant_with_owner(text, text, numeric) TO authenticated;

COMMIT;
