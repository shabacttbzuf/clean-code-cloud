import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

test("cash-session aggregate adds customer collections and subtracts supplier and payroll outflows", () => {
  const migration = read("supabase/migrations/20261202010000_correct_cash_session_expected_balance.sql");
  assert.match(migration, /\+ coalesce\(\(SELECT sum\(cp\.amount\)/);
  assert.match(migration, /- coalesce\(\(SELECT sum\(sp\.amount\)/);
  assert.match(migration, /sum\(pr\.total_net\)/);
  assert.match(migration, /private\.close_cash_session/);
  assert.match(migration, /SECURITY INVOKER/);
  assert.doesNotMatch(migration, /CREATE OR REPLACE FUNCTION public\.close_cash_session/);
});

test("cash-session UI uses the authorized server aggregate rather than reading payroll rows", () => {
  const page = read("src/routes/_authenticated/cash-sessions.tsx");
  assert.match(page, /rpc\("get_cash_session_expected_balance"/);
  assert.doesNotMatch(page, /from\("payroll_runs"\)/);
});

test("tenant owners can load their tenant-wide company and branch report filters", () => {
  const page = read("src/routes/_authenticated/reports.tsx");
  assert.match(page, /const isTenantOwner = membership\?\.role === "owner"/);
  assert.match(page, /!isSuperOwner && !isTenantOwner\) return \[\]/);
});

test("server auth middleware supports VITE Supabase environment fallbacks", () => {
  const middleware = read("src/integrations/supabase/auth-middleware.ts");
  assert.match(middleware, /process\.env\.SUPABASE_URL \|\| process\.env\.VITE_SUPABASE_URL/);
  assert.match(middleware, /process\.env\.SUPABASE_PUBLISHABLE_KEY \|\| process\.env\.VITE_SUPABASE_PUBLISHABLE_KEY/);
});

test("enterprise record mutations constrain record id and tenant id together", () => {
  const source = read("src/lib/enterprise.functions.ts");
  assert.ok((source.match(/\.eq\("id", data\.id\)\.eq\("tenant_id", data\.tenant_id\)/g) ?? []).length >= 8);
});


test("first-tenant onboarding creates a default company atomically", () => {
  const migration = read("supabase/migrations/20261202020000_create_default_company_during_onboarding.sql");
  assert.match(migration, /INSERT INTO public\.companies \(tenant_id, name, is_active\)/);
  assert.match(migration, /VALUES \(v_tenant\.id, v_name, true\)/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION private\.create_tenant_with_owner/);
});

test("payroll rejection revalidates actor permission and company/branch scope", () => {
  const migration = read("supabase/migrations/20261202030000_scope_payroll_rejection_to_actor.sql");
  assert.match(migration, /private\.has_permission\(_actor_id, _tenant_id, 'payroll\.approve'\)/);
  assert.match(migration, /private\.can_access_branch\(_actor_id, _tenant_id, locked_run\.branch_id\)/);
  assert.match(migration, /Company-wide payroll is outside the actor scope/);
});


test("branch and company detail navigation uses TanStack SPA links", () => {
  const branches = read("src/routes/_authenticated/branches.tsx");
  const companies = read("src/routes/_authenticated/companies.tsx");
  const branchDetails = read("src/routes/_authenticated/branches.$branchId.tsx");
  assert.match(branches, /<Link to="\/branches\/\$branchId"/);
  assert.match(companies, /<Link to="\/companies\/\$companyId"/);
  assert.match(branchDetails, /<Link to="\/companies\/\$companyId"/);
  assert.ok(!branches.includes('<a href='));
  assert.ok(!companies.includes('<a href='));
});
