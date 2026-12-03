import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(
  new URL("../supabase/migrations/20261204030000_payroll_prorata_safe_net_and_approve_rpc.sql", import.meta.url),
  "utf8",
);
const hrFunctions = readFileSync(new URL("../src/lib/hr.functions.ts", import.meta.url), "utf8");
const usersFunctions = readFileSync(new URL("../src/lib/users.functions.ts", import.meta.url), "utf8");
const usersAdmin = readFileSync(new URL("../src/routes/_authenticated/users-admin.tsx", import.meta.url), "utf8");
const authRoute = readFileSync(new URL("../src/routes/auth.tsx", import.meta.url), "utf8");
const authLayout = readFileSync(new URL("../src/routes/_authenticated/route.tsx", import.meta.url), "utf8");
const payrollUi = readFileSync(new URL("../src/routes/_authenticated/hr.payroll.tsx", import.meta.url), "utf8");

test("payroll migration supports monthly hire-date pro-rata, safe non-negative net capping, and atomic approval RPC", () => {
  assert.match(migration, /e\.hire_date/);
  assert.match(migration, /v_active_days := GREATEST\(0, \(v_end_date - v_employee\.hire_date \+ 1\)\)::numeric/);
  assert.match(migration, /unapplied_excess_deduction/);
  assert.match(migration, /v_net := 0/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION private\.approve_payroll_run/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION public\.approve_payroll_run[\s\S]*SECURITY INVOKER/);
  assert.match(migration, /'expense_categories\.view'/);
  assert.match(hrFunctions, /rpc\("approve_payroll_run"/);
  assert.match(payrollUi, /unapplied_excess_deduction/);
});

test("RBAC, user admin, and auth recovery flows handle permissions, avatars, kitchen role, and password reset flags", () => {
  for (const hookFile of ["use-active-tenant.ts", "use-auth-session.ts", "use-tenant.ts"]) {
    const content = readFileSync(new URL(`../src/hooks/${hookFile}`, import.meta.url), "utf8");
    assert.match(content, /"kitchen"/);
  }
  assert.match(usersAdmin, /resolveAvatarUrl/);
  assert.match(usersAdmin, /disabled=\{!canChangeBranch\}/);
  assert.match(usersAdmin, /disabled=\{!canChangeRole\}/);
  assert.match(usersAdmin, /roles_list/);
  assert.match(usersFunctions, /must_change_password: false/);
  assert.match(usersFunctions, /currentProfile\?\.status === "password_expired"/);
  assert.match(authRoute, /resetPasswordForEmail/);
  assert.match(authRoute, /PASSWORD_RECOVERY/);
  assert.match(authLayout, /isSuperOwner[\s\S]*\/owner-center/);
  assert.match(authLayout, /must_change_password/);
});
