BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(3);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE p.prosecdef
      AND n.nspname IN ('public', 'private')
  ),
  'Application SECURITY DEFINER functions are present for catalog verification'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE p.prosecdef
      AND n.nspname IN ('public', 'private')
      AND NOT EXISTS (
        SELECT 1
        FROM unnest(coalesce(p.proconfig, ARRAY[]::text[])) AS setting(value)
        WHERE setting.value LIKE 'search_path=pg_catalog,%'
      )
  ),
  0,
  'Every application SECURITY DEFINER function pins pg_catalog first in search_path'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE p.prosecdef
      AND n.nspname IN ('public', 'private')
      AND has_function_privilege('anon', p.oid, 'EXECUTE')
  ),
  0,
  'No application SECURITY DEFINER function is executable by anon'
);

SELECT * FROM finish();
ROLLBACK;
