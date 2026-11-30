import test from "node:test";
import assert from "node:assert/strict";
import {
  clearIdempotencyKey,
  getOrCreateIdempotencyKey,
} from "../src/lib/idempotency.mjs";

function installSessionStorage() {
  const values = new Map();
  const sessionStorage = {
    getItem: (key) => values.has(key) ? values.get(key) : null,
    setItem: (key, value) => values.set(key, String(value)),
    removeItem: (key) => values.delete(key),
  };
  Object.defineProperty(globalThis, "window", {
    configurable: true,
    value: { sessionStorage },
  });
  return values;
}

test("same scope and payload reuse the pending idempotency key", () => {
  installSessionStorage();
  const payload = { tenant_id: "t1", branch_id: "b1", items: [{ product_id: "p1", quantity: 2 }] };
  const first = getOrCreateIdempotencyKey("pos:t1:u1:b1:s1", payload);
  const retry = getOrCreateIdempotencyKey("pos:t1:u1:b1:s1", payload);
  assert.equal(retry, first);
});

test("different payloads keep separate pending keys in the same scope", () => {
  installSessionStorage();
  const first = getOrCreateIdempotencyKey("purchase:t1:u1:b1", { supplier_id: "s1", total: 10 });
  const second = getOrCreateIdempotencyKey("purchase:t1:u1:b1", { supplier_id: "s1", total: 20 });
  assert.notEqual(second, first);
  assert.equal(getOrCreateIdempotencyKey("purchase:t1:u1:b1", { supplier_id: "s1", total: 10 }), first);
});

test("clearing a successful request leaves other pending keys intact", () => {
  const values = installSessionStorage();
  const first = getOrCreateIdempotencyKey("pos:t1:u1:b1:s1", { total: 10 });
  const second = getOrCreateIdempotencyKey("pos:t1:u1:b1:s1", { total: 20 });
  clearIdempotencyKey("pos:t1:u1:b1:s1", first);
  assert.equal(getOrCreateIdempotencyKey("pos:t1:u1:b1:s1", { total: 20 }), second);
  const stored = [...values.values()].join("");
  assert.ok(stored.includes(second));
  assert.ok(!stored.includes(first));
});

test("clearing a non-matching key cannot remove another pending request", () => {
  installSessionStorage();
  const key = getOrCreateIdempotencyKey("purchase:t1:u1:b1", { reference: "PO-1" });
  clearIdempotencyKey("purchase:t1:u1:b1", "not-the-key");
  assert.equal(getOrCreateIdempotencyKey("purchase:t1:u1:b1", { reference: "PO-1" }), key);
});

test("in-memory fallback reuses request keys when browser storage is unavailable", () => {
  Object.defineProperty(globalThis, "window", {
    configurable: true,
    value: undefined,
  });
  const payload = { tenant_id: "t2", total: 40 };
  const first = getOrCreateIdempotencyKey("purchase:t2:u2:b2", payload);
  const retry = getOrCreateIdempotencyKey("purchase:t2:u2:b2", payload);
  assert.equal(retry, first);
  clearIdempotencyKey("purchase:t2:u2:b2", first);
  assert.notEqual(getOrCreateIdempotencyKey("purchase:t2:u2:b2", payload), first);
});
