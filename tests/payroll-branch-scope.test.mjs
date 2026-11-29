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

test("server rejects tenant-wide or foreign-branch payroll requests from branch-bound users", () => {
  assert.match(payrollFunctions, /\.from\("user_roles"\)[\s\S]*?\.eq\("user_id", context\.userId\)[\s\S]*?\.eq\("tenant_id", data\.tenant_id\)/);
  assert.match(payrollFunctions, /const isBranchBound =/);
  assert.match(payrollFunctions, /supabase\.rpc\("is_super_owner"/);
  assert.match(payrollFunctions, /isSuperOwner !== true && isBranchBound/);
  assert.match(payrollFunctions, /isBranchBound && \(!data\.branch_id \|\| !actorBranchIds\.includes\(data\.branch_id\)\)/);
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
