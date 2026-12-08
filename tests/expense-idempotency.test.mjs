import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261201100000_idempotent_expense_creation.sql", import.meta.url),
  "utf8",
);
const expenses = readFileSync(new URL("../src/routes/_authenticated/expenses.tsx", import.meta.url), "utf8");

test("expense form uses the database idempotency RPC rather than a direct insert", () => {
  assert.match(expenses, /getOrCreateIdempotencyKey/);
  assert.match(expenses, /create_expense_idempotent/);
  assert.match(expenses, /_idempotency_key: idempotencyKey/);
  assert.match(expenses, /clearIdempotencyKey\(idempotencyScope, idempotencyKey\)/);
  assert.doesNotMatch(expenses, /from\("expenses"\)\.insert/);
});

test("expense wrapper enforces user, permission, tenant, company/branch and category scope", () => {
  assert.match(migration, /_user_id IS DISTINCT FROM v_actor_id/);
  assert.match(migration, /expenses\.create/);
  assert.match(migration, /expenses\.manage/);
  assert.match(migration, /private\.can_access_branch/);
  assert.match(migration, /private\.can_access_creator_company/);
  assert.match(migration, /expense_categories ec/);
});

test("expense retries are serialized and mismatched payload reuse is rejected", () => {
  assert.match(migration, /expenses_tenant_user_idempotency_key_uidx/);
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /idempotency_hash IS DISTINCT FROM v_request_hash/);
  assert.match(migration, /INSERT INTO private\.idempotency_write_contexts/);
  assert.doesNotMatch(migration, /set_config\('app\.idempotency_write/);
});

test("expense idempotency metadata requires a private transaction capability", () => {
  assert.match(migration, /idempotency_write_contexts/);
  assert.doesNotMatch(migration, /set_config|current_setting/);
});


test("cash expenses carry a branch-scoped cash session into the reconciliation migration", () => {
  const migration = readFileSync(new URL("../supabase/migrations/20261208010000_expense_cash_session_reconciliation.sql", import.meta.url), "utf8");
  assert.match(expenses, /_payment_method: paymentMethod/);
  assert.match(expenses, /_cash_session_id:/);
  assert.match(expenses, /cash_sessions/);
  assert.match(expenses, /setBranchId\(value\); setCashSessionId\("none"\)/);
  assert.match(expenses, /cashSessionId === "none"/);
  assert.match(migration, /cash_session_id/);
  assert.match(migration, /DROP CONSTRAINT expenses_payroll_payment_details_check/);
  assert.match(migration, /FOR UPDATE/);
  assert.match(migration, /private\.can_access_branch/);
  assert.match(migration, /sum\(e\.amount\)/);
  assert.match(migration, /payment_method = 'cash'/);
  assert.match(migration, /ADD CONSTRAINT expenses_payroll_payment_details_check/);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.create_expense_idempotent/);
  assert.match(migration, /SECURITY INVOKER/);
  assert.equal((migration.match(/sum\(e\.amount\)/g) ?? []).length, 2);
  assert.match(migration, /WHERE e\.cash_session_id = v_session\.id/);
});


test("cash payroll disbursements lock and validate the open branch session", () => {
  const migration = readFileSync(new URL("../supabase/migrations/20261208020000_lock_payroll_cash_session.sql", import.meta.url), "utf8");
  assert.match(migration, /private\.mark_payroll_paid/);
  assert.match(migration, /FROM public\.cash_sessions cs/);
  assert.match(migration, /cs\.tenant_id = _tenant_id/);
  assert.match(migration, /cs\.branch_id = v_run\.branch_id/);
  assert.match(migration, /FOR UPDATE/);
  assert.match(migration, /v_session\.status <> 'open'/);
  assert.match(migration, /cashier_id IS DISTINCT FROM v_actor/);
});
