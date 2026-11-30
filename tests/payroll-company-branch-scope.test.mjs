import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const payroll = readFileSync(
  new URL("../supabase/migrations/20261201030000_atomic_payroll_generation.sql", import.meta.url),
  "utf8",
);

test("payroll generation reads company scope as well as branch scope", () => {
  assert.ok(payroll.includes("SELECT p.company_id") && payroll.includes("FROM public.profiles p"));
  assert.match(payroll, /ur\.branch_id = _branch_id/);
  assert.match(payroll, /ur\.company_id = v_actor_company_id/);
  assert.match(payroll, /employee_branch\.company_id = v_actor_company_id/);
});

test("company-wide payroll is limited to the actor's matching profile and membership company", () => {
  assert.match(payroll, /ur\.company_id = v_actor_company_id[\s\S]*ur\.branch_id IS NULL/);
  assert.match(payroll, /e\.branch_id IS NULL[\s\S]*private\.can_access_creator_company/);
  assert.match(payroll, /v_is_tenant_owner/);
  assert.match(payroll, /v_is_super_owner/);
});

test("branch payroll runs verify the branch belongs to the tenant and is active", () => {
  assert.match(payroll, /b\.id = _branch_id/);
  assert.match(payroll, /b\.tenant_id = _tenant_id/);
  assert.match(payroll, /b\.is_active = true/);
  assert.match(payroll, /v_branch_company_id/);
});
