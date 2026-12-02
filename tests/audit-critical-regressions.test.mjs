import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

test("cash-session aggregate adds customer collections and subtracts supplier and payroll outflows", () => {
  const migration = read("supabase/migrations/20261202010000_correct_cash_session_expected_balance.sql");
  assert.match(migration, /\+ coalesce\(\(SELECT sum\(cp\.amount\)/);
  assert.match(migration, /- coalesce\(\(SELECT sum\(sp\.amount\)/);
  assert.match(migration, /sum\(pr\.total_net\)/);
  assert.match(migration, /get_cash_session_expected_balance/);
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

test("bootstrap owner UI does not embed an initial owner's UUID", () => {
  const page = read("src/routes/bootstrap-owner.tsx");
  assert.doesNotMatch(page, /INITIAL_OWNER_ID|bc6e84c8-9f68-473e-b51f-6fef900b779d/);
  assert.match(page, /INITIAL_SUPER_OWNER_USER_ID/);
});

test("POS never bypasses the open-session gate while offline after PIN unlock", () => {
  const page = read("src/routes/_authenticated/pos.tsx");
  assert.match(page, /if \(!openSession\.data\) \{/);
  assert.doesNotMatch(page, /!openSession\.data && \(isOnline \|\| !unlocked\)/);
});

test("kitchen realtime subscriptions use unique channel names per effect instance", () => {
  const page = read("src/routes/_authenticated/kitchen.tsx");
  assert.match(page, /kitchen-orders-\$\{tenantId\}-\$\{userId\}-\$\{crypto\.randomUUID\(\)\}/);
  assert.match(page, /\}, \[tenantId, userId, qc\]\)/);
});
