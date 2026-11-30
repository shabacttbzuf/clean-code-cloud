import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const payrollPage = readFileSync(
  new URL("../src/routes/_authenticated/hr.payroll.tsx", import.meta.url),
  "utf8",
);
const payrollFunctions = readFileSync(
  new URL("../src/lib/hr.functions.ts", import.meta.url),
  "utf8",
);

test("payroll generation uses the active authorized branch scope", () => {
  assert.match(payrollPage, /activeCompanyId, activeBranchId/);
  assert.match(payrollPage, /branch_id:\s*activeBranchId/);
  assert.match(payrollPage, /ضمن نطاق الفرع المحدد/);
});

test("server enforces company-wide and exact branch payroll membership", () => {
  assert.match(payrollFunctions, /\.from\("user_roles"\)[\s\S]*?\.select\("branch_id, company_id, role"\)/);
  assert.match(payrollFunctions, /supabase\.rpc\("is_super_owner"/);
  assert.match(payrollFunctions, /membership\.branch_id === data\.branch_id/);
  assert.match(payrollFunctions, /membership\.company_id === requestedBranch\.company_id/);
  assert.match(payrollFunctions, /hasBranchMembership/);
  assert.match(payrollFunctions, /hasCompanyMembership/);
  assert.match(payrollFunctions, /hasCompanyWideMembership/);
  assert.match(payrollFunctions, /requestedBranch\.is_active !== true/);
});

test("payroll query caches are isolated by user, tenant, company, and branch", () => {
  for (const key of ["payroll-runs", "payroll-items", "employees-min"]) {
    assert.ok(
      payrollPage.includes(`queryKey: ["${key}", userId, tenantId, activeCompanyId, activeBranchId`),
      `${key} cache must include the full authorization scope`,
    );
  }
});

test("payroll mutations invalidate every scoped payroll-run cache", () => {
  assert.match(payrollPage, /invalidateQueries\(\{ queryKey: \["payroll-runs"\] \}\)/);
});
