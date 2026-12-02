BEGIN;
SELECT plan(12);

SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%UPDATE public.payroll_items pi%',
  'rejection backfills retained payroll item snapshots'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%bonus_details = COALESCE%',
  'rejection snapshots linked bonus detail rows'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%deduction_details = COALESCE%',
  'rejection snapshots linked deduction detail rows'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%UPDATE public.bonuses%',
  'rejection releases bonus source rows for a corrected run'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%UPDATE public.deductions%',
  'rejection releases deduction source rows for a corrected run'
);
SELECT ok(
  (SELECT prosrc FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure) NOT LIKE '%DELETE FROM public.payroll_items%'
  AND (SELECT prosrc FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure) NOT LIKE '%total_gross = 0%',
  'rejection retains item rows and calculated totals'
);
SELECT ok(
  has_function_privilege('service_role', 'public.reject_payroll_run(uuid,uuid,text,uuid)', 'EXECUTE')
  AND NOT has_function_privilege('authenticated', 'public.reject_payroll_run(uuid,uuid,text,uuid)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.reject_payroll_run(uuid,uuid,text,uuid)', 'EXECUTE'),
  'rejection remains restricted to trusted server execution'
);
SELECT alike(
  (SELECT proconfig::text FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%search_path=pg_catalog, public, pg_temp%',
  'rejection function pins a safe search_path'
);

SELECT ok(
  (SELECT prosrc LIKE '%private.has_permission(_actor_id, _tenant_id, ''payroll.approve'')%'
   FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'rejection revalidates payroll approval permission for the supplied actor'
);
SELECT ok(
  (SELECT prosrc LIKE '%private.can_access_branch(_actor_id, _tenant_id, locked_run.branch_id)%'
   FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'branch payroll rejection requires the actor branch scope'
);
SELECT ok(
  to_regprocedure('private.can_access_creator_company_for_actor(uuid,uuid,uuid)') IS NOT NULL
  AND (SELECT prosrc NOT LIKE '%auth.uid()%' FROM pg_proc WHERE oid='private.can_access_creator_company_for_actor(uuid,uuid,uuid)'::regprocedure),
  'actor-based creator-company scope helper never trusts the service role auth.uid context'
);
SELECT ok(
  (SELECT prosrc LIKE '%Company-wide payroll is outside the actor scope%'
   FROM pg_proc WHERE oid='public.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  'company-wide payroll rejection is restricted to matching company or tenant owners'
);

SELECT * FROM finish();
ROLLBACK;
