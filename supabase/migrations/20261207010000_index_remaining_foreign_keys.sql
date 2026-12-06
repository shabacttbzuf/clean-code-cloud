-- Add covering indexes for the remaining unindexed foreign keys.
-- These indexes are additive and do not change row data or access policies.
BEGIN;

CREATE INDEX IF NOT EXISTS idx_expenses_cash_session_scope_fk
  ON public.expenses (cash_session_id, tenant_id, branch_id);

CREATE INDEX IF NOT EXISTS idx_payroll_runs_cash_session_scope_fk
  ON public.payroll_runs (cash_session_id, tenant_id, branch_id);

CREATE INDEX IF NOT EXISTS idx_payroll_runs_paid_by_fk
  ON public.payroll_runs (paid_by);

CREATE INDEX IF NOT EXISTS idx_sales_voided_by_fk
  ON public.sales (voided_by);

CREATE INDEX IF NOT EXISTS idx_expenses_payroll_run_tenant_fk
  ON public.expenses (payroll_run_id, tenant_id);

COMMIT;
