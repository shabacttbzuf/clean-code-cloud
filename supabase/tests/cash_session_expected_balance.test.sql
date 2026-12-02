BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(10);

SELECT ok(
  to_regprocedure('private.compute_cash_session_expected_balance(uuid)') IS NOT NULL,
  'private cash-session aggregate exists'
);
SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid = 'private.compute_cash_session_expected_balance(uuid)'::regprocedure),
  'cash-session aggregate is SECURITY DEFINER'
);
SELECT ok(
  (SELECT array_to_string(proconfig, ',') LIKE '%search_path=pg_catalog, public, private, pg_temp%'
   FROM pg_proc WHERE oid = 'private.compute_cash_session_expected_balance(uuid)'::regprocedure),
  'private cash-session aggregate pins its search_path'
);
SELECT ok(
  NOT has_function_privilege('anon', 'private.compute_cash_session_expected_balance(uuid)', 'EXECUTE')
  AND has_function_privilege('authenticated', 'private.compute_cash_session_expected_balance(uuid)', 'EXECUTE')
  AND has_function_privilege('service_role', 'private.compute_cash_session_expected_balance(uuid)', 'EXECUTE'),
  'private aggregate execute is granted only to authenticated and service_role while anon is denied'
);
SELECT ok(
  position('+ coalesce((SELECT sum(cp.amount)' IN
    (SELECT prosrc FROM pg_proc WHERE oid = 'private.compute_cash_session_expected_balance(uuid)'::regprocedure)) > 0,
  'customer collections increase expected cash'
);
SELECT ok(
  position('- coalesce((SELECT sum(sp.amount)' IN
    (SELECT prosrc FROM pg_proc WHERE oid = 'private.compute_cash_session_expected_balance(uuid)'::regprocedure)) > 0,
  'supplier cash payments decrease expected cash'
);
SELECT ok(
  position('- coalesce((SELECT sum(pr.total_net)' IN
    (SELECT prosrc FROM pg_proc WHERE oid = 'private.compute_cash_session_expected_balance(uuid)'::regprocedure)) > 0,
  'cash payroll disbursements decrease expected cash'
);
SELECT ok(
  to_regprocedure('public.get_cash_session_expected_balance(uuid)') IS NOT NULL,
  'authorized expected-cash RPC exists'
);
SELECT ok(
  has_function_privilege('authenticated', 'public.get_cash_session_expected_balance(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.get_cash_session_expected_balance(uuid)', 'EXECUTE'),
  'only authenticated callers can execute the expected-cash RPC'
);
SELECT ok(
  position('private.compute_cash_session_expected_balance' IN
    (SELECT prosrc FROM pg_proc WHERE oid = 'private.close_cash_session(uuid,numeric)'::regprocedure)) > 0,
  'cash-session close uses the same canonical aggregate'
);

SELECT * FROM finish();
ROLLBACK;
