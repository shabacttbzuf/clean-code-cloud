import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261201110000_customer_payment_idempotency_fingerprint.sql", import.meta.url),
  "utf8",
);
const customers = readFileSync(new URL("../src/routes/_authenticated/customers.tsx", import.meta.url), "utf8");

test("customer collection uses persistent idempotency keys across retries and reloads", () => {
  assert.match(customers, /getOrCreateIdempotencyKey/);
  assert.match(customers, /record_customer_payment/);
  assert.match(customers, /_idempotency_key: requestKey/);
  assert.match(customers, /clearIdempotencyKey\(idempotencyScope, requestKey\)/);
  assert.doesNotMatch(customers, /paymentKey/);
});

test("same-key customer payment retries serialize and compare a complete SHA-256 fingerprint", () => {
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /idempotency_hash IS DISTINCT FROM v_request_hash/);
  assert.match(migration, /extensions\.digest/);
  assert.match(migration, /_cash_session_id/);
  assert.match(migration, /_reference/);
  assert.match(migration, /_notes/);
});

test("customer payment fingerprint is backfilled before it becomes required", () => {
  const backfill = migration.indexOf("UPDATE public.customer_payments cp");
  const notNull = migration.indexOf("ALTER COLUMN idempotency_hash SET NOT NULL");
  assert.ok(backfill >= 0 && backfill < notNull);
});
