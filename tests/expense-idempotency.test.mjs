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
  assert.match(migration, /private\.can_manage_expenses/);
  assert.match(migration, /expense_categories ec/);
});

test("expense retries are serialized and mismatched payload reuse is rejected", () => {
  assert.match(migration, /expenses_tenant_user_idempotency_key_uidx/);
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /idempotency_hash IS DISTINCT FROM v_request_hash/);
  assert.match(migration, /INSERT INTO private\\.idempotency_write_contexts/);
  assert.doesNotMatch(migration, /set_config\\(\x27app\\.idempotency_write/);
});

test("expense idempotency metadata requires a private transaction capability", () => {
  assert.match(migration, /idempotency_write_contexts/);
  assert.doesNotMatch(migration, /set_config|current_setting/);
});
