import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const payroll = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");

test("payroll generation reads company scope as well as branch scope", () => {
  assert.match(payroll, /select\("branch_id, company_id, role"\)/);
  assert.match(payroll, /membership\.company_id === requestedBranch\.company_id/);
  assert.match(payroll, /membership\.company_id === requestedBranch\.company_id/);
});

test("company-scoped users cannot request an unbranched tenant-wide payroll run", () => {
  assert.match(payroll, /if \(!data\.branch_id\)[\s\S]*if \(!isTenantOwner\)/);
  assert.match(payroll, /تشغيل الرواتب دون تحديد فرع متاح لمالك المؤسسة فقط/);
});

test("branch payroll runs verify the branch belongs to the tenant and is active", () => {
  assert.match(payroll, /\.eq\("tenant_id", data\.tenant_id\)[\s\S]*\.maybeSingle\(\)/);
  assert.match(payroll, /requestedBranch\.is_active !== true/);
  assert.match(payroll, /hasBranchMembership/);
  assert.match(payroll, /hasCompanyMembership/);
});
