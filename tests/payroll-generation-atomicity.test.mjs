import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const source = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");
const databaseTypes = readFileSync(new URL("../src/integrations/supabase/types.ts", import.meta.url), "utf8");
const migration = readFileSync(
  new URL("../supabase/migrations/20261201030000_atomic_payroll_generation.sql", import.meta.url),
  "utf8",
);
const handler = source.split("export const runMonthlyPayroll =")[1]?.split("export const approvePayroll =")[0] ?? "";

test("monthly payroll generation delegates all writes to one authenticated database transaction", () => {
  assert.match(handler, /supabase\.rpc\("run_monthly_payroll"/);
  assert.match(handler, /_tenant_id: data\.tenant_id/);
  assert.match(handler, /_branch_id: data\.branch_id \?\? null/);
  assert.match(handler, /_month: data\.month/);
  assert.match(handler, /_year: data\.year/);
  assert.doesNotMatch(handler, /supabaseAdmin|\.from\("payroll_runs"\)\.insert|\.from\("payroll_items"\)\.insert/);
  assert.ok(databaseTypes.includes("run_monthly_payroll: {"));
});

test("database payroll generation enforces actor permission and exact company/branch scope", () => {
  assert.match(migration, /private\.has_permission\(v_actor_id, _tenant_id, 'payroll\.run'\)/);
  assert.match(migration, /ur\.branch_id = _branch_id/);
  assert.match(migration, /ur\.company_id = v_actor_company_id/);
  assert.match(migration, /private\.can_access_creator_company\(_tenant_id, e\.created_by\)/);
});

test("payroll generation is serialized, overlap-safe, and claims bonus/deduction rows once", () => {
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /v_existing_created_by IS DISTINCT FROM v_actor_id/);
  assert.match(migration, /v_employee_count = 0/);
  assert.match(migration, /v_existing_run_gross IS DISTINCT FROM v_existing_items_gross/);
  assert.match(migration, /v_existing_run_net IS DISTINCT FROM v_existing_items_net/);
  assert.match(migration, /audited correction is required/);
  assert.match(migration, /FOR UPDATE OF e/);
  assert.match(migration, /FOR UPDATE OF b/);
  assert.match(migration, /FOR UPDATE OF d/);
  assert.match(migration, /payroll_item_id IS NULL/);
  assert.match(migration, /pr\.status <> 'rejected'/);
});

test("payroll run, items, totals, and bonus/deduction links are written inside one function", () => {
  assert.match(migration, /INSERT INTO public\.payroll_runs/);
  assert.match(migration, /INSERT INTO public\.payroll_items/);
  assert.match(migration, /UPDATE public\.bonuses/);
  assert.match(migration, /UPDATE public\.deductions/);
  assert.match(migration, /UPDATE public\.payroll_runs/);
  assert.match(migration, /RETURN jsonb_build_object/);
});
