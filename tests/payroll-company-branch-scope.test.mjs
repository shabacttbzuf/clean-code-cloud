import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const payroll = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");

test("payroll generation reads company scope as well as branch scope", () => {
  assert.match(payroll, /select\("branch_id, company_id, role"\)/);
  assert.match(payroll, /membership\.company_id === requestedBranch\.company_id/);
  assert.match(payroll, /hasBranchMembership/);
  assert.match(payroll, /hasCompanyMembership/);
});

test("company-wide payroll is limited to the actor's matching profile and membership company", () => {
  assert.match(payroll, /\.from\("profiles"\)[\s\S]*\.select\("company_id"\)/);
  assert.match(payroll, /actorProfile\?\.company_id === membership\.company_id/);
  assert.match(payroll, /hasCompanyWideMembership/);
  assert.match(payroll, /لا يمكن تشغيل رواتب دون فرع خارج نطاق الشركة المصرح بها/);
});

test("branch payroll runs verify the branch belongs to the tenant and is active", () => {
  assert.match(payroll, /\.eq\("tenant_id", data\.tenant_id\)[\s\S]*\.maybeSingle\(\)/);
  assert.match(payroll, /requestedBranch\.is_active !== true/);
});
