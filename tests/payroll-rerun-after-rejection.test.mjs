import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const source = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");
const rerunMigration = readFileSync(new URL("../supabase/migrations/20261201020000_allow_payroll_rerun_after_rejection.sql", import.meta.url), "utf8");
const atomicMigration = readFileSync(new URL("../supabase/migrations/20261201030000_atomic_payroll_company_scoped_generation.sql", import.meta.url), "utf8");

test("rejected payroll runs remain auditable but do not block a corrected atomic rerun", () => {
  assert.match(rerunMigration, /WHERE branch_id IS NULL AND status <> 'rejected'/);
  assert.match(atomicMigration, /pr\.status <> 'rejected'/);
  assert.match(atomicMigration, /status <> 'rejected'/);
  assert.match(source, /create_payroll_run_atomic/);
});
