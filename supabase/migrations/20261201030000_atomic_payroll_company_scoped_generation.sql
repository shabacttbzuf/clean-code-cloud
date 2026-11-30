-- Generate payroll runs, items, bonus/deduction links and totals in one
-- PostgreSQL transaction. A failed calculation or write rolls back the entire run.
BEGIN;

-- An unbranched run is company-scoped by the creator's profile. This allows
-- different companies in one tenant to run payroll independently; the RPC
-- serializes the period and rejects overlapping company/tenant scopes.
DROP INDEX IF EXISTS public.uq_payroll_runs_tenant_unbranched_period;
CREATE UNIQUE INDEX uq_payroll_runs_tenant_unbranched_period
  ON public.payroll_runs (tenant_id, created_by, period_year, period_month)
  WHERE branch_id IS NULL AND status <> 'rejected';

CREATE OR REPLACE FUNCTION private.create_payroll_run_atomic(
  _tenant_id uuid,
  _branch_id uuid,
  _period_month integer,
  _period_year integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_company_id uuid;
  v_scope_company_id uuid;
  v_is_super_owner boolean := false;
  v_is_tenant_owner boolean := false;
  v_existing record;
  v_run_id uuid;
  v_employee record;
  v_attendance record;
  v_bonus record;
  v_deduction record;
  v_item_id uuid;
  v_start_date date;
  v_end_date date;
  v_working_days numeric;
  v_working_hours numeric;
  v_base_monthly numeric;
  v_daily_rate numeric;
  v_hourly_rate numeric;
  v_salary_type text;
  v_present_days numeric;
  v_holidays integer;
  v_leave_days integer;
  v_unexcused_absent integer;
  v_late_minutes numeric;
  v_overtime_hours numeric;
  v_worked_hours numeric;
  v_bonus_total numeric;
  v_manual_deductions numeric;
  v_overtime_amount numeric;
  v_regular_hourly_earnings numeric;
  v_base_earnings numeric;
  v_absence_deduction numeric;
  v_late_deduction numeric;
  v_deductions_total numeric;
  v_gross numeric;
  v_net numeric;
  v_bonus_ids uuid[];
  v_deduction_ids uuid[];
  v_updated_count integer;
  v_employee_count integer := 0;
  v_total_gross numeric := 0;
  v_total_net numeric := 0;
  v_total_bonuses numeric := 0;
  v_total_deductions numeric := 0;
  v_existing_item_count integer := 0;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF _tenant_id IS NULL OR _period_month < 1 OR _period_month > 12
     OR _period_year < 2020 OR _period_year > 2100 THEN
    RAISE EXCEPTION 'Invalid payroll tenant or period' USING ERRCODE = '22023';
  END IF;
  IF NOT private.has_permission(v_actor, _tenant_id, 'payroll.run') THEN
    RAISE EXCEPTION 'Payroll generation permission denied' USING ERRCODE = '42501';
  END IF;

  SELECT p.company_id
    INTO v_actor_company_id
    FROM public.profiles p
   WHERE p.id = v_actor
     AND p.tenant_id = _tenant_id;

  v_is_super_owner := public.is_super_owner(v_actor);
  SELECT EXISTS (
    SELECT 1
      FROM public.user_roles ur
     WHERE ur.user_id = v_actor
       AND ur.tenant_id = _tenant_id
       AND ur.role::text = 'owner'
       AND ur.company_id IS NULL
       AND ur.branch_id IS NULL
  ) INTO v_is_tenant_owner;

  IF _branch_id IS NOT NULL THEN
    SELECT b.company_id
      INTO v_scope_company_id
      FROM public.branches b
     WHERE b.id = _branch_id
       AND b.tenant_id = _tenant_id
       AND b.is_active IS TRUE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Requested payroll branch is missing, inactive or outside tenant' USING ERRCODE = '42501';
    END IF;
    IF NOT v_is_super_owner
       AND NOT v_is_tenant_owner
       AND NOT private.can_access_branch(v_actor, _tenant_id, _branch_id) THEN
      RAISE EXCEPTION 'Payroll branch access denied' USING ERRCODE = '42501';
    END IF;
  ELSE
    v_scope_company_id := v_actor_company_id;
    IF NOT v_is_super_owner
       AND NOT v_is_tenant_owner
       AND (
         v_actor_company_id IS NULL
         OR NOT EXISTS (
           SELECT 1
             FROM public.user_roles ur
            WHERE ur.user_id = v_actor
              AND ur.tenant_id = _tenant_id
              AND ur.company_id = v_actor_company_id
              AND ur.branch_id IS NULL
         )
       ) THEN
      RAISE EXCEPTION 'Company-wide payroll scope denied' USING ERRCODE = '42501';
    END IF;
  END IF;

  v_start_date := make_date(_period_year, _period_month, 1);
  v_end_date := (v_start_date + interval '1 month - 1 day')::date;

  -- Serialize payroll generation for the same tenant/period. The overlap
  -- query below then prevents company-wide and branch runs from double-paying
  -- the same employee population while still allowing separate companies.
  PERFORM pg_advisory_xact_lock(
    hashtextextended(_tenant_id::text || ':payroll:' || _period_year::text || ':' || _period_month::text, 0)
  );

  SELECT pr.id, pr.branch_id, pr.created_by, pr.status
    INTO v_existing
    FROM public.payroll_runs pr
    LEFT JOIN public.profiles creator ON creator.id = pr.created_by
    LEFT JOIN public.branches existing_branch ON existing_branch.id = pr.branch_id
   WHERE pr.tenant_id = _tenant_id
     AND pr.period_year = _period_year
     AND pr.period_month = _period_month
     AND pr.status <> 'rejected'
     AND (
       (
         _branch_id IS NULL
         AND (
           (
             pr.branch_id IS NULL
             AND (
               v_actor_company_id IS NULL
               OR creator.company_id IS NULL
               OR creator.company_id = v_actor_company_id
             )
           )
           OR (
             pr.branch_id IS NOT NULL
             AND (
               v_actor_company_id IS NULL
               OR existing_branch.company_id = v_actor_company_id
             )
           )
         )
       )
       OR (
         _branch_id IS NOT NULL
         AND (
           pr.branch_id = _branch_id
           OR (
             pr.branch_id IS NULL
             AND (
               creator.company_id IS NULL
               OR creator.company_id = v_scope_company_id
             )
           )
         )
       )
     )
   ORDER BY pr.created_at DESC
   LIMIT 1
   FOR UPDATE OF pr;

  IF FOUND THEN
    IF v_existing.branch_id IS NOT DISTINCT FROM _branch_id
       AND v_existing.created_by = v_actor
       AND v_existing.status = 'draft' THEN
      SELECT count(*)::integer
        INTO v_existing_item_count
        FROM public.payroll_items pi
       WHERE pi.payroll_run_id = v_existing.id
         AND pi.tenant_id = _tenant_id;
      IF v_existing_item_count > 0 THEN
        RETURN jsonb_build_object(
          'run_id', v_existing.id,
          'employees_count', v_existing_item_count,
          'idempotent_replay', true
        );
      END IF;
      RAISE EXCEPTION 'An incomplete legacy payroll draft requires reconciliation before retry' USING ERRCODE = '55000';
    END IF;
    RAISE EXCEPTION 'A payroll run already exists or overlaps this company/branch period' USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.payroll_runs (
    tenant_id, branch_id, period_month, period_year, status, created_by
  ) VALUES (
    _tenant_id, _branch_id, _period_month, _period_year, 'draft', v_actor
  )
  RETURNING id INTO v_run_id;

  FOR v_employee IN
    SELECT e.id, e.base_salary, e.daily_salary, e.hourly_salary,
           e.salary_type, e.working_hours_per_day, e.working_days_per_month
      FROM public.employees e
     WHERE e.tenant_id = _tenant_id
       AND e.status = 'active'
       AND (_branch_id IS NULL OR e.branch_id = _branch_id)
       AND private.can_access_employee_record(_tenant_id, e.id)
     ORDER BY e.id
     FOR SHARE OF e
  LOOP
    IF coalesce(v_employee.working_hours_per_day, 8)::text IN ('NaN', 'Infinity', '-Infinity')
       OR coalesce(v_employee.daily_salary, 0)::text IN ('NaN', 'Infinity', '-Infinity')
       OR coalesce(v_employee.hourly_salary, 0)::text IN ('NaN', 'Infinity', '-Infinity') THEN
      RAISE EXCEPTION 'Invalid salary rate configuration for employee %', v_employee.id USING ERRCODE = '22003';
    END IF;
    v_working_days := greatest(1, coalesce(nullif(v_employee.working_days_per_month, 0), 26));
    v_working_hours := greatest(1, coalesce(nullif(v_employee.working_hours_per_day, 0), 8));
    v_base_monthly := coalesce(v_employee.base_salary, 0);
    v_daily_rate := coalesce(nullif(v_employee.daily_salary, 0), v_base_monthly / v_working_days);
    v_hourly_rate := coalesce(nullif(v_employee.hourly_salary, 0), v_daily_rate / v_working_hours);
    v_salary_type := coalesce(v_employee.salary_type, 'monthly');

    IF v_base_monthly < 0 OR v_daily_rate < 0 OR v_hourly_rate < 0
       OR v_base_monthly::text IN ('NaN', 'Infinity', '-Infinity')
       OR v_daily_rate::text IN ('NaN', 'Infinity', '-Infinity')
       OR v_hourly_rate::text IN ('NaN', 'Infinity', '-Infinity') THEN
      RAISE EXCEPTION 'Invalid salary value for employee %', v_employee.id USING ERRCODE = '22003';
    END IF;

    v_present_days := 0;
    v_holidays := 0;
    v_leave_days := 0;
    v_unexcused_absent := 0;
    v_late_minutes := 0;
    v_overtime_hours := 0;
    v_worked_hours := 0;

    FOR v_attendance IN
      SELECT a.status, a.hours_worked, a.late_minutes, a.overtime_hours
        FROM public.attendance a
       WHERE a.tenant_id = _tenant_id
         AND a.employee_id = v_employee.id
         AND a.date BETWEEN v_start_date AND v_end_date
       ORDER BY a.date, a.id
       FOR SHARE OF a
    LOOP
      IF coalesce(v_attendance.hours_worked, 0) < 0
         OR coalesce(v_attendance.late_minutes, 0) < 0
         OR coalesce(v_attendance.overtime_hours, 0) < 0
         OR coalesce(v_attendance.hours_worked, 0)::text IN ('NaN', 'Infinity', '-Infinity')
         OR coalesce(v_attendance.late_minutes, 0)::text IN ('NaN', 'Infinity', '-Infinity')
         OR coalesce(v_attendance.overtime_hours, 0)::text IN ('NaN', 'Infinity', '-Infinity') THEN
        RAISE EXCEPTION 'Invalid attendance value for employee %', v_employee.id USING ERRCODE = '22003';
      END IF;
      v_present_days := v_present_days
        + CASE WHEN v_attendance.status = 'present' THEN 1
               WHEN v_attendance.status = 'half_day' THEN 0.5
               ELSE 0 END;
      IF v_attendance.status = 'holiday' THEN v_holidays := v_holidays + 1; END IF;
      IF v_attendance.status = 'leave' THEN v_leave_days := v_leave_days + 1; END IF;
      IF v_attendance.status = 'absent' THEN v_unexcused_absent := v_unexcused_absent + 1; END IF;
      v_late_minutes := v_late_minutes + coalesce(v_attendance.late_minutes, 0);
      v_overtime_hours := v_overtime_hours + coalesce(v_attendance.overtime_hours, 0);
      v_worked_hours := v_worked_hours + coalesce(v_attendance.hours_worked, 0);
    END LOOP;

    v_bonus_total := 0;
    v_manual_deductions := 0;
    v_bonus_ids := ARRAY[]::uuid[];
    v_deduction_ids := ARRAY[]::uuid[];

    FOR v_bonus IN
      SELECT b.id, b.amount
        FROM public.bonuses b
       WHERE b.tenant_id = _tenant_id
         AND b.employee_id = v_employee.id
         AND b.payroll_item_id IS NULL
         AND b.applied_date BETWEEN v_start_date AND v_end_date
       ORDER BY b.id
       FOR UPDATE OF b
    LOOP
      IF v_bonus.amount < 0 OR v_bonus.amount::text IN ('NaN', 'Infinity', '-Infinity') THEN
        RAISE EXCEPTION 'Invalid bonus amount for employee %', v_employee.id USING ERRCODE = '22003';
      END IF;
      v_bonus_total := v_bonus_total + v_bonus.amount;
      v_bonus_ids := array_append(v_bonus_ids, v_bonus.id);
    END LOOP;

    FOR v_deduction IN
      SELECT d.id, d.amount
        FROM public.deductions d
       WHERE d.tenant_id = _tenant_id
         AND d.employee_id = v_employee.id
         AND d.payroll_item_id IS NULL
         AND d.applied_date BETWEEN v_start_date AND v_end_date
       ORDER BY d.id
       FOR UPDATE OF d
    LOOP
      IF v_deduction.amount < 0 OR v_deduction.amount::text IN ('NaN', 'Infinity', '-Infinity') THEN
        RAISE EXCEPTION 'Invalid deduction amount for employee %', v_employee.id USING ERRCODE = '22003';
      END IF;
      v_manual_deductions := v_manual_deductions + v_deduction.amount;
      v_deduction_ids := array_append(v_deduction_ids, v_deduction.id);
    END LOOP;

    v_overtime_amount := round(v_overtime_hours * v_hourly_rate * 1.5, 2);
    v_regular_hourly_earnings := greatest(0, v_worked_hours - v_overtime_hours) * v_hourly_rate;
    v_base_earnings := CASE
      WHEN v_salary_type = 'daily' THEN v_present_days * v_daily_rate
      WHEN v_salary_type = 'hourly' THEN v_regular_hourly_earnings
      ELSE v_base_monthly
    END;
    v_absence_deduction := CASE
      WHEN v_salary_type = 'monthly' THEN round(v_unexcused_absent * v_daily_rate, 2)
      ELSE 0
    END;
    v_late_deduction := CASE
      WHEN v_salary_type = 'hourly' THEN 0
      ELSE round((v_late_minutes / 60) * v_hourly_rate, 2)
    END;
    v_deductions_total := round(v_manual_deductions + v_absence_deduction + v_late_deduction, 2);
    v_gross := round(v_base_earnings + v_bonus_total + v_overtime_amount, 2);
    v_net := round(v_gross - v_deductions_total, 2);

    INSERT INTO public.payroll_items (
      tenant_id, payroll_run_id, employee_id, base_salary, daily_rate, hourly_rate,
      working_hours, attendance_days, overtime_hours, overtime_amount,
      absence_deduction, late_deduction, holidays_count, leave_days,
      bonuses_total, deductions_total, gross, net
    ) VALUES (
      _tenant_id, v_run_id, v_employee.id, v_base_monthly, v_daily_rate, v_hourly_rate,
      v_worked_hours, v_present_days, v_overtime_hours, v_overtime_amount,
      v_absence_deduction, v_late_deduction, v_holidays, v_leave_days,
      v_bonus_total, v_deductions_total, v_gross, v_net
    )
    RETURNING id INTO v_item_id;

    IF cardinality(v_bonus_ids) > 0 THEN
      UPDATE public.bonuses
         SET payroll_item_id = v_item_id
       WHERE tenant_id = _tenant_id
         AND employee_id = v_employee.id
         AND id = ANY(v_bonus_ids)
         AND payroll_item_id IS NULL;
      GET DIAGNOSTICS v_updated_count = ROW_COUNT;
      IF v_updated_count <> cardinality(v_bonus_ids) THEN
        RAISE EXCEPTION 'Bonus rows changed while payroll was being generated' USING ERRCODE = '40001';
      END IF;
    END IF;

    IF cardinality(v_deduction_ids) > 0 THEN
      UPDATE public.deductions
         SET payroll_item_id = v_item_id
       WHERE tenant_id = _tenant_id
         AND employee_id = v_employee.id
         AND id = ANY(v_deduction_ids)
         AND payroll_item_id IS NULL;
      GET DIAGNOSTICS v_updated_count = ROW_COUNT;
      IF v_updated_count <> cardinality(v_deduction_ids) THEN
        RAISE EXCEPTION 'Deduction rows changed while payroll was being generated' USING ERRCODE = '40001';
      END IF;
    END IF;

    v_employee_count := v_employee_count + 1;
    v_total_gross := v_total_gross + v_gross;
    v_total_net := v_total_net + v_net;
    v_total_bonuses := v_total_bonuses + v_bonus_total;
    v_total_deductions := v_total_deductions + v_deductions_total;
  END LOOP;

  IF v_employee_count = 0 THEN
    RAISE EXCEPTION 'No active employees are available in the authorized payroll scope' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.payroll_runs
     SET total_gross = round(v_total_gross, 2),
         total_net = round(v_total_net, 2),
         total_bonuses = round(v_total_bonuses, 2),
         total_deductions = round(v_total_deductions, 2),
         updated_at = now()
   WHERE id = v_run_id
     AND tenant_id = _tenant_id;

  RETURN jsonb_build_object(
    'run_id', v_run_id,
    'employees_count', v_employee_count,
    'total_gross', round(v_total_gross, 2),
    'total_net', round(v_total_net, 2),
    'idempotent_replay', false
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_payroll_run_atomic(
  _tenant_id uuid,
  _branch_id uuid,
  _period_month integer,
  _period_year integer
)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path TO pg_catalog, public, private, pg_temp
AS $function$
  SELECT private.create_payroll_run_atomic(
    _tenant_id, _branch_id, _period_month, _period_year
  );
$function$;

REVOKE ALL ON FUNCTION private.create_payroll_run_atomic(uuid, uuid, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.create_payroll_run_atomic(uuid, uuid, integer, integer) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.create_payroll_run_atomic(uuid, uuid, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_payroll_run_atomic(uuid, uuid, integer, integer) TO authenticated, service_role;

COMMIT;
