import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const guardMigration = read("../supabase/migrations/20261201110000_secure_idempotency_metadata_context.sql");
const wrappers = [
  read("../supabase/migrations/20261201060000_pos_purchase_idempotency.sql"),
  read("../supabase/migrations/20261201090000_idempotent_refunds_and_purchase_returns.sql"),
  read("../supabase/migrations/20261201100000_idempotent_expense_creation.sql"),
];

test("idempotency metadata guard consumes a transaction-bound, backend-bound private capability", () => {
  assert.match(guardMigration, /transaction_id bigint NOT NULL/);
  assert.match(guardMigration, /backend_pid integer NOT NULL/);
  assert.match(guardMigration, /actor_id uuid NOT NULL/);
  assert.match(guardMigration, /txid_current\(\)/);
  assert.match(guardMigration, /pg_backend_pid\(\)/);
  assert.match(guardMigration, /DELETE FROM private\.idempotency_write_contexts/);
  assert.doesNotMatch(guardMigration, /current_setting/);
  assert.match(guardMigration, /REVOKE ALL ON TABLE private\.idempotency_write_contexts FROM PUBLIC, anon, authenticated, service_role/);
});

test("every idempotency write wrapper registers its own one-time metadata capability", () => {
  for (const migration of wrappers) {
    assert.match(migration, /INSERT INTO private\.idempotency_write_contexts/);
    assert.doesNotMatch(migration, /set_config\('app\.idempotency_write'/);
  }
});
