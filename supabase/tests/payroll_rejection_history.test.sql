BEGIN;
SELECT plan(9);

SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%UPDATE public.payroll_items pi%',
  'rejection backfills retained payroll item snapshots'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%bonus_details = COALESCE%',
  'rejection snapshots linked bonus detail rows'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%deduction_details = COALESCE%',
  'rejection snapshots linked deduction detail rows'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%UPDATE public.bonuses%',
  'rejection releases bonus source rows for a corrected run'
);
SELECT alike(
  (SELECT prosrc FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%UPDATE public.deductions%',
  'rejection releases deduction source rows for a corrected run'
);
SELECT ok(
  (SELECT prosrc FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure) NOT LIKE '%DELETE FROM public.payroll_items%'
  AND (SELECT prosrc FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure) NOT LIKE '%total_gross = 0%',
  'rejection retains item rows and calculated totals'
);
SELECT ok(
  has_function_privilege('authenticated', 'public.reject_payroll_run(uuid,uuid,text,uuid)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.reject_payroll_run(uuid,uuid,text,uuid)', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.reject_payroll_run(uuid,uuid,text,uuid)', 'EXECUTE'),
  'public rejection wrapper is executable only by authenticated callers'
);
SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure)
  AND position('auth.uid()' in (SELECT prosrc FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure)) > 0
  AND position('_actor_id IS DISTINCT FROM v_actor' in (SELECT prosrc FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure)) > 0,
  'privileged rejection implementation derives and verifies the authenticated actor'
);
SELECT alike(
  (SELECT proconfig::text FROM pg_proc WHERE oid='private.reject_payroll_run(uuid,uuid,text,uuid)'::regprocedure),
  '%search_path=pg_catalog, public, private, auth, pg_temp%',
  'private rejection implementation pins a safe search_path'
);

SELECT * FROM finish();
ROLLBACK;
