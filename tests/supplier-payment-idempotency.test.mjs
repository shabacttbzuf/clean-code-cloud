import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261201130000_idempotent_supplier_payments.sql", import.meta.url),
  "utf8",
);
const suppliers = readFileSync(new URL("../src/routes/_authenticated/suppliers.tsx", import.meta.url), "utf8");

test("supplier payments use a persistent idempotency key and never direct-insert from the form", () => {
  assert.match(suppliers, /getOrCreateIdempotencyKey/);
  assert.match(suppliers, /create_supplier_payment_idempotent/);
  assert.match(suppliers, /clearIdempotencyKey\(idempotencyScope, idempotencyKey\)/);
  assert.doesNotMatch(suppliers, /from\("supplier_payments"\)\.insert/);
});

test("supplier payment creation enforces the same suppliers.manage and branch policy as RLS", () => {
  assert.match(suppliers, /hasPermission\("suppliers\.manage"\)/);
  assert.match(migration, /suppliers\.manage/);
  assert.match(migration, /private\.can_access_branch/);
  assert.match(migration, /public\.suppliers/);
  assert.match(migration, /v_supplier\.is_active/);
});

test("supplier payment retries serialize and reject changed payload reuse", () => {
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /idempotency_hash IS DISTINCT FROM v_request_hash/);
  assert.match(migration, /extensions\.digest/);
  assert.match(migration, /INSERT INTO private\.idempotency_write_contexts/);
  assert.match(migration, /v_session.status <> 'open'/);
  assert.match(migration, /v_session.cashier_id <> v_actor_id/);
  assert.ok(migration.indexOf('RETURN v_payment;') < migration.indexOf("v_session.status <> 'open'"));
});
