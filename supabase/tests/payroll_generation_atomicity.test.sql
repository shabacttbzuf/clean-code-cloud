BEGIN;
SELECT plan(14);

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

SELECT like(
  (SELECT prosrc FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  '%pg_advisory_xact_lock%',
  'payroll generation serializes concurrent runs for a tenant period'
);

SELECT like(
  (SELECT prosrc FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  '%FOR UPDATE%',
  'employee, bonus, and deduction rows are locked during generation'
);

SELECT like(
  (SELECT prosrc FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  '%payroll_item_id IS NULL%',
  'only unclaimed bonus and deduction rows are consumed'
);

SELECT like(
  (SELECT prosrc FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  '%status <> ''rejected''%',
  'rejected payroll history does not block a corrected generation'
);

SELECT ok(
  (SELECT position('v_existing_created_by IS DISTINCT FROM v_actor_id' in prosrc) > 0
   FROM pg_proc WHERE oid = 'private.run_monthly_payroll(uuid,uuid,integer,integer)'::regprocedure),
  'same actor retries return the existing run instead of creating duplicates'
);

SELECT * FROM finish();
ROLLBACK;
