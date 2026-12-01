import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261201090000_idempotent_refunds_and_purchase_returns.sql", import.meta.url),
  "utf8",
);
const sales = readFileSync(new URL("../src/routes/_authenticated/sales.$id.tsx", import.meta.url), "utf8");
const purchases = readFileSync(new URL("../src/routes/_authenticated/purchases.tsx", import.meta.url), "utf8");

test("refund retry uses a persistent idempotency key and never falls back to the legacy refund RPC", () => {
  assert.match(sales, /getOrCreateIdempotencyKey/);
  assert.match(sales, /create_sale_refund_idempotent/);
  assert.match(sales, /_idempotency_key: idempotencyKey/);
  assert.match(sales, /clearIdempotencyKey\(idempotencyScope, idempotencyKey\)/);
  assert.doesNotMatch(sales, /rpc\("create_sale_refund"/);
});

test("supplier-return retry uses a persistent idempotency key and never falls back to the legacy return RPC", () => {
  assert.match(purchases, /purchase-return:/);
  assert.match(purchases, /create_purchase_return_idempotent/);
  assert.match(purchases, /_idempotency_key: idempotencyKey/);
  assert.match(purchases, /clearIdempotencyKey\(idempotencyScope, idempotencyKey\)/);
  assert.doesNotMatch(purchases, /rpc\("create_purchase_return"/);
});

test("database wrappers serialize retries and return the original committed financial record", () => {
  assert.match(migration, /sale_refunds_tenant_actor_idempotency_key_uidx/);
  assert.match(migration, /purchase_returns_tenant_actor_idempotency_key_uidx/);
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /idempotency_hash IS DISTINCT FROM v_request_hash/);
  assert.match(migration, /private\.create_sale_refund/);
  assert.match(migration, /private\.create_purchase_return/);
  assert.match(migration, /private\.can_access_branch/);
});
