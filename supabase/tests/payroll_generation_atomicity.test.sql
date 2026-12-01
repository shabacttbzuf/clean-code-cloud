BEGIN;
SELECT plan(15);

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
  (SELECT position('v_existing_created_by IS DISTINCT FROM v_actor_id' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'same actor retries return the existing run instead of creating duplicates'
);

SELECT ok(
  (SELECT position('v_employee_count = 0' in prosrc) > 0
      AND position('v_existing_run_gross IS DISTINCT FROM v_existing_items_gross' in prosrc) > 0
      AND position('v_existing_run_net IS DISTINCT FROM v_existing_items_net' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'legacy incomplete or total-mismatched runs fail closed instead of being returned as successful retries'
);

SELECT * FROM finish();
ROLLBACK;
