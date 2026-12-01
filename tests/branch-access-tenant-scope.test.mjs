import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261201120000_harden_branch_access_tenant_scope.sql", import.meta.url),
  "utf8",
);
const pgTap = readFileSync(
  new URL("../supabase/tests/branch_access_tenant_scope.test.sql", import.meta.url),
  "utf8",
);

test("branch authorization validates tenant ownership before Super Owner and tenant-owner bypasses", () => {
  assert.match(migration, /b\.id = _branch_id[\s\S]*b\.tenant_id = _tenant_id/);
  assert.match(migration, /_branch_id IS NULL[\s\S]*role = 'owner'/);
  assert.match(migration, /public\.super_owners/);
});

test("branch scope regression tests cover tenant owners and Super Owners across tenant boundaries", () => {
  assert.match(pgTap, /tenant owner cannot use a branch id from another tenant/);
  assert.match(pgTap, /Super Owner cannot pair a branch id with the wrong tenant id/);
  assert.match(pgTap, /nonexistent branch fails closed/);
});
