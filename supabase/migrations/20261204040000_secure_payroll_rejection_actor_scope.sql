-- Route payroll rejection through an authenticated, tenant- and branch-scoped RPC.
-- Keep the privileged implementation in the non-exposed private schema and
-- derive the actor from auth.uid() rather than trusting a server-supplied UUID.
BEGIN;

CREATE OR REPLACE FUNCTION private.reject_payroll_run(
  _run_id uuid,
  _tenant_id uuid,
  _reason text,
  _actor_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  locked_run public.payroll_runs%ROWTYPE;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF _actor_id IS DISTINCT FROM v_actor THEN
    RAISE EXCEPTION 'Payroll rejection actor must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;

  IF _run_id IS NULL OR _tenant_id IS NULL THEN
    RAISE EXCEPTION 'Tenant and payroll run identifiers are required'
      USING ERRCODE = '22023';
  END IF;

  IF _reason IS NULL OR length(btrim(_reason)) = 0 OR length(_reason) > 500 THEN
    RAISE EXCEPTION 'A rejection reason between 1 and 500 characters is required'
      USING ERRCODE = '22023';
  END IF;

  IF NOT public.has_permission(v_actor, _tenant_id, 'payroll.approve') THEN
    RAISE EXCEPTION 'Permission denied: payroll.approve' USING ERRCODE = '42501';
  END IF;

  SELECT *
    INTO locked_run
    FROM public.payroll_runs
   WHERE id = _run_id
     AND tenant_id = _tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payroll run not found in the requested tenant'
      USING ERRCODE = 'P0002';
  END IF;

  IF NOT private.can_access_payroll_run_record(_tenant_id, _run_id) THEN
    RAISE EXCEPTION 'Payroll run access denied' USING ERRCODE = '42501';
  END IF;

  IF locked_run.status NOT IN ('draft', 'approved') THEN
    RAISE EXCEPTION 'Only draft or approved payroll runs can be rejected'
      USING ERRCODE = '55000';
  END IF;

  -- Preserve the original bonus/deduction evidence before releasing source rows
  -- for a corrected rerun. Historical payroll items and totals are never deleted.
  UPDATE public.payroll_items pi
     SET bonus_details = COALESCE((
           SELECT jsonb_agg(jsonb_build_object(
             'id', b.id, 'amount', b.amount, 'reason', b.reason,
             'type', b.bonus_type, 'applied_date', b.applied_date
           ) ORDER BY b.id)
           FROM public.bonuses b
           WHERE b.payroll_item_id = pi.id AND b.tenant_id = _tenant_id
         ), '[]'::jsonb),
         deduction_details = COALESCE((
           SELECT jsonb_agg(jsonb_build_object(
             'id', d.id, 'amount', d.amount, 'reason', d.reason,
             'type', d.deduction_type, 'applied_date', d.applied_date
           ) ORDER BY d.id)
           FROM public.deductions d
           WHERE d.payroll_item_id = pi.id AND d.tenant_id = _tenant_id
         ), '[]'::jsonb)
   WHERE pi.payroll_run_id = _run_id
     AND pi.tenant_id = _tenant_id;

  UPDATE public.bonuses
     SET payroll_item_id = NULL
   WHERE tenant_id = _tenant_id
     AND payroll_item_id IN (
       SELECT id FROM public.payroll_items
       WHERE payroll_run_id = _run_id AND tenant_id = _tenant_id
     );

  UPDATE public.deductions
     SET payroll_item_id = NULL
   WHERE tenant_id = _tenant_id
     AND payroll_item_id IN (
       SELECT id FROM public.payroll_items
       WHERE payroll_run_id = _run_id AND tenant_id = _tenant_id
     );

  UPDATE public.payroll_runs
     SET status = 'rejected',
         rejection_reason = _reason,
         rejected_by = v_actor,
         rejected_at = now(),
         updated_at = now()
   WHERE id = _run_id
     AND tenant_id = _tenant_id;
END;
$function$;

REVOKE ALL ON FUNCTION private.reject_payroll_run(uuid, uuid, text, uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.reject_payroll_run(uuid, uuid, text, uuid)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.reject_payroll_run(
  _run_id uuid,
  _tenant_id uuid,
  _reason text,
  _actor_id uuid
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.reject_payroll_run($1, $2, $3, $4);
$function$;

REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid)
  TO authenticated;

COMMIT;
