-- Preserve posted sales, purchases, payments, refunds, returns, cash sessions,
-- and payroll history. Corrections must use explicit reversal/rejection flows.
BEGIN;

CREATE POLICY financial_history_no_delete_sales
  ON public.sales AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_sale_items
  ON public.sale_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_sale_refunds
  ON public.sale_refunds AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_sale_refund_items
  ON public.sale_refund_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);

CREATE POLICY financial_history_no_delete_purchases
  ON public.purchases AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_purchase_items
  ON public.purchase_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_purchase_returns
  ON public.purchase_returns AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_purchase_return_items
  ON public.purchase_return_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);

CREATE POLICY financial_history_no_delete_payments
  ON public.payments AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_cash_sessions
  ON public.cash_sessions AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_payroll_runs
  ON public.payroll_runs AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_payroll_items
  ON public.payroll_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);

-- Pending compensation can still be corrected before payroll generation.
-- Once linked to a payroll item, its source record becomes immutable.
CREATE POLICY protect_payroll_linked_bonuses
  ON public.bonuses AS RESTRICTIVE FOR DELETE TO authenticated
  USING (payroll_item_id IS NULL);
CREATE POLICY protect_payroll_linked_deductions
  ON public.deductions AS RESTRICTIVE FOR DELETE TO authenticated
  USING (payroll_item_id IS NULL);

COMMENT ON POLICY financial_history_no_delete_sales ON public.sales IS
  'Posted sales are append-only; use cancellation/refund workflows instead of deleting invoices.';
COMMENT ON POLICY financial_history_no_delete_purchases ON public.purchases IS
  'Received purchases are append-only; use supplier-return workflows instead of deleting stock history.';
COMMENT ON POLICY financial_history_no_delete_payments ON public.payments IS
  'Payment rows are financial history and cannot be physically deleted by authenticated clients.';
COMMENT ON POLICY financial_history_no_delete_payroll_runs ON public.payroll_runs IS
  'Payroll runs, including rejected runs, remain as audit history.';
COMMENT ON POLICY protect_payroll_linked_bonuses ON public.bonuses IS
  'Bonus records linked to a payroll item cannot be deleted.';
COMMENT ON POLICY protect_payroll_linked_deductions ON public.deductions IS
  'Deduction records linked to a payroll item cannot be deleted.';

COMMIT;
