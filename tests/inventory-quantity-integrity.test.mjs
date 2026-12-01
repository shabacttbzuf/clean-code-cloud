import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261201140000_validate_inventory_quantity_nonnegative.sql", import.meta.url),
  "utf8",
);
const pgTap = readFileSync(
  new URL("../supabase/tests/inventory_quantity_integrity.test.sql", import.meta.url),
  "utf8",
);

test("inventory non-negative balance invariant is validated without rewriting stock data", () => {
  assert.match(migration, /VALIDATE CONSTRAINT inventory_quantity_nonnegative/);
  assert.doesNotMatch(migration, /UPDATE\s+public\.inventory|DELETE\s+FROM\s+public\.inventory/i);
  assert.match(pgTap, /convalidated/);
  assert.match(pgTap, /tenant immutability and branch tenant guards remain installed/);
});
