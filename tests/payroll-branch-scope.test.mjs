import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const payrollPage = readFileSync(
  new URL("../src/routes/_authenticated/hr.payroll.tsx", import.meta.url),
  "utf8",
);

test("payroll generation uses the active authorized branch scope", () => {
  assert.match(payrollPage, /activeBranchId, activeCompanyId/);
  assert.match(payrollPage, /branch_id:\s*activeBranchId/);
  assert.match(payrollPage, /ضمن نطاق الفرع المحدد/);
});

test("payroll query caches are isolated by user, tenant, company, and branch", () => {
  for (const key of ["payroll-runs", "payroll-items", "employees-min"]) {
    const queryKey = new RegExp(
      String.raw`queryKey:\s*\[\"${key}\",\s*userId,\s*tenantId,\s*activeCompanyId,\s*activeBranchId`,
    );
    assert.match(payrollPage, queryKey, `${key} cache must include the full authorization scope`);
  }
});
