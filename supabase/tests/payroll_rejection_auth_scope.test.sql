BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(8);

SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'privileged payroll rejection implementation stays in the private schema'
);
SELECT ok(
  (SELECT NOT prosecdef FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'public payroll rejection endpoint is SECURITY INVOKER'
);
SELECT ok(
  (SELECT prosrc LIKE '%auth.uid()%' AND prosrc LIKE '%_actor_id IS DISTINCT FROM v_actor%'
     FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'rejection actor must be the authenticated user'
);
SELECT ok(
  (SELECT prosrc LIKE '%public.has_permission(v_actor, _tenant_id, ''payroll.approve'')%'
     FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'rejection checks payroll approval permission inside the database'
);
SELECT ok(
  (SELECT prosrc LIKE '%private.can_access_payroll_run_record(_tenant_id, _run_id)%'
     FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'rejection enforces tenant and branch access in the database'
);
SELECT ok(
  has_function_privilege('authenticated', 'public.reject_payroll_run(uuid,uuid,text,uuid)', 'EXECUTE'),
  'authenticated users can call the guarded public invoker wrapper'
);
SELECT ok(
  NOT has_function_privilege('anon', 'public.reject_payroll_run(uuid,uuid,text,uuid)', 'EXECUTE'),
  'anonymous users cannot call payroll rejection'
);
SELECT ok(
  (SELECT prosrc LIKE '%SELECT private.reject_payroll_run($1, $2, $3, $4)%'
     FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'public wrapper delegates only to the guarded private implementation'
);

SELECT * FROM finish();
ROLLBACK;
