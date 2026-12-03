import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const healthPage = readFileSync(new URL("../src/routes/_authenticated/health.tsx", import.meta.url), "utf8");
const sidebar = readFileSync(new URL("../src/components/app-sidebar.tsx", import.meta.url), "utf8");
const launcher = readFileSync(new URL("../src/components/app-launcher.tsx", import.meta.url), "utf8");

test("System Health Center route exists and includes core checks", () => {
  assert.match(healthPage, /createFileRoute\("\/_authenticated\/health"\)/);
  assert.match(healthPage, /auth_session/);
  assert.match(healthPage, /auth_user_match/);
  assert.match(healthPage, /perm_super_owner/);
  assert.match(healthPage, /perm_tenant_scope/);
  assert.match(healthPage, /db_profiles/);
  assert.match(healthPage, /supabase_rest/);
  assert.match(healthPage, /ci_github_actions/);
  assert.match(healthPage, /conn_internet/);
  assert.match(healthPage, /conn_service_worker/);
});

test("System Health Center is accessible from sidebar and app launcher", () => {
  assert.match(sidebar, /url: "\/health"/);
  assert.match(sidebar, /صحة النظام والتدقيق/);
  assert.match(launcher, /"\/health"/);
  assert.match(launcher, /فحص صحة النظام ومكوناته والتدقيق الشامل/);
});

test("System Health Center enforces permissions and handles cancellation safely", () => {
  assert.match(healthPage, /canView/);
  assert.match(healthPage, /isSuperOwner/);
  assert.match(healthPage, /cancelRef/);
  assert.match(healthPage, /stopTests/);
  assert.match(healthPage, /exportJsonReport/);
  assert.match(healthPage, /printReport/);
});

test("System Health Center does not overstate runtime security probes", () => {
  assert.match(healthPage, /لا يستطيع إثبات أن RLS مفعّل/);
  assert.match(healthPage, /لا يفحص ملفات JavaScript المبنية/);
  assert.match(healthPage, /تعذر حفظ سجل التدقيق/);
  assert.match(healthPage, /historyQuery\.isError/);
  assert.match(healthPage, /if \(error\) throw error/);
  assert.match(healthPage, /auditSaved/);
});
