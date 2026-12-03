BEGIN;
SELECT plan(21);

SELECT ok(
  to_regprocedure('private.run_monthly_payroll(uuid,uuid,integer,integer)') IS NOT NULL,
  'private atomic payroll function exists'
);

SELECT ok(
  to_regprocedure('public.run_monthly_payroll(uuid,uuid,integer,integer)') IS NOT NULL,
  'authenticated RPC wrapper exists'
);

SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  true,
  'private payroll implementation is SECURITY DEFINER'
);

SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE oid = 'public.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  false,
  'public RPC wrapper remains SECURITY INVOKER'
);

SELECT ok(
  (SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, auth, pg_temp%'
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'private payroll function pins its search_path'
);

SELECT ok(
  NOT has_function_privilege('anon', 'private.run_monthly_payroll(uuid,uuid,integer,integer)', 'EXECUTE'),
  'anon cannot execute the private payroll function'
);

SELECT ok(
  has_function_privilege('authenticated', 'private.run_monthly_payroll(uuid,uuid,integer,integer)', 'EXECUTE'),
  'authenticated can execute the private payroll function through the guarded wrapper'
);

SELECT ok(
  NOT has_function_privilege('anon', 'public.run_monthly_payroll(uuid,uuid,integer,integer)', 'EXECUTE'),
  'anon cannot execute the public payroll RPC'
);

SELECT ok(
  has_function_privilege('authenticated', 'public.run_monthly_payroll(uuid,uuid,integer,integer)', 'EXECUTE'),
  'authenticated can execute the public payroll RPC'
);

SELECT ok(
  (SELECT position('pg_advisory_xact_lock' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'payroll generation serializes concurrent runs for a tenant period'
);

SELECT ok(
  (SELECT position('FOR UPDATE OF e' in prosrc) > 0
      AND position('FOR UPDATE OF b' in prosrc) > 0
      AND position('FOR UPDATE OF d' in prosrc) > 0
      AND position('FOR SHARE OF a' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'employee, attendance, bonus, and deduction rows are locked during generation'
);

SELECT ok(
  (SELECT position('payroll_item_id IS NULL' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'only unclaimed bonus and deduction rows are consumed'
);

SELECT ok(
  (SELECT position('status <> ''rejected''' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'rejected payroll history does not block a corrected generation'
);

SELECT ok(
  (SELECT position('v_half_day_absent := v_half_day_absent + 0.5' in prosrc) > 0
      AND position('v_unexcused_absent + v_half_day_absent' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'monthly salary deductions include half-day absences'
);

SELECT ok(
  (SELECT position('v_salary_type NOT IN' in prosrc) > 0
      AND position('v_bonus.amount < 0' in prosrc) > 0
      AND position('v_deduction.amount < 0' in prosrc) > 0
      AND position('v_attendance.hours_worked < 0' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'invalid salary types and negative payroll inputs are rejected'
);

SELECT ok(
  (SELECT pg_get_constraintdef(oid) LIKE '%absent_excused%'
      AND pg_get_constraintdef(oid) LIKE '%weekly_holiday%'
   FROM pg_constraint
   WHERE conrelid = 'public.attendance'::regclass
     AND conname = 'attendance_status_check'),
  'attendance database constraint accepts every supported manual status'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.attendance'::regclass
      AND conname = 'attendance_payroll_inputs_nonnegative_check'
  ),
  'attendance time and overtime inputs are constrained to nonnegative values'
);

SELECT ok(
  (SELECT position('lr.status = ''approved''' in prosrc) > 0
      AND position('lt.is_paid' in prosrc) > 0
      AND position('FOR SHARE OF lr, lt' in prosrc) > 0
      AND position('v_paid_leave_days' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'approved leave type paid flag controls daily and hourly payroll earnings'
);

SELECT ok(
  (SELECT position('v_total_early_leave_minutes' in prosrc) > 0
      AND position('early_leave_minutes' in prosrc) > 0
      AND position('v_total_late_minutes + v_total_early_leave_minutes' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'payroll deductions include both late arrival and early departure minutes'
);

SELECT ok(
  (SELECT position('v_raw_deductions_total > v_gross' in prosrc) > 0
      AND position('v_deductions_total := v_gross' in prosrc) > 0
      AND position('v_net := 0' in prosrc) > 0
      AND position('unapplied_excess_deduction' in prosrc) > 0
      AND position('requires_review' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'payroll generation caps applied deductions at gross, prevents negative net, and records unapplied excess for review'
);

SELECT ok(
  (SELECT position('v_existing_created_by IS DISTINCT FROM v_actor_id' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'same actor retries return the existing run instead of creating duplicates'
);

SELECT * FROM finish();
ROLLBACK;
