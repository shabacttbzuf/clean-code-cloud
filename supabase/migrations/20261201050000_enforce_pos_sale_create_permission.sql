-- The newer POS order RPC is SECURITY DEFINER and previously relied on
-- client-side permission gating plus the open cashier session. Enforce the
-- POS action permission and branch scope at the sales row boundary as well.
BEGIN;

CREATE OR REPLACE FUNCTION private.enforce_sale_create_authorization()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_jwt_role text := auth.jwt() ->> 'role';
BEGIN
  IF v_actor_id IS NULL THEN
    IF v_jwt_role = 'service_role' OR session_user IN ('postgres', 'supabase_admin') THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'Authenticated user is required to create a sale'
      USING ERRCODE = '28000';
  END IF;

  IF NEW.cashier_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Sale cashier must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;

  IF NOT public.has_permission(v_actor_id, NEW.tenant_id, 'pos.create_sale') THEN
    RAISE EXCEPTION 'Missing pos.create_sale permission'
      USING ERRCODE = '42501';
  END IF;

  IF NEW.branch_id IS NULL
     OR NOT private.can_access_branch(v_actor_id, NEW.tenant_id, NEW.branch_id) THEN
    RAISE EXCEPTION 'Sale branch is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.branches b
    WHERE b.id = NEW.branch_id
      AND b.tenant_id = NEW.tenant_id
      AND b.is_active = true
  ) THEN
    RAISE EXCEPTION 'Sale branch does not exist or is inactive in this tenant'
      USING ERRCODE = '23503';
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_enforce_sale_create_authorization ON public.sales;
CREATE TRIGGER trg_enforce_sale_create_authorization
  BEFORE INSERT ON public.sales
  FOR EACH ROW
  EXECUTE FUNCTION private.enforce_sale_create_authorization();

REVOKE ALL ON FUNCTION private.enforce_sale_create_authorization()
  FROM PUBLIC, anon, authenticated, service_role;

COMMENT ON FUNCTION private.enforce_sale_create_authorization() IS
  'Enforces authenticated POS create permission and branch scope for every sales row insert, including SECURITY DEFINER checkout RPCs.';

COMMIT;
