-- Protect generated and posted payroll snapshots from post-generation edits.
-- Rejected runs may release source compensation rows only through the trusted
-- service-role rejection flow, after the item snapshots have been preserved.
BEGIN;

CREATE OR REPLACE FUNCTION private.guard_payroll_financial_history()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_run_status text;
  v_item_count integer;
  v_items_gross numeric;
  v_items_net numeric;
  v_items_bonuses numeric;
  v_items_deductions numeric;
  v_invalid_items integer;
BEGIN
  IF TG_TABLE_NAME = 'payroll_runs' THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'Payroll runs are permanent financial history'
        USING ERRCODE = '55000';
    END IF;

    IF OLD.status = 'draft' AND NEW.status = 'approved' THEN
      SELECT count(*)::integer,
             round(coalesce(sum(pi.gross), 0), 2),
             round(coalesce(sum(pi.net), 0), 2),
             round(coalesce(sum(pi.bonuses_total), 0), 2),
             round(coalesce(sum(pi.deductions_total), 0), 2),
             count(*) FILTER (
               WHERE pi.gross < 0 OR pi.net < 0
                  OR pi.bonuses_total < 0 OR pi.deductions_total < 0
                  OR round(pi.net, 2) IS DISTINCT FROM round(pi.gross - pi.deductions_total, 2)
             )::integer
        INTO v_item_count, v_items_gross, v_items_net,
             v_items_bonuses, v_items_deductions, v_invalid_items
      FROM public.payroll_items pi
      WHERE pi.payroll_run_id = NEW.id
        AND pi.tenant_id = NEW.tenant_id;

      IF v_item_count = 0 THEN
        RAISE EXCEPTION 'Payroll cannot be approved without employee item snapshots'
          USING ERRCODE = '23514';
      END IF;

      IF v_items_gross IS DISTINCT FROM round(NEW.total_gross, 2)
         OR v_items_net IS DISTINCT FROM round(NEW.total_net, 2)
         OR v_items_bonuses IS DISTINCT FROM round(NEW.total_bonuses, 2)
         OR v_items_deductions IS DISTINCT FROM round(NEW.total_deductions, 2)
         OR v_invalid_items > 0 THEN
        RAISE EXCEPTION 'Payroll totals must match employee item snapshots before approval'
          USING ERRCODE = '23514';
      END IF;
    END IF;

    IF OLD.status IN ('paid', 'rejected')
       AND (to_jsonb(NEW) - 'updated_at') IS DISTINCT FROM (to_jsonb(OLD) - 'updated_at') THEN
      RAISE EXCEPTION 'Paid and rejected payroll runs are immutable financial history'
        USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME = 'payroll_items' THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'Payroll item snapshots cannot be deleted'
        USING ERRCODE = '55000';
    END IF;

    SELECT r.status
      INTO v_run_status
      FROM public.payroll_runs r
     WHERE r.id = OLD.payroll_run_id
       AND r.tenant_id = OLD.tenant_id
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Payroll item parent run was not found'
        USING ERRCODE = '23503';
    END IF;

    IF v_run_status IN ('paid', 'rejected') THEN
      RAISE EXCEPTION 'Paid and rejected payroll item snapshots are immutable'
        USING ERRCODE = '55000';
    END IF;

    -- The rejection routine may backfill historical bonus/deduction details
    -- before it releases the source rows. No other item update is permitted.
    IF auth.role() IS DISTINCT FROM 'service_role'
       OR (to_jsonb(NEW) - ARRAY['bonus_details', 'deduction_details', 'updated_at'])
          IS DISTINCT FROM
          (to_jsonb(OLD) - ARRAY['bonus_details', 'deduction_details', 'updated_at']) THEN
      RAISE EXCEPTION 'Payroll item snapshots may only be backfilled by the trusted rejection flow'
        USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME IN ('bonuses', 'deductions') THEN
    IF OLD.payroll_item_id IS NULL THEN
      IF TG_OP = 'DELETE' THEN
        RETURN OLD;
      END IF;
      RETURN NEW;
    END IF;

    SELECT r.status
      INTO v_run_status
      FROM public.payroll_items pi
      JOIN public.payroll_runs r
        ON r.id = pi.payroll_run_id
       AND r.tenant_id = pi.tenant_id
     WHERE pi.id = OLD.payroll_item_id
       AND pi.tenant_id = OLD.tenant_id
     FOR UPDATE OF r;

    IF NOT FOUND OR v_run_status IN ('paid', 'rejected') THEN
      RAISE EXCEPTION 'Compensation linked to posted or rejected payroll history is immutable'
        USING ERRCODE = '55000';
    END IF;

    -- Rejection is the sole allowed unlink path. It runs with the service-role
    -- claim and may change only payroll_item_id, never the source values.
    IF TG_OP = 'UPDATE'
       AND NEW.payroll_item_id IS NULL
       AND auth.role() = 'service_role'
       AND (to_jsonb(NEW) - ARRAY['payroll_item_id', 'updated_at'])
           IS NOT DISTINCT FROM
           (to_jsonb(OLD) - ARRAY['payroll_item_id', 'updated_at']) THEN
      RETURN NEW;
    END IF;

    RAISE EXCEPTION 'Linked bonuses and deductions cannot be edited or deleted; reject the payroll run to release them'
      USING ERRCODE = '55000';
  END IF;

  RAISE EXCEPTION 'Unexpected table for payroll financial-history guard: %', TG_TABLE_NAME
    USING ERRCODE = '55000';
END;
$function$;

REVOKE ALL ON FUNCTION private.guard_payroll_financial_history()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS payroll_runs_zz_guard_financial_history ON public.payroll_runs;
CREATE TRIGGER payroll_runs_zz_guard_financial_history
  BEFORE UPDATE OR DELETE ON public.payroll_runs
  FOR EACH ROW EXECUTE FUNCTION private.guard_payroll_financial_history();

DROP TRIGGER IF EXISTS payroll_items_zz_guard_financial_history ON public.payroll_items;
CREATE TRIGGER payroll_items_zz_guard_financial_history
  BEFORE UPDATE OR DELETE ON public.payroll_items
  FOR EACH ROW EXECUTE FUNCTION private.guard_payroll_financial_history();

DROP TRIGGER IF EXISTS bonuses_zz_guard_payroll_linked_history ON public.bonuses;
CREATE TRIGGER bonuses_zz_guard_payroll_linked_history
  BEFORE UPDATE OR DELETE ON public.bonuses
  FOR EACH ROW EXECUTE FUNCTION private.guard_payroll_financial_history();

DROP TRIGGER IF EXISTS deductions_zz_guard_payroll_linked_history ON public.deductions;
CREATE TRIGGER deductions_zz_guard_payroll_linked_history
  BEFORE UPDATE OR DELETE ON public.deductions
  FOR EACH ROW EXECUTE FUNCTION private.guard_payroll_financial_history();

COMMENT ON FUNCTION private.guard_payroll_financial_history() IS
  'Prevents edits to paid/rejected payroll runs and snapshots; permits only trusted rejection backfills and compensation unlinking.';

COMMIT;
