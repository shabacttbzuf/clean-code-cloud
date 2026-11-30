-- Preserve rejected payroll runs as audit history while allowing a corrected
-- run for the same tenant/branch/period. The partial unique indexes keep active
-- runs idempotent under concurrent requests.
BEGIN;

ALTER TABLE public.payroll_runs
  DROP CONSTRAINT IF EXISTS payroll_runs_tenant_id_branch_id_period_year_period_month_key;

DROP INDEX IF EXISTS public.uq_payroll_runs_tenant_branch_period;
DROP INDEX IF EXISTS public.uq_payroll_runs_tenant_unbranched_period;

CREATE UNIQUE INDEX uq_payroll_runs_tenant_branch_period
  ON public.payroll_runs (tenant_id, branch_id, period_year, period_month)
  WHERE branch_id IS NOT NULL AND status <> 'rejected';

CREATE UNIQUE INDEX uq_payroll_runs_tenant_unbranched_period
  ON public.payroll_runs (tenant_id, period_year, period_month)
  WHERE branch_id IS NULL AND status <> 'rejected';

COMMIT;
