-- Read-only verification script for Supabase SQL Editor / psql.
-- Checks that all RPCs, tables, and security invariants expected by the frontend exist.

WITH expected_rpcs(proname, expected_min_args) AS (
  VALUES
    ('create_tenant_with_owner', 3),
    ('create_sale_with_items', 7),
    ('create_pos_order', 15),
    ('create_pos_order_idempotent', 16),
    ('create_pos_order_with_promotion_idempotent', 17),
    ('void_sale_idempotent', 4),
    ('create_sale_refund_idempotent', 6),
    ('create_purchase_with_items', 7),
    ('create_purchase_with_items_idempotent', 8),
    ('create_purchase_return_idempotent', 5),
    ('get_cash_session_expected', 1),
    ('close_cash_session', 2),
    ('adjust_inventory_balance', 5),
    ('create_expense_idempotent', 10),
    ('create_supplier_payment_idempotent', 9),
    ('record_customer_payment', 8),
    ('run_monthly_payroll', 4),
    ('approve_payroll_run', 2),
    ('mark_payroll_paid', 5),
    ('reject_payroll_run', 4),
    ('record_marketing_campaign_event', 2),
    ('get_marketing_campaign_analytics', 1),
    ('get_super_owner_status', 0),
    ('is_super_owner', 1),
    ('has_permission', 3)
)
SELECT
  e.proname AS rpc_name,
  EXISTS (
    SELECT 1
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = e.proname
      AND p.pronargs >= e.expected_min_args
  ) AS exists_in_public,
  COALESCE((
    SELECT bool_or(p.prosecdef)
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = e.proname
  ), false) AS is_public_security_definer
FROM expected_rpcs e
ORDER BY e.proname;

-- Verify zero authenticated-callable SECURITY DEFINER functions remain in public
SELECT
  n.nspname AS schema_name,
  p.proname AS function_name,
  pg_get_function_identity_arguments(p.oid) AS args
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.prosecdef
  AND (
    has_function_privilege('anon', p.oid, 'EXECUTE')
    OR has_function_privilege('authenticated', p.oid, 'EXECUTE')
  )
ORDER BY p.proname;

-- Verify required restaurant_tables, sales, and payroll_items columns
SELECT table_name, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'public'
  AND (
    (table_name = 'sales' AND column_name IN ('status', 'order_type', 'table_id', 'table_name_snapshot', 'idempotency_key', 'void_idempotency_key', 'void_reason'))
    OR (table_name = 'restaurant_tables' AND column_name IN ('current_sale_id', 'status', 'capacity'))
    OR (table_name = 'payroll_items' AND column_name IN ('deductions_total', 'deduction_details', 'net', 'gross'))
    OR (table_name = 'profiles' AND column_name IN ('must_change_password', 'status', 'branch_id'))
  )
ORDER BY table_name, column_name;
