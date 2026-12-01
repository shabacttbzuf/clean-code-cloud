import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const guardMigration = readFileSync(new URL("../supabase/migrations/20261201110000_secure_idempotency_metadata_context.sql", import.meta.url), "utf8");
const refundsMigration = readFileSync(new URL("../supabase/migrations/20261201090000_idempotent_refunds_and_purchase_returns.sql", import.meta.url), "utf8");
const migration = readFileSync(
  new URL("../supabase/migrations/20261201060000_pos_purchase_idempotency.sql", import.meta.url),
  "utf8",
);
const pos = readFileSync(new URL("../src/routes/_authenticated/pos.tsx", import.meta.url), "utf8");
const purchases = readFileSync(new URL("../src/routes/_authenticated/purchases.tsx", import.meta.url), "utf8");
const saleDetail = readFileSync(new URL("../src/routes/_authenticated/sales.$id.tsx", import.meta.url), "utf8");

const standardPosWrapper = migration.split("CREATE OR REPLACE FUNCTION private.create_pos_order_idempotent")[1]?.split("$function$;")[0] ?? "";
const promotionPosWrapper = migration.split("CREATE OR REPLACE FUNCTION private.create_pos_order_with_promotion_idempotent")[1]?.split("$function$;")[0] ?? "";
const purchaseWrapper = migration.split("CREATE OR REPLACE FUNCTION private.create_purchase_with_items_idempotent")[1]?.split("$function$;")[0] ?? "";

test("POS checkout uses stable request keys for standard and promotional sales", () => {
  assert.match(pos, /getOrCreateIdempotencyKey/);
  assert.match(pos, /create_pos_order_idempotent/);
  assert.match(pos, /create_pos_order_with_promotion_idempotent/);
  assert.match(pos, /_idempotency_key: idempotencyKey/);
  assert.match(pos, /clearIdempotencyKey\(idempotencyScope, idempotencyKey\)/);
  assert.match(pos, /if \(isMissingRpc\(saleErr\)\)[\s\S]*throw new Error/);
  assert.doesNotMatch(pos, /rpc\("create_pos_order"/);
  assert.doesNotMatch(pos, /rpc\("create_sale_with_customer"/);
});

test("purchase submission fails closed until the idempotent database RPC is installed", () => {
  assert.match(purchases, /getOrCreateIdempotencyKey/);
  assert.match(purchases, /create_purchase_with_items_idempotent/);
  assert.doesNotMatch(purchases, /supabase\.rpc as any/);
  assert.match(purchases, /_idempotency_key: idempotencyKey/);
  assert.match(purchases, /if \(isMissingRpc\(error\)\)[\s\S]*throw new Error/);
  assert.doesNotMatch(purchases, /rpc\("create_purchase_with_items"/);
  assert.match(purchases, /clearIdempotencyKey\(idempotencyScope, idempotencyKey\)/);
});

test("database idempotency stores unique keys and rejects mismatched request reuse", () => {
  assert.match(migration, /sales_tenant_cashier_idempotency_key_uidx/);
  assert.match(migration, /purchases_tenant_user_idempotency_key_uidx/);
  assert.match(migration, /idempotency_hash IS DISTINCT FROM v_request_hash/);
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /trg_guard_sales_idempotency_metadata/);
  assert.match(migration, /trg_guard_purchases_idempotency_metadata/);
  assert.match(migration, /trg_guard_sales_idempotency_insert/);
  assert.match(migration, /trg_guard_purchases_idempotency_insert/);
  assert.match(migration, /idempotency_write_contexts/);
  assert.match(guardMigration, /private\\.idempotency_write_contexts/);
  assert.doesNotMatch(guardMigration, /current_setting/);
  assert.match(refundsMigration, /create_sale_refund_idempotent/);
  assert.match(refundsMigration, /create_purchase_return_idempotent/);
  assert.match(migration, /private\.create_pos_order_with_promotion/);
  assert.match(migration, /private\.create_purchase_with_items/);
  assert.doesNotMatch(migration, /auth\.role\(\)/);
});

test("all three idempotency wrappers create a private one-row write capability before updating", () => {
  const marker = /INSERT INTO private\\.idempotency_write_contexts/g;
  for (const [name, wrapper] of [
    ["standard POS", standardPosWrapper],
    ["promotion POS", promotionPosWrapper],
    ["purchase", purchaseWrapper],
  ]) {
    assert.ok(wrapper.includes("UPDATE public."), `${name} wrapper updates its source row`);
    assert.equal((wrapper.match(marker) ?? []).length, 1, `${name} wrapper creates exactly one private write capability`);
  }
});

test("idempotent retries return the original record before checking branch activity", () => {
  const posStart = migration.indexOf("CREATE OR REPLACE FUNCTION private.create_pos_order_idempotent");
  const promoStart = migration.indexOf("CREATE OR REPLACE FUNCTION private.create_pos_order_with_promotion_idempotent");
  const purchaseStart = migration.indexOf("CREATE OR REPLACE FUNCTION private.create_purchase_with_items_idempotent");
  const posBody = migration.slice(posStart, promoStart);
  const promoBody = migration.slice(promoStart, purchaseStart);
  const purchaseBody = migration.slice(purchaseStart);
  assert.ok(posBody.indexOf("SELECT s.* INTO v_sale") < posBody.indexOf("b.is_active = true"));
  assert.ok(promoBody.indexOf("SELECT s.* INTO v_sale") < promoBody.indexOf("b.is_active = true"));
  assert.ok(purchaseBody.indexOf("SELECT p.* INTO v_purchase") < purchaseBody.indexOf("b.is_active = true"));
});

test("refunds and supplier returns use server idempotency RPCs and stable retry keys", () => {
  assert.match(saleDetail, /create_sale_refund_idempotent/);
  assert.match(saleDetail, /getOrCreateIdempotencyKey/);
  assert.match(saleDetail, /clearIdempotencyKey/);
  assert.match(purchases, /create_purchase_return_idempotent/);
  assert.match(purchases, /getOrCreateIdempotencyKey/);
  assert.match(purchases, /clearIdempotencyKey/);
  assert.match(refundsMigration, /pg_advisory_xact_lock/);
  assert.match(refundsMigration, /idempotency_hash IS DISTINCT FROM v_request_hash/);
});
