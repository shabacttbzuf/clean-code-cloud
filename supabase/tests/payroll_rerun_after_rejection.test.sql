BEGIN;
SELECT plan(3);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public'
      AND tablename = 'payroll_runs'
      AND indexname = 'uq_payroll_runs_tenant_branch_period'
      AND indexdef ILIKE '%WHERE%status <>%rejected%'
  ),
  'branch payroll uniqueness excludes rejected audit runs'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public'
      AND tablename = 'payroll_runs'
      AND indexname = 'uq_payroll_runs_tenant_unbranched_period'
      AND indexdef ILIKE '%WHERE%status <>%rejected%'
  ),
  'unbranched payroll uniqueness excludes rejected audit runs'
);

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.payroll_runs'::regclass
      AND conname = 'payroll_runs_tenant_id_branch_id_period_year_period_month_key'
  ),
  'legacy unconditional unique constraint is removed'
);

SELECT * FROM finish();
ROLLBACK;
