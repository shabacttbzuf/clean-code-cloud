import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

test("cash-session SQL adds customer collections and subtracts supplier and payroll cash outflows", () => {
  const migration = read("supabase/migrations/20261202010000_correct_cash_session_expected_balance.sql");
  assert.match(migration, /\+ coalesce\(\(SELECT sum\(cp\.amount\)/);
  assert.match(migration, /- coalesce\(\(SELECT sum\(sp\.amount\)/);
  assert.match(migration, /sum\(pr\.total_net\)/);
});

test("cash-session preview mirrors all database cash movements", () => {
  const page = read("src/routes/_authenticated/cash-sessions.tsx");
  assert.match(page, /from\("customer_payments"\)/);
  assert.match(page, /from\("supplier_payments"\)/);
  assert.match(page, /from\("payroll_runs"\)/);
  assert.match(page, /opening_balance\) \+ salesCash \+ customerCash - cashRefunds - supplierCash - payrollCash/);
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
