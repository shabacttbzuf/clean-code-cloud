BEGIN;
SELECT plan(11);

SELECT has_function('private', 'create_payroll_run_atomic', ARRAY['uuid','uuid','integer','integer']);
SELECT has_function('public', 'create_payroll_run_atomic', ARRAY['uuid','uuid','integer','integer']);

SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid = 'private.create_payroll_run_atomic(uuid,uuid,integer,integer)'::regprocedure),
  'private payroll generator is SECURITY DEFINER'
);
SELECT ok(
  NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.create_payroll_run_atomic(uuid,uuid,integer,integer)'::regprocedure),
  'public payroll wrapper is SECURITY INVOKER'
);
SELECT ok(
  (SELECT array_to_string(proconfig, ',') ILIKE '%search_path=pg_catalog, public, private, pg_temp%'
     FROM pg_proc WHERE oid = 'private.create_payroll_run_atomic(uuid,uuid,integer,integer)'::regprocedure),
  'private payroll generator pins search_path'
);
SELECT ok(
  NOT has_function_privilege('anon', 'private.create_payroll_run_atomic(uuid,uuid,integer,integer)', 'EXECUTE'),
  'anon cannot execute private payroll generator'
);
SELECT ok(
  has_function_privilege('authenticated', 'private.create_payroll_run_atomic(uuid,uuid,integer,integer)', 'EXECUTE'),
  'authenticated can execute private payroll generator through guarded RPC'
);
SELECT ok(
  NOT has_function_privilege('anon', 'public.create_payroll_run_atomic(uuid,uuid,integer,integer)', 'EXECUTE'),
  'anon cannot execute public payroll wrapper'
);
SELECT ok(
  has_function_privilege('authenticated', 'public.create_payroll_run_atomic(uuid,uuid,integer,integer)', 'EXECUTE'),
  'authenticated can execute public payroll wrapper'
);
SELECT ok(
  (SELECT pg_get_functiondef('private.create_payroll_run_atomic(uuid,uuid,integer,integer)'::regprocedure)
    ILIKE '%private.has_permission%'
    AND pg_get_functiondef('private.create_payroll_run_atomic(uuid,uuid,integer,integer)'::regprocedure) ILIKE '%private.can_access_employee_record%'
    AND pg_get_functiondef('private.create_payroll_run_atomic(uuid,uuid,integer,integer)'::regprocedure) ILIKE '%pg_advisory_xact_lock%'
    AND pg_get_functiondef('private.create_payroll_run_atomic(uuid,uuid,integer,integer)'::regprocedure) ILIKE '%FOR UPDATE%'
    AND pg_get_functiondef('private.create_payroll_run_atomic(uuid,uuid,integer,integer)'::regprocedure) ILIKE '%FOR SHARE%'),
  'payroll generation enforces permission, employee scope, serialization and row locks'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_indexes
     WHERE schemaname='public' AND tablename='payroll_runs'
       AND indexname='uq_payroll_runs_tenant_unbranched_period'
       AND indexdef ILIKE '%created_by%'
       AND indexdef ILIKE '%status <>%'
       AND indexdef ILIKE '%rejected%'
  ),
  'unbranched payroll uniqueness is per creator and excludes rejected audit runs'
);

SELECT * FROM finish();
ROLLBACK;
