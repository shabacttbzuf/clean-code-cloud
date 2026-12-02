-- Revalidate payroll rejection permission and company/branch scope for the trusted actor.
-- The RPC remains service_role-only; the server action supplies the authenticated actor id.
BEGIN;

CREATE OR REPLACE FUNCTION private.can_access_creator_company_for_actor(
  _actor_id uuid,
  _tenant_id uuid,
  _creator_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT _actor_id IS NOT NULL
    AND _creator_id IS NOT NULL
    AND (
      EXISTS (SELECT 1 FROM public.super_owners so WHERE so.user_id = _actor_id)
      OR EXISTS (
        SELECT 1 FROM public.user_roles owner_role
        WHERE owner_role.user_id = _actor_id
          AND owner_role.tenant_id = _tenant_id
          AND owner_role.role = 'owner'
          AND owner_role.company_id IS NULL
          AND owner_role.branch_id IS NULL
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles viewer
        JOIN public.profiles creator_profile
          ON creator_profile.id = _creator_id AND creator_profile.tenant_id = _tenant_id
        WHERE viewer.user_id = _actor_id
          AND viewer.tenant_id = _tenant_id
          AND viewer.company_id IS NOT NULL
          AND creator_profile.company_id = viewer.company_id
          AND (
            (viewer.branch_id IS NULL AND (
              creator_profile.branch_id IS NULL
              OR private.can_access_branch(_actor_id, _tenant_id, creator_profile.branch_id)
            ))
            OR (viewer.branch_id IS NOT NULL AND creator_profile.branch_id = viewer.branch_id)
          )
          AND NOT EXISTS (
            SELECT 1 FROM public.user_roles conflicting_role
            LEFT JOIN public.branches conflicting_branch
              ON conflicting_branch.id = conflicting_role.branch_id
             AND conflicting_branch.tenant_id = conflicting_role.tenant_id
            WHERE conflicting_role.user_id = _creator_id
              AND conflicting_role.tenant_id = _tenant_id
              AND (
                (conflicting_role.company_id IS NOT NULL
                 AND conflicting_role.company_id <> creator_profile.company_id)
                OR (conflicting_role.company_id IS NOT NULL
                    AND conflicting_branch.company_id IS NOT NULL
                    AND conflicting_role.company_id <> conflicting_branch.company_id)
              )
          )
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles viewer
        JOIN public.user_roles creator
          ON creator.tenant_id = viewer.tenant_id
         AND creator.company_id = viewer.company_id
        WHERE viewer.user_id = _actor_id
          AND viewer.tenant_id = _tenant_id
          AND viewer.company_id IS NOT NULL
          AND creator.user_id = _creator_id
          AND (viewer.branch_id IS NULL OR creator.branch_id = viewer.branch_id)
          AND NOT EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = _creator_id AND p.tenant_id = _tenant_id
              AND (p.company_id IS NOT NULL OR p.branch_id IS NOT NULL)
          )
          AND (
            SELECT count(DISTINCT coalesce(creator_scope.company_id, creator_branch.company_id))
            FROM public.user_roles creator_scope
            LEFT JOIN public.branches creator_branch
              ON creator_branch.id = creator_scope.branch_id
             AND creator_branch.tenant_id = creator_scope.tenant_id
            WHERE creator_scope.user_id = _creator_id
              AND creator_scope.tenant_id = _tenant_id
              AND coalesce(creator_scope.company_id, creator_branch.company_id) IS NOT NULL
          ) = 1
          AND NOT EXISTS (
            SELECT 1
            FROM public.user_roles conflicting_role
            JOIN public.branches conflicting_branch
              ON conflicting_branch.id = conflicting_role.branch_id
             AND conflicting_branch.tenant_id = conflicting_role.tenant_id
            WHERE conflicting_role.user_id = _creator_id
              AND conflicting_role.tenant_id = _tenant_id
              AND conflicting_role.company_id IS NOT NULL
              AND conflicting_branch.company_id IS NOT NULL
              AND conflicting_role.company_id <> conflicting_branch.company_id
          )
          AND NOT EXISTS (
            SELECT 1 FROM public.user_roles creator_owner
            WHERE creator_owner.user_id = _creator_id
              AND creator_owner.tenant_id = _tenant_id
              AND creator_owner.role = 'owner'
              AND creator_owner.company_id IS NULL
              AND creator_owner.branch_id IS NULL
          )
      )
    );
$function$;

REVOKE ALL ON FUNCTION private.can_access_creator_company_for_actor(uuid,uuid,uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.can_access_creator_company_for_actor(uuid,uuid,uuid)
  TO service_role;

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
  ELSIF NOT private.can_access_creator_company_for_actor(
    _actor_id, _tenant_id, locked_run.created_by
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
