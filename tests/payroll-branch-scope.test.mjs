import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const payrollPage = readFileSync(
  new URL("../src/routes/_authenticated/hr.payroll.tsx", import.meta.url),
  "utf8",
);
const payrollMigration = readFileSync(
  new URL("../supabase/migrations/20261201030000_atomic_payroll_generation.sql", import.meta.url),
  "utf8",
);

test("payroll generation uses the active authorized branch scope", () => {
  assert.match(payrollPage, /activeCompanyId, activeBranchId/);
  assert.match(payrollPage, /branch_id:\s*activeBranchId/);
  assert.match(payrollPage, /ضمن نطاق الفرع المحدد/);
});

test("database payroll generation enforces exact company and branch membership", () => {
  assert.match(payrollMigration, /private\.has_permission\(v_actor_id, _tenant_id, 'payroll\.run'\)/);
  assert.match(payrollMigration, /ur\.branch_id = _branch_id/);
  assert.match(payrollMigration, /ur\.company_id = v_actor_company_id/);
  assert.match(payrollMigration, /ur\.branch_id IS NULL/);
  assert.match(payrollMigration, /b\.tenant_id = _tenant_id[\s\S]*b\.is_active = true/);
  assert.match(payrollMigration, /v_is_super_owner/);
  assert.match(payrollMigration, /v_is_tenant_owner/);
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
