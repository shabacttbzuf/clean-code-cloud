-- Revalidate payroll rejection permission and company/branch scope for the trusted actor.
-- The RPC remains service_role-only; the server action supplies the authenticated actor id.
BEGIN;

CREATE OR REPLACE FUNCTION public.reject_payroll_run(
  _run_id uuid,
  _tenant_id uuid,
  _reason text,
  _actor_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
DECLARE
  locked_run public.payroll_runs%ROWTYPE;
BEGIN
  IF _reason IS NULL OR length(btrim(_reason)) = 0 OR length(_reason) > 500 THEN
    RAISE EXCEPTION 'A rejection reason between 1 and 500 characters is required'
      USING ERRCODE = '22023';
  END IF;

  IF _actor_id IS NULL THEN
    RAISE EXCEPTION 'A rejection actor is required' USING ERRCODE = '42501';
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

  IF NOT private.has_permission(_actor_id, _tenant_id, 'payroll.approve') THEN
    RAISE EXCEPTION 'Permission denied: payroll.approve' USING ERRCODE = '42501';
  END IF;

  IF locked_run.branch_id IS NOT NULL THEN
    IF NOT private.can_access_branch(_actor_id, _tenant_id, locked_run.branch_id) THEN
      RAISE EXCEPTION 'Payroll branch is outside the actor scope' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT private.is_super_owner(_actor_id)
    AND NOT EXISTS (
      SELECT 1 FROM public.user_roles owner_role
      WHERE owner_role.user_id = _actor_id
        AND owner_role.tenant_id = _tenant_id
        AND owner_role.role = 'owner'
        AND owner_role.company_id IS NULL
        AND owner_role.branch_id IS NULL
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.user_roles actor_role
      WHERE actor_role.user_id = _actor_id
        AND actor_role.tenant_id = _tenant_id
        AND actor_role.company_id IS NOT NULL
        AND (
          EXISTS (
            SELECT 1 FROM public.profiles creator_profile
            WHERE creator_profile.id = locked_run.created_by
              AND creator_profile.tenant_id = _tenant_id
              AND creator_profile.company_id = actor_role.company_id
          )
          OR EXISTS (
            SELECT 1 FROM public.user_roles creator_role
            WHERE creator_role.user_id = locked_run.created_by
              AND creator_role.tenant_id = _tenant_id
              AND creator_role.company_id = actor_role.company_id
          )
        )
    ) THEN
    RAISE EXCEPTION 'Company-wide payroll is outside the actor scope' USING ERRCODE = '42501';
  END IF;

  IF locked_run.status NOT IN ('draft', 'approved') THEN
    RAISE EXCEPTION 'Only draft or approved payroll runs can be rejected'
      USING ERRCODE = '55000';
  END IF;

  -- Backfill historical items created before the JSON detail columns
  -- existed. This preserves the exact bonus/deduction evidence before the
  -- source rows are released for a corrected payroll run.
  UPDATE public.payroll_items pi
     SET bonus_details = COALESCE((
           SELECT jsonb_agg(jsonb_build_object(
             'id', b.id,
             'amount', b.amount,
             'reason', b.reason,
             'type', b.bonus_type,
             'applied_date', b.applied_date
           ) ORDER BY b.id)
           FROM public.bonuses b
           WHERE b.payroll_item_id = pi.id
             AND b.tenant_id = _tenant_id
         ), '[]'::jsonb),
         deduction_details = COALESCE((
           SELECT jsonb_agg(jsonb_build_object(
             'id', d.id,
             'amount', d.amount,
             'reason', d.reason,
             'type', d.deduction_type,
             'applied_date', d.applied_date
           ) ORDER BY d.id)
           FROM public.deductions d
           WHERE d.payroll_item_id = pi.id
             AND d.tenant_id = _tenant_id
         ), '[]'::jsonb)
   WHERE pi.payroll_run_id = _run_id
     AND pi.tenant_id = _tenant_id;

  -- Release the source adjustments for a corrected run. The original
  -- amounts/reasons/types/dates are now retained on the historical item.
  UPDATE public.bonuses
     SET payroll_item_id = NULL
   WHERE tenant_id = _tenant_id
     AND payroll_item_id IN (
       SELECT id
       FROM public.payroll_items
       WHERE payroll_run_id = _run_id
         AND tenant_id = _tenant_id
     );

  UPDATE public.deductions
     SET payroll_item_id = NULL
   WHERE tenant_id = _tenant_id
     AND payroll_item_id IN (
       SELECT id
       FROM public.payroll_items
       WHERE payroll_run_id = _run_id
         AND tenant_id = _tenant_id
     );

  -- Intentionally do not delete payroll_items or zero the run totals:
  -- rejected calculations remain available for audit and reconciliation.
  UPDATE public.payroll_runs
     SET status = 'rejected',
         rejection_reason = _reason,
         rejected_by = _actor_id,
         rejected_at = now(),
         updated_at = now()
   WHERE id = _run_id
     AND tenant_id = _tenant_id;
END;
$function$;

COMMIT;
