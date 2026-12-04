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


test("System Health Center never reports cancelled or partial scans as successful", () => {
  assert.match(healthPage, /scanCancelled \|\| cancelledCount > 0 \? "أُلغي الفحص — النتائج غير مكتملة"/);
  assert.match(healthPage, /setScanCancelled\(true\)/);
  assert.match(healthPage, /cancelRef\.current \|\| updated\.some\(\(test\) => test\.status === "cancelled" \|\| test\.status === "not_run"\)/);
  assert.match(healthPage, /notRunCount > 0 \? \(completedCount === 0 \? "لم يبدأ الفحص بعد" : "فحص غير مكتمل"\)/);
  assert.match(healthPage, /cancelled: updated\.filter\(\(test\) => test\.status === "cancelled"\)\.length/);
  assert.match(healthPage, /incomplete: cancelRef\.current \|\| updated\.some\(\(test\) => test\.status === "cancelled" \|\| test\.status === "not_run"\)/);
  assert.match(healthPage, /جارٍ إيقاف الفحص بأمان بعد إنهاء الاختبار الجاري/);
});

test("System Health Center reports authentication lookup errors explicitly", () => {
  assert.match(healthPage, /data: userRes, error: userError/);
  assert.match(healthPage, /if \(userError \|\| !authId\)/);
  assert.match(healthPage, /userError\?\.message/);
});


test("System Health Center does not treat missing or pending CI runs as healthy", () => {
  assert.match(healthPage, /لم يتم العثور على تشغيلات سابقة لـ GitHub Actions/);
  assert.match(healthPage, /latest\.status !== "completed"/);
  assert.match(healthPage, /latest\.conclusion !== "success"/);
  assert.match(healthPage, /لا يمكن اعتباره ناجحاً/);
});


test("System Health Center descriptions match the actual scope of tenant, RLS, and local storage probes", () => {
  assert.match(healthPage, /لا يختبر منع الوصول بين المؤسسات/);
  assert.match(healthPage, /التحقق الفعلي من RLS والعزل يتم عبر كتالوج قاعدة البيانات واختبارات pgTAP/);
  assert.match(healthPage, /التحقق من توفر LocalStorage للتخزين المحلي/);
  assert.doesNotMatch(healthPage, /التحقق من توفر LocalStorage وIndexedDB/);
});
