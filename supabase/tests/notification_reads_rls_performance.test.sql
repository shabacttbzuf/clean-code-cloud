BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(2);

SELECT is(
  (SELECT count(*)::integer
   FROM pg_policies
   WHERE schemaname = 'public'
     AND tablename = 'notification_reads'
     AND policyname IN (
       'notification_reads_delete_scoped',
       'notification_reads_insert_scoped',
       'notification_reads_select_scoped',
       'notification_reads_update_scoped'
     )
     AND roles = ARRAY['authenticated']::name[]
     AND (
       COALESCE(qual, '') ~* '\\(\\s*SELECT\\s+auth\\.uid\\(\\)'
       OR COALESCE(with_check, '') ~* '\\(\\s*SELECT\\s+auth\\.uid\\(\\)'
     )
  ),
  4,
  'All four notification read policies retain authenticated scope and statement-level auth.uid evaluation'
);

SELECT is(
  (SELECT count(*)::integer
   FROM pg_policies
   WHERE schemaname = 'public'
     AND tablename = 'notification_reads'
     AND policyname IN (
       'notification_reads_delete_scoped',
       'notification_reads_insert_scoped',
       'notification_reads_select_scoped',
       'notification_reads_update_scoped'
     )
     AND regexp_replace(
       COALESCE(qual, '') || ' ' || COALESCE(with_check, ''),
       '\\(\\s*SELECT\\s+auth\\.uid\\(\\)(\\s+AS\\s+[a-z_][a-z0-9_]*)?\\s*\\)',
       '',
       'gi'
     ) !~* 'auth\\.uid\\(\\)'
  ),
  4,
  'No direct per-row auth.uid calls remain in notification read policy expressions'
);

SELECT * FROM finish();
ROLLBACK;
