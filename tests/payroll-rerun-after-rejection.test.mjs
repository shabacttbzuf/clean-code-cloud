import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const rerunMigration = readFileSync(
  new URL("../supabase/migrations/20261201020000_allow_payroll_rerun_after_rejection.sql", import.meta.url),
  "utf8",
);
const atomicMigration = readFileSync(
  new URL("../supabase/migrations/20261201030000_atomic_payroll_generation.sql", import.meta.url),
  "utf8",
);
const source = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");

test("rejected payroll runs remain auditable and do not block corrected runs", () => {
  assert.match(rerunMigration, /WHERE branch_id IS NOT NULL AND status <> 'rejected'/);
  assert.match(rerunMigration, /WHERE branch_id IS NULL AND status <> 'rejected'/);
  assert.match(atomicMigration, /pr\.status <> 'rejected'/);
  assert.match(atomicMigration, /v_existing_created_by IS DISTINCT FROM v_actor_id/);
  assert.match(source, /rpc\("run_monthly_payroll"/);
});
