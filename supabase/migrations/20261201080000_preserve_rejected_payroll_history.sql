-- Preserve payroll calculation snapshots when a run is rejected.
-- Compensation source rows are released for a corrected rerun, but historical
-- payroll_items and the rejected run's totals/details remain immutable evidence.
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

  IF locked_run.status NOT IN ('draft', 'approved') THEN
    RAISE EXCEPTION 'Only draft or approved payroll runs can be rejected'
      USING ERRCODE = '55000';
  END IF;

  -- Release the source adjustments for a corrected run. Their original
  -- amounts/reasons/types/dates are already snapshotted on the retained item.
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

REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) TO service_role;

COMMIT;
