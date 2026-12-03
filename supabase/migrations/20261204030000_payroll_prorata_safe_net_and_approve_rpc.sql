-- Improve monthly payroll calculations (hire-date pro-rata and safe non-negative
-- net salary capping when deductions exceed gross earnings), provide an atomic
-- database RPC for payroll approval, and add granular expense_categories.view.
BEGIN;

-- 1. Seed expense_categories.view permission and preserve existing access grants
INSERT INTO public.permissions (key, label_ar, label_en, category)
VALUES (
  'expense_categories.view',
  'عرض تصنيفات المصروفات',
  'View expense categories',
  'finance'
)
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, custom_role_id, permission_key)
SELECT rp.tenant_id, rp.role_kind, rp.builtin_role, rp.custom_role_id, 'expense_categories.view'
FROM public.role_permissions rp
WHERE rp.permission_key IN (
  'expense_categories.manage',
  'expense_categories.create',
  'expense_categories.edit',
  'expense_categories.delete',
  'expenses.view'
)
  AND (
    rp.role_kind = 'builtin'
    OR (rp.role_kind = 'custom' AND rp.tenant_id IS NOT NULL AND rp.custom_role_id IS NOT NULL)
  )
ON CONFLICT DO NOTHING;

DROP POLICY IF EXISTS permission_gate_expense_categories_select ON public.expense_categories;
CREATE POLICY permission_gate_expense_categories_select
  ON public.expense_categories
  AS RESTRICTIVE
  FOR SELECT
  TO authenticated
  USING (
    public.has_permission((select auth.uid()), tenant_id, 'expense_categories.view')
    OR public.has_permission((select auth.uid()), tenant_id, 'expenses.view')
    OR public.has_permission((select auth.uid()), tenant_id, 'expense_categories.manage')
  );

-- 2. Update private.run_monthly_payroll with hire-date pro-rata for monthly staff
--    and non-negative net capping with explicit excess deduction details.
CREATE OR REPLACE FUNCTION private.run_monthly_payroll(
  _tenant_id uuid,
  _branch_id uuid,
  _month integer,
  _year integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_actor_company_id uuid;
  v_branch_company_id uuid;
  v_is_super_owner boolean := false;
  v_is_tenant_owner boolean := false;
  v_start_date date;
  v_end_date date;
  v_period_days numeric;
  v_active_days numeric;
  v_run_id uuid;
  v_employee record;
  v_bonus record;
  v_deduction record;
  v_attendance record;
  v_existing_created_by uuid;
  v_existing_run_id uuid;
  v_existing_total_gross numeric;
  v_existing_total_net numeric;
  v_existing_total_bonuses numeric;
  v_existing_total_deductions numeric;
  v_existing_invalid_items integer;
  v_bonus_details jsonb;
  v_deduction_details jsonb;
  v_item_id uuid;
  v_bonus_ids uuid[];
  v_deduction_ids uuid[];
  v_bonus_total numeric;
  v_manual_deductions numeric;
  v_present_days numeric;
  v_half_day_absent numeric;
  v_paid_leave_days numeric;
  v_leave_is_paid boolean;
  v_holidays integer;
  v_leave_days integer;
  v_unexcused_absent integer;
  v_total_late_minutes numeric;
  v_total_early_leave_minutes numeric;
  v_overtime_hours numeric;
  v_worked_hours numeric;
  v_working_days numeric;
  v_working_hours_per_day numeric;
  v_base_monthly numeric;
  v_daily_rate numeric;
  v_hourly_rate numeric;
  v_salary_type text;
  v_overtime_amount numeric;
  v_base_earnings numeric;
  v_absence_deduction numeric;
  v_late_deduction numeric;
  v_raw_deductions_total numeric;
  v_deductions_total numeric;
  v_gross numeric;
  v_net numeric;
  v_total_gross numeric := 0;
  v_total_net numeric := 0;
  v_total_bonuses numeric := 0;
  v_total_deductions numeric := 0;
  v_employee_count integer := 0;
  v_updated_count integer;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to generate payroll' USING ERRCODE = '28000';
  END IF;

  IF _tenant_id IS NULL OR _month IS NULL OR _year IS NULL
     OR _month NOT BETWEEN 1 AND 12 OR _year NOT BETWEEN 2020 AND 2100 THEN
    RAISE EXCEPTION 'Invalid payroll tenant or period' USING ERRCODE = '22023';
  END IF;

  IF NOT private.has_permission(v_actor_id, _tenant_id, 'payroll.run') THEN
    RAISE EXCEPTION 'Missing payroll.run permission' USING ERRCODE = '42501';
  END IF;

  v_is_super_owner := private.is_super_owner(v_actor_id);
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles ur
    WHERE ur.user_id = v_actor_id
      AND ur.tenant_id = _tenant_id
      AND ur.role = 'owner'
      AND ur.company_id IS NULL
      AND ur.branch_id IS NULL
  ) INTO v_is_tenant_owner;

  IF _branch_id IS NOT NULL THEN
    SELECT b.company_id
      INTO v_branch_company_id
    FROM public.branches b
    WHERE b.id = _branch_id
      AND b.tenant_id = _tenant_id
      AND b.is_active = true;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Requested branch does not exist or is inactive in this tenant'
        USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_is_super_owner AND NOT v_is_tenant_owner AND NOT EXISTS (
      SELECT 1
      FROM public.user_roles ur
      WHERE ur.user_id = v_actor_id
        AND ur.tenant_id = _tenant_id
        AND (
          (
            ur.branch_id = _branch_id
            AND (ur.company_id IS NULL OR ur.company_id IS NOT DISTINCT FROM v_branch_company_id)
          )
          OR (
            ur.branch_id IS NULL
            AND v_branch_company_id IS NOT NULL
            AND ur.company_id = v_branch_company_id
          )
        )
    ) THEN
      RAISE EXCEPTION 'Requested branch is outside the actor company/branch membership'
        USING ERRCODE = '42501';
    END IF;
  ELSIF NOT v_is_super_owner AND NOT v_is_tenant_owner THEN
    SELECT p.company_id
      INTO v_actor_company_id
    FROM public.profiles p
    WHERE p.id = v_actor_id
      AND p.tenant_id = _tenant_id;

    IF v_actor_company_id IS NULL OR NOT EXISTS (
      SELECT 1
      FROM public.user_roles ur
      WHERE ur.user_id = v_actor_id
        AND ur.tenant_id = _tenant_id
        AND ur.company_id = v_actor_company_id
        AND ur.branch_id IS NULL
    ) THEN
      RAISE EXCEPTION 'Company-wide payroll requires a matching company membership'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  v_start_date := make_date(_year, _month, 1);
  v_end_date := (v_start_date + interval '1 month - 1 day')::date;
  v_period_days := GREATEST(1, (v_end_date - v_start_date + 1))::numeric;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(_tenant_id::text || ':' || _year::text || ':' || _month::text, 0)
  );

  SELECT pr.id, pr.created_by
    INTO v_run_id, v_existing_created_by
  FROM public.payroll_runs pr
  WHERE pr.tenant_id = _tenant_id
    AND pr.branch_id IS NOT DISTINCT FROM _branch_id
    AND pr.period_year = _year
    AND pr.period_month = _month
    AND pr.status <> 'rejected'
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing_created_by IS DISTINCT FROM v_actor_id THEN
      RAISE EXCEPTION 'Payroll cycle already exists for this tenant, branch, and period'
        USING ERRCODE = '23505';
    END IF;

    SELECT count(*)::integer,
           round(coalesce(sum(pi.gross), 0), 2),
           round(coalesce(sum(pi.net), 0), 2),
           round(coalesce(sum(pi.bonuses_total), 0), 2),
           round(coalesce(sum(pi.deductions_total), 0), 2),
           count(*) FILTER (
             WHERE round(pi.net, 2) IS DISTINCT FROM round(pi.gross - pi.deductions_total, 2)
           )::integer
      INTO v_employee_count,
           v_existing_total_gross,
           v_existing_total_net,
           v_existing_total_bonuses,
           v_existing_total_deductions,
           v_existing_invalid_items
    FROM public.payroll_items pi
    WHERE pi.tenant_id = _tenant_id
      AND pi.payroll_run_id = v_run_id;

    IF v_employee_count = 0 THEN
      RAISE EXCEPTION 'Existing payroll cycle % has no employee snapshots; reconcile it before retrying', v_run_id
        USING ERRCODE = '23514';
    END IF;

    IF round((SELECT pr.total_gross FROM public.payroll_runs pr WHERE pr.id = v_run_id AND pr.tenant_id = _tenant_id), 2)
         IS DISTINCT FROM v_existing_total_gross
       OR round((SELECT pr.total_net FROM public.payroll_runs pr WHERE pr.id = v_run_id AND pr.tenant_id = _tenant_id), 2)
         IS DISTINCT FROM v_existing_total_net
       OR round((SELECT pr.total_bonuses FROM public.payroll_runs pr WHERE pr.id = v_run_id AND pr.tenant_id = _tenant_id), 2)
         IS DISTINCT FROM v_existing_total_bonuses
       OR round((SELECT pr.total_deductions FROM public.payroll_runs pr WHERE pr.id = v_run_id AND pr.tenant_id = _tenant_id), 2)
         IS DISTINCT FROM v_existing_total_deductions
       OR v_existing_invalid_items > 0 THEN
      RAISE EXCEPTION 'Existing payroll cycle % has inconsistent totals or item calculations; reconcile it before retrying', v_run_id
        USING ERRCODE = '23514';
    END IF;

    RETURN jsonb_build_object(
      'run_id', v_run_id,
      'employees_count', v_employee_count
    );
  END IF;

  INSERT INTO public.payroll_runs (
    tenant_id, branch_id, period_month, period_year, status, created_by
  ) VALUES (
    _tenant_id, _branch_id, _month, _year, 'draft', v_actor_id
  )
  RETURNING id INTO v_run_id;

  FOR v_employee IN
    SELECT
      e.id,
      e.hire_date,
      e.base_salary,
      e.daily_salary,
      e.hourly_salary,
      e.salary_type,
      e.working_hours_per_day,
      e.working_days_per_month
    FROM public.employees e
    WHERE e.tenant_id = _tenant_id
      AND e.status = 'active'
      AND (
        (_branch_id IS NOT NULL AND e.branch_id = _branch_id)
        OR (
          _branch_id IS NULL
          AND (
            v_is_super_owner
            OR v_is_tenant_owner
            OR (
              v_actor_company_id IS NOT NULL
              AND (
                EXISTS (
                  SELECT 1
                  FROM public.branches employee_branch
                  WHERE employee_branch.id = e.branch_id
                    AND employee_branch.tenant_id = _tenant_id
                    AND employee_branch.company_id = v_actor_company_id
                )
                OR (
                  e.branch_id IS NULL
                  AND private.can_access_creator_company(_tenant_id, e.created_by)
                )
              )
            )
          )
        )
      )
    ORDER BY e.id
    FOR UPDATE OF e
  LOOP
    v_employee_count := v_employee_count + 1;

    SELECT pr.id
      INTO v_existing_run_id
    FROM public.payroll_items pi
    JOIN public.payroll_runs pr
      ON pr.id = pi.payroll_run_id
     AND pr.tenant_id = pi.tenant_id
    WHERE pi.tenant_id = _tenant_id
      AND pi.employee_id = v_employee.id
      AND pr.period_year = _year
      AND pr.period_month = _month
      AND pr.status <> 'rejected'
    LIMIT 1
    FOR UPDATE OF pr;

    IF FOUND THEN
      RAISE EXCEPTION 'Employee % already belongs to another non-rejected payroll run for this period', v_employee.id
        USING ERRCODE = '23505';
    END IF;

    v_base_monthly := COALESCE(v_employee.base_salary, 0);
    IF v_base_monthly::text IN ('NaN', 'Infinity', '-Infinity')
       OR COALESCE(v_employee.daily_salary::text, '') IN ('NaN', 'Infinity', '-Infinity')
       OR COALESCE(v_employee.hourly_salary::text, '') IN ('NaN', 'Infinity', '-Infinity')
       OR COALESCE(v_employee.working_hours_per_day::text, '') IN ('NaN', 'Infinity', '-Infinity') THEN
      RAISE EXCEPTION 'Non-finite salary configuration for employee %', v_employee.id USING ERRCODE = '22003';
    END IF;
    IF v_base_monthly < 0
       OR COALESCE(v_employee.daily_salary, 0) < 0
       OR COALESCE(v_employee.hourly_salary, 0) < 0
       OR COALESCE(v_employee.working_days_per_month, 26) < 0
       OR COALESCE(v_employee.working_hours_per_day, 8) < 0 THEN
      RAISE EXCEPTION 'Negative salary or working-time configuration for employee %', v_employee.id
        USING ERRCODE = '22023';
    END IF;
    v_working_days := GREATEST(1, COALESCE(NULLIF(v_employee.working_days_per_month, 0), 26));
    v_working_hours_per_day := GREATEST(1, COALESCE(NULLIF(v_employee.working_hours_per_day, 0), 8));
    v_daily_rate := COALESCE(NULLIF(v_employee.daily_salary, 0), v_base_monthly / v_working_days);
    v_hourly_rate := COALESCE(NULLIF(v_employee.hourly_salary, 0), v_daily_rate / v_working_hours_per_day);
    IF v_daily_rate::text IN ('NaN', 'Infinity', '-Infinity')
       OR v_hourly_rate::text IN ('NaN', 'Infinity', '-Infinity') THEN
      RAISE EXCEPTION 'Non-finite calculated salary rate for employee %', v_employee.id USING ERRCODE = '22003';
    END IF;
    v_salary_type := COALESCE(v_employee.salary_type, 'monthly');
    IF v_salary_type NOT IN ('monthly', 'daily', 'hourly') THEN
      RAISE EXCEPTION 'Unsupported salary type for employee %', v_employee.id
        USING ERRCODE = '22023';
    END IF;

    v_bonus_ids := ARRAY[]::uuid[];
    v_deduction_ids := ARRAY[]::uuid[];
    v_bonus_details := '[]'::jsonb;
    v_deduction_details := '[]'::jsonb;
    v_bonus_total := 0;
    v_manual_deductions := 0;

    FOR v_bonus IN
      SELECT b.id, b.amount, b.reason, b.bonus_type, b.applied_date
      FROM public.bonuses b
      WHERE b.tenant_id = _tenant_id
        AND b.employee_id = v_employee.id
        AND b.payroll_item_id IS NULL
        AND b.applied_date BETWEEN v_start_date AND v_end_date
      ORDER BY b.id
      FOR UPDATE OF b
    LOOP
      IF v_bonus.amount::text IN ('NaN', 'Infinity', '-Infinity') THEN
        RAISE EXCEPTION 'Non-finite bonus amount for employee %', v_employee.id USING ERRCODE = '22003';
      END IF;
      IF v_bonus.amount < 0 THEN
        RAISE EXCEPTION 'Bonus amount cannot be negative for employee %', v_employee.id USING ERRCODE = '22023';
      END IF;
      v_bonus_ids := array_append(v_bonus_ids, v_bonus.id);
      v_bonus_details := v_bonus_details || jsonb_build_array(jsonb_build_object(
        'id', v_bonus.id, 'amount', v_bonus.amount, 'reason', v_bonus.reason,
        'type', v_bonus.bonus_type, 'applied_date', v_bonus.applied_date
      ));
      v_bonus_total := v_bonus_total + v_bonus.amount;
    END LOOP;

    FOR v_deduction IN
      SELECT d.id, d.amount, d.reason, d.deduction_type, d.applied_date
      FROM public.deductions d
      WHERE d.tenant_id = _tenant_id
        AND d.employee_id = v_employee.id
        AND d.payroll_item_id IS NULL
        AND d.applied_date BETWEEN v_start_date AND v_end_date
      ORDER BY d.id
      FOR UPDATE OF d
    LOOP
      IF v_deduction.amount::text IN ('NaN', 'Infinity', '-Infinity') THEN
        RAISE EXCEPTION 'Non-finite deduction amount for employee %', v_employee.id USING ERRCODE = '22003';
      END IF;
      IF v_deduction.amount < 0 THEN
        RAISE EXCEPTION 'Deduction amount cannot be negative for employee %', v_employee.id USING ERRCODE = '22023';
      END IF;
      v_deduction_ids := array_append(v_deduction_ids, v_deduction.id);
      v_deduction_details := v_deduction_details || jsonb_build_array(jsonb_build_object(
        'id', v_deduction.id, 'amount', v_deduction.amount, 'reason', v_deduction.reason,
        'type', v_deduction.deduction_type, 'applied_date', v_deduction.applied_date
      ));
      v_manual_deductions := v_manual_deductions + v_deduction.amount;
    END LOOP;

    v_present_days := 0;
    v_half_day_absent := 0;
    v_paid_leave_days := 0;
    v_holidays := 0;
    v_leave_days := 0;
    v_unexcused_absent := 0;
    v_total_late_minutes := 0;
    v_total_early_leave_minutes := 0;
    v_overtime_hours := 0;
    v_worked_hours := 0;

    FOR v_attendance IN
      SELECT a.date, a.status, a.hours_worked, a.late_minutes, a.early_leave_minutes, a.overtime_hours
      FROM public.attendance a
      WHERE a.tenant_id = _tenant_id
        AND a.employee_id = v_employee.id
        AND a.date BETWEEN v_start_date AND v_end_date
      ORDER BY a.date
      FOR SHARE OF a
    LOOP
      IF v_attendance.hours_worked::text IN ('NaN', 'Infinity', '-Infinity')
         OR COALESCE(v_attendance.late_minutes, 0)::text IN ('NaN', 'Infinity', '-Infinity')
         OR COALESCE(v_attendance.early_leave_minutes, 0)::text IN ('NaN', 'Infinity', '-Infinity')
         OR COALESCE(v_attendance.overtime_hours, 0)::text IN ('NaN', 'Infinity', '-Infinity') THEN
        RAISE EXCEPTION 'Non-finite attendance value for employee %', v_employee.id USING ERRCODE = '22003';
      END IF;
      IF v_attendance.hours_worked < 0
         OR COALESCE(v_attendance.late_minutes, 0) < 0
         OR COALESCE(v_attendance.early_leave_minutes, 0) < 0
         OR COALESCE(v_attendance.overtime_hours, 0) < 0 THEN
        RAISE EXCEPTION 'Negative attendance values are not valid for employee %', v_employee.id
          USING ERRCODE = '22023';
      END IF;

      IF v_attendance.status IN ('present','late','early_leave','overtime','mission','training') THEN
        v_present_days := v_present_days + 1;
      ELSIF v_attendance.status = 'half_day' THEN
        v_present_days := v_present_days + 0.5;
        v_half_day_absent := v_half_day_absent + 0.5;
      ELSIF v_attendance.status IN ('holiday','weekly_holiday','official_holiday') THEN
        v_holidays := v_holidays + 1;
      ELSIF v_attendance.status IN ('leave','annual_leave','sick_leave') THEN
        v_leave_days := v_leave_days + 1;
        v_leave_is_paid := false;
        SELECT lt.is_paid INTO v_leave_is_paid
          FROM public.leave_requests lr
          JOIN public.leave_types lt
            ON lt.id = lr.leave_type_id
           AND lt.tenant_id = lr.tenant_id
         WHERE lr.tenant_id = _tenant_id
           AND lr.employee_id = v_employee.id
           AND lr.status = 'approved'
           AND v_attendance.date BETWEEN lr.start_date AND lr.end_date
         ORDER BY lr.approved_at DESC NULLS LAST, lr.created_at DESC
         LIMIT 1
         FOR SHARE OF lr, lt;
        IF FOUND AND v_leave_is_paid IS TRUE THEN
          v_paid_leave_days := v_paid_leave_days + 1;
        ELSE
          v_unexcused_absent := v_unexcused_absent + 1;
        END IF;
      ELSIF v_attendance.status = 'absent_excused' THEN
        v_leave_days := v_leave_days + 1;
      ELSIF v_attendance.status IN ('absent','absent_unexcused','suspended') THEN
        v_unexcused_absent := v_unexcused_absent + 1;
      END IF;

      v_total_late_minutes := v_total_late_minutes + COALESCE(v_attendance.late_minutes, 0);
      v_total_early_leave_minutes := v_total_early_leave_minutes + COALESCE(v_attendance.early_leave_minutes, 0);
      v_overtime_hours := v_overtime_hours + COALESCE(v_attendance.overtime_hours, 0);
      v_worked_hours := v_worked_hours + COALESCE(v_attendance.hours_worked, 0);
    END LOOP;

    v_overtime_amount := round(v_overtime_hours * v_hourly_rate * 1.5, 2);
    IF v_salary_type = 'daily' THEN
      v_base_earnings := (v_present_days + v_paid_leave_days) * v_daily_rate;
    ELSIF v_salary_type = 'hourly' THEN
      v_base_earnings := GREATEST(0, v_worked_hours + (v_paid_leave_days * v_working_hours_per_day) - v_overtime_hours) * v_hourly_rate;
    ELSE
      -- Monthly pro-rata calculation based on employee hire_date within the period.
      IF v_employee.hire_date IS NOT NULL AND v_employee.hire_date > v_end_date THEN
        v_base_earnings := 0;
      ELSIF v_employee.hire_date IS NOT NULL AND v_employee.hire_date > v_start_date THEN
        v_active_days := GREATEST(0, (v_end_date - v_employee.hire_date + 1))::numeric;
        v_base_earnings := round(v_base_monthly * (v_active_days / v_period_days), 2);
      ELSE
        v_base_earnings := v_base_monthly;
      END IF;
    END IF;

    v_absence_deduction := CASE
      WHEN v_salary_type = 'monthly' THEN round((v_unexcused_absent + v_half_day_absent) * v_daily_rate, 2)
      ELSE 0
    END;
    v_late_deduction := CASE
      WHEN v_salary_type = 'hourly' THEN 0
      ELSE round(((v_total_late_minutes + v_total_early_leave_minutes) / 60) * v_hourly_rate, 2)
    END;

    v_raw_deductions_total := round(v_manual_deductions + v_absence_deduction + v_late_deduction, 2);
    v_gross := round(v_base_earnings + v_bonus_total + v_overtime_amount, 2);

    IF v_raw_deductions_total > v_gross THEN
      v_deductions_total := v_gross;
      v_net := 0;
      v_deduction_details := v_deduction_details || jsonb_build_array(jsonb_build_object(
        'id', null,
        'type', 'unapplied_excess_deduction',
        'reason', 'تم سقف الحسميات عند إجمالي الاستحقاق لتفادي الصافي السالب',
        'raw_deductions', v_raw_deductions_total,
        'applied_deductions', v_deductions_total,
        'unapplied_deductions', round(v_raw_deductions_total - v_deductions_total, 2),
        'requires_review', true
      ));
    ELSE
      v_deductions_total := v_raw_deductions_total;
      v_net := round(v_gross - v_deductions_total, 2);
    END IF;

    INSERT INTO public.payroll_items (
      tenant_id, payroll_run_id, employee_id, base_salary, daily_rate, hourly_rate,
      working_hours, attendance_days, overtime_hours, overtime_amount,
      absence_deduction, late_deduction, holidays_count, leave_days,
      bonuses_total, deductions_total, bonus_details, deduction_details, gross, net
    ) VALUES (
      _tenant_id, v_run_id, v_employee.id,
      CASE WHEN v_salary_type = 'monthly' THEN v_base_earnings ELSE v_base_monthly END,
      v_daily_rate, v_hourly_rate,
      v_worked_hours, v_present_days, v_overtime_hours, v_overtime_amount,
      v_absence_deduction, v_late_deduction, v_holidays, v_leave_days,
      v_bonus_total, v_deductions_total, v_bonus_details, v_deduction_details, v_gross, v_net
    )
    RETURNING id INTO v_item_id;

    IF cardinality(v_bonus_ids) > 0 THEN
      UPDATE public.bonuses
      SET payroll_item_id = v_item_id
      WHERE id = ANY(v_bonus_ids)
        AND tenant_id = _tenant_id
        AND employee_id = v_employee.id
        AND payroll_item_id IS NULL;
      GET DIAGNOSTICS v_updated_count = ROW_COUNT;
      IF v_updated_count <> cardinality(v_bonus_ids) THEN
        RAISE EXCEPTION 'Bonus rows changed while payroll was being generated for employee %', v_employee.id
          USING ERRCODE = '40001';
      END IF;
    END IF;

    IF cardinality(v_deduction_ids) > 0 THEN
      UPDATE public.deductions
      SET payroll_item_id = v_item_id
      WHERE id = ANY(v_deduction_ids)
        AND tenant_id = _tenant_id
        AND employee_id = v_employee.id
        AND payroll_item_id IS NULL;
      GET DIAGNOSTICS v_updated_count = ROW_COUNT;
      IF v_updated_count <> cardinality(v_deduction_ids) THEN
        RAISE EXCEPTION 'Deduction rows changed while payroll was being generated for employee %', v_employee.id
          USING ERRCODE = '40001';
      END IF;
    END IF;

    v_total_gross := v_total_gross + v_gross;
    v_total_net := v_total_net + v_net;
    v_total_bonuses := v_total_bonuses + v_bonus_total;
    v_total_deductions := v_total_deductions + v_deductions_total;
  END LOOP;

  IF v_employee_count = 0 THEN
    RAISE EXCEPTION 'No active employees are available in the requested scope'
      USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.payroll_runs
  SET total_gross = v_total_gross,
      total_net = v_total_net,
      total_bonuses = v_total_bonuses,
      total_deductions = v_total_deductions,
      updated_at = now()
  WHERE id = v_run_id
    AND tenant_id = _tenant_id;

  RETURN jsonb_build_object(
    'run_id', v_run_id,
    'employees_count', v_employee_count,
    'total_gross', v_total_gross,
    'total_net', v_total_net,
    'total_bonuses', v_total_bonuses,
    'total_deductions', v_total_deductions
  );
END;
$function$;

-- 3. Atomic payroll approval RPC (private DEFINER + public INVOKER wrapper)
CREATE OR REPLACE FUNCTION private.approve_payroll_run(
  _tenant_id uuid,
  _run_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_run public.payroll_runs%rowtype;
  v_approved_at timestamptz := now();
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF _tenant_id IS NULL OR _run_id IS NULL THEN
    RAISE EXCEPTION 'Tenant and payroll run identifiers are required' USING ERRCODE = '22023';
  END IF;

  IF NOT private.has_permission(v_actor, _tenant_id, 'payroll.approve') THEN
    RAISE EXCEPTION 'Permission denied: payroll.approve' USING ERRCODE = '42501';
  END IF;

  SELECT *
    INTO v_run
    FROM public.payroll_runs
   WHERE id = _run_id
     AND tenant_id = _tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payroll run not found in this tenant' USING ERRCODE = 'P0002';
  END IF;

  IF NOT private.can_access_payroll_run_record(_tenant_id, _run_id) THEN
    RAISE EXCEPTION 'Payroll run access denied' USING ERRCODE = '42501';
  END IF;

  IF v_run.status <> 'draft' THEN
    RAISE EXCEPTION 'Only a draft payroll run can be approved' USING ERRCODE = '55000';
  END IF;

  PERFORM private.assert_payroll_run_reconciled(_tenant_id, _run_id);

  UPDATE public.payroll_runs
     SET status = 'approved',
         approved_by = v_actor,
         approved_at = v_approved_at,
         updated_at = v_approved_at
   WHERE id = v_run.id
     AND tenant_id = v_run.tenant_id
     AND status = 'draft';

  RETURN jsonb_build_object(
    'run_id', v_run.id,
    'status', 'approved',
    'approved_at', v_approved_at
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.approve_payroll_run(
  _tenant_id uuid,
  _run_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.approve_payroll_run($1, $2);
$function$;

REVOKE ALL ON FUNCTION private.approve_payroll_run(uuid, uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.approve_payroll_run(uuid, uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION public.approve_payroll_run(uuid, uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.approve_payroll_run(uuid, uuid)
  TO authenticated;

COMMIT;
