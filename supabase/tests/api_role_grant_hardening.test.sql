BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(6);

SELECT is(
  (
    SELECT count(*)::int
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
      AND (
        has_table_privilege('anon', c.oid, 'SELECT')
        OR has_table_privilege('anon', c.oid, 'INSERT')
        OR has_table_privilege('anon', c.oid, 'UPDATE')
        OR has_table_privilege('anon', c.oid, 'DELETE')
        OR has_table_privilege('anon', c.oid, 'TRUNCATE')
        OR has_table_privilege('anon', c.oid, 'REFERENCES')
        OR has_table_privilege('anon', c.oid, 'TRIGGER')
      )
  ),
  0,
  'Anonymous API role has no direct privileges on public tables or views'
);

SELECT is(
  (
    SELECT count(*)::int
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'S'
      AND (
        has_sequence_privilege('anon', c.oid, 'USAGE')
        OR has_sequence_privilege('anon', c.oid, 'SELECT')
        OR has_sequence_privilege('anon', c.oid, 'UPDATE')
      )
  ),
  0,
  'Anonymous API role has no direct privileges on public sequences'
);

SELECT is(
  (
    SELECT count(*)::int
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p')
      AND (
        has_table_privilege('authenticated', c.oid, 'TRUNCATE')
        OR has_table_privilege('authenticated', c.oid, 'REFERENCES')
        OR has_table_privilege('authenticated', c.oid, 'TRIGGER')
      )
  ),
  0,
  'Authenticated API role has no TRUNCATE, REFERENCES or TRIGGER table privileges'
);

SELECT ok(
  NOT has_table_privilege('authenticated', 'public.expenses', 'DELETE')
  AND NOT has_table_privilege('authenticated', 'public.payroll_runs', 'DELETE')
  AND NOT has_table_privilege('authenticated', 'public.payroll_items', 'DELETE'),
  'Financial expense and payroll records cannot be directly deleted by authenticated clients'
);

SELECT ok(
  has_table_privilege('authenticated', 'public.expenses', 'SELECT')
  AND has_table_privilege('authenticated', 'public.expenses', 'INSERT')
  AND has_table_privilege('authenticated', 'public.expenses', 'UPDATE')
  AND has_table_privilege('authenticated', 'public.payroll_runs', 'SELECT')
  AND has_table_privilege('authenticated', 'public.payroll_runs', 'INSERT')
  AND has_table_privilege('authenticated', 'public.payroll_runs', 'UPDATE')
  AND has_table_privilege('authenticated', 'public.payroll_items', 'SELECT')
  AND has_table_privilege('authenticated', 'public.payroll_items', 'INSERT')
  AND has_table_privilege('authenticated', 'public.payroll_items', 'UPDATE'),
  'Authenticated expense and payroll read/create/update workflows retain their required table grants'
);

SELECT is(
  (
    SELECT count(*)::int
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname IN ('expenses', 'payroll_runs', 'payroll_items')
      AND c.relrowsecurity
  ),
  3,
  'Expense and payroll tables retain row-level security'
);

SELECT * FROM finish();
ROLLBACK;
