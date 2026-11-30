import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const cases = [
  ["categories", "../src/routes/_authenticated/categories.tsx", /queryKey: \["categories", tenantId, userId, membership\?\.company_id/],
  ["customers", "../src/routes/_authenticated/customers.tsx", /queryKey: \["customers", tenantId, userId, membership\?\.company_id/],
  ["expenses", "../src/routes/_authenticated/expenses.tsx", /queryKey: \["expenses", tenantId, userId, membership\?\.company_id/],
  ["inventory", "../src/routes/_authenticated/inventory.index.tsx", /queryKey: \["inventory", tenantId, userId, membership\?\.company_id/],
  ["inventory movements", "../src/routes/_authenticated/inventory.movements.tsx", /queryKey: \["inventory-movements", tenantId, userId, membership\?\.company_id/],
  ["notifications", "../src/routes/_authenticated/notifications.tsx", /queryKey: \["notifications-list", tenantId, user\?\.id, membership\?\.company_id/],
  ["POS customers", "../src/routes/_authenticated/pos.tsx", /queryKey: \["pos-customers", tenantId, userId, membership\?\.company_id/],
  ["products", "../src/routes/_authenticated/products.tsx", /queryKey: \["products", tenantId, userId, membership\?\.company_id/],
  ["purchases", "../src/routes/_authenticated/purchases.tsx", /queryKey: \["purchases", tenantId, userId, membership\?\.company_id/],
  ["sale detail", "../src/routes/_authenticated/sales.$id.tsx", /queryKey: \["sale", tenantId, userId, membership\?\.company_id/],
  ["sales list", "../src/routes/_authenticated/sales.index.tsx", /queryKey: \["sales", tenantId, userId, membership\?\.company_id/],
  ["suppliers", "../src/routes/_authenticated/suppliers.tsx", /queryKey: \["suppliers", tenantId, userId, membership\?\.company_id/],
];

test("tenant/company/branch scoped pages partition cached operational data", () => {
  for (const [name, path, pattern] of cases) {
    assert.match(read(path), pattern, name + " query cache must include user, company, and branch scope");
  }
});

test("scope-aware query keys keep their mutation invalidation prefixes", () => {
  const pos = read("../src/routes/_authenticated/pos.tsx");
  const sale = read("../src/routes/_authenticated/sales.$id.tsx");
  assert.match(pos, /invalidateQueries\(\{ queryKey: \["pos-restaurant-tables", tenantId\] \}\)/);
  assert.match(pos, /invalidateQueries\(\{ queryKey: \["pos-inventory", tenantId\] \}\)/);
  assert.match(sale, /invalidateQueries\(\{ queryKey: \["sale", tenantId\] \}\)/);
});
