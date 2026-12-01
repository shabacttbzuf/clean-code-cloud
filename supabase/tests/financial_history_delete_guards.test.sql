BEGIN;
SELECT plan(14);

SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='sales' AND policyname='financial_history_no_delete_sales' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'sales cannot be physically deleted');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='sale_items' AND policyname='financial_history_no_delete_sale_items' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'sale items cannot be physically deleted');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='sale_refunds' AND policyname='financial_history_no_delete_sale_refunds' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'sale refunds cannot be physically deleted');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='sale_refund_items' AND policyname='financial_history_no_delete_sale_refund_items' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'sale refund items cannot be physically deleted');

SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='purchases' AND policyname='financial_history_no_delete_purchases' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'purchases cannot be physically deleted');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='purchase_items' AND policyname='financial_history_no_delete_purchase_items' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'purchase items cannot be physically deleted');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='purchase_returns' AND policyname='financial_history_no_delete_purchase_returns' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'purchase returns cannot be physically deleted');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='purchase_return_items' AND policyname='financial_history_no_delete_purchase_return_items' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'purchase return items cannot be physically deleted');

SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='payments' AND policyname='financial_history_no_delete_payments' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'payment rows cannot be physically deleted');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='cash_sessions' AND policyname='financial_history_no_delete_cash_sessions' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'cash sessions cannot be physically deleted');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='payroll_runs' AND policyname='financial_history_no_delete_payroll_runs' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'payroll runs cannot be physically deleted');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='payroll_items' AND policyname='financial_history_no_delete_payroll_items' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual='false'), 'payroll items cannot be physically deleted');

SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='bonuses' AND policyname='protect_payroll_linked_bonuses' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual ILIKE '%payroll_item_id%IS NULL%'), 'bonus can be deleted only before payroll linkage');
SELECT ok(EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='deductions' AND policyname='protect_payroll_linked_deductions' AND permissive='RESTRICTIVE' AND cmd='DELETE' AND qual ILIKE '%payroll_item_id%IS NULL%'), 'deduction can be deleted only before payroll linkage');

SELECT * FROM finish();
ROLLBACK;
