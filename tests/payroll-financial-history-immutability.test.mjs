import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261201180000_immutable_payroll_financial_history.sql", import.meta.url),
  "utf8",
);

test("draft payroll approval is blocked unless item snapshots and all totals reconcile", () => {
  assert.match(migration, /OLD\.status = 'draft' AND NEW\.status = 'approved'/);
  assert.match(migration, /Payroll cannot be approved without employee item snapshots/);
  assert.match(migration, /Payroll totals must match employee item snapshots before approval/);
  assert.match(migration, /pi\.gross < 0 OR pi\.net < 0/);
  assert.match(migration, /v_items_gross IS DISTINCT FROM round\(NEW\.total_gross, 2\)/);
  assert.match(migration, /v_items_net IS DISTINCT FROM round\(NEW\.total_net, 2\)/);
});

test("paid and rejected payroll runs and item snapshots cannot be rewritten or deleted", () => {
  assert.match(migration, /OLD\.status IN \('paid', 'rejected'\)/);
  assert.match(migration, /to_jsonb\(NEW\) - 'updated_at'/);
  assert.match(migration, /Payroll runs are permanent financial history/);
  assert.match(migration, /Payroll item snapshots cannot be deleted/);
  assert.match(migration, /Paid and rejected payroll item snapshots are immutable/);
});

test("payroll item updates are restricted to trusted rejection snapshot backfills", () => {
  assert.match(migration, /auth\.role\(\) IS DISTINCT FROM 'service_role'/);
  assert.match(migration, /ARRAY\['bonus_details', 'deduction_details', 'updated_at'\]/);
  assert.match(migration, /Payroll item snapshots may only be backfilled by the trusted rejection flow/);
});

test("linked bonuses and deductions can only be detached by rejection without changing source values", () => {
  assert.match(migration, /OLD\.payroll_item_id IS NULL/);
  assert.match(migration, /NEW\.payroll_item_id IS NULL/);
  assert.match(migration, /auth\.role\(\) = 'service_role'/);
  assert.match(migration, /ARRAY\['payroll_item_id', 'updated_at'\]/);
  assert.match(migration, /Linked bonuses and deductions cannot be edited or deleted/);
});

test("the guard is installed on all four payroll-history tables with a pinned SECURITY DEFINER function", () => {
  assert.equal((migration.match(/EXECUTE FUNCTION private\.guard_payroll_financial_history\(\)/g) ?? []).length, 4);
  assert.match(migration, /SECURITY DEFINER[\s\S]*SET search_path = pg_catalog, public, private, auth, pg_temp/);
  assert.match(migration, /REVOKE ALL ON FUNCTION private\.guard_payroll_financial_history\(\)[\s\S]*FROM PUBLIC, anon, authenticated, service_role/);
});
