BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(5);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'get_cash_session_expected_balance'
      AND NOT p.prosecdef
  ),
  'Expected-cash RPC remains a public SECURITY INVOKER wrapper'
);

SELECT ok(
  has_function_privilege('authenticated', 'public.get_cash_session_expected_balance(uuid)'::regprocedure, 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.get_cash_session_expected_balance(uuid)'::regprocedure, 'EXECUTE'),
  'Expected-cash RPC is executable only by authenticated API users'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'private' AND p.proname = 'compute_cash_session_expected_balance'
      AND p.prosecdef
  ),
  'Payroll-aware aggregate implementation remains in the private schema'
);

SELECT ok(
  has_function_privilege('authenticated', 'private.compute_cash_session_expected_balance(uuid)'::regprocedure, 'EXECUTE')
  AND NOT has_function_privilege('anon', 'private.compute_cash_session_expected_balance(uuid)'::regprocedure, 'EXECUTE'),
  'Authenticated invoker can call the scope-checked private aggregate; anon cannot'
);

SELECT ok(
  position('private.compute_cash_session_expected_balance(v_session.id)' in pg_get_functiondef('private.close_cash_session(uuid,numeric)'::regprocedure)) > 0,
  'Cash-session close uses the shared expected-cash aggregate'
);

SELECT * FROM finish();
ROLLBACK;
