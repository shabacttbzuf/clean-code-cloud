import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { formatDate } from "../src/lib/format.ts";

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

const auth = read("src/routes/auth.tsx");
const onboarding = read("src/routes/onboarding.tsx");
const reports = read("src/routes/_authenticated/reports.tsx");
const expenses = read("src/routes/_authenticated/expenses.tsx");
const departments = read("src/routes/_authenticated/departments.tsx");
const enterprise = read("src/lib/enterprise.functions.ts");
const roles = read("src/routes/_authenticated/roles.tsx");
const activeTenant = read("src/hooks/use-active-tenant.ts");
const jobTitles = read("src/routes/_authenticated/job-titles.tsx");
const companies = read("src/routes/_authenticated/companies.tsx");
const companyDetails = read("src/routes/_authenticated/companies.$companyId.tsx");
const routeTree = read("src/routeTree.gen.ts");
const profile = read("src/routes/_authenticated/profile.tsx");
const topbar = read("src/routes/_authenticated/route.tsx");
const tables = read("src/routes/_authenticated/tables.tsx");
const categories = read("src/routes/_authenticated/categories.tsx");
const dashboard = read("src/routes/_authenticated/dashboard.tsx");
const branchMigration = read("supabase/migrations/20261201070000_allow_tenant_owner_branch_creation.sql");
const serverSupabaseClient = read("src/integrations/supabase/client.server.ts");
const browserSupabaseClient = read("src/integrations/supabase/client.ts");
const posAccess = read("src/lib/pos-access.functions.ts");
const pos = read("src/routes/_authenticated/pos.tsx");

test("date-only values retain their calendar day in a timezone west of UTC", () => {
  const previousTimezone = process.env.TZ;
  try {
    process.env.TZ = "America/Los_Angeles";
    const expected = new Date(2026, 10, 30).toLocaleDateString("ar-EG", { dateStyle: "medium" });
    assert.equal(formatDate("2026-11-30"), expected);
  } finally {
    if (previousTimezone === undefined) delete process.env.TZ;
    else process.env.TZ = previousTimezone;
  }
});

test("signup confirmation redirects to the current app origin, not localhost", () => {
  assert.ok(auth.includes('emailRedirectTo: `${window.location.origin}/dashboard`'));
  assert.doesNotMatch(auth, /http:\/\/localhost:3000/);
});

test("onboarding refreshes the new tenant membership before dashboard navigation", () => {
  assert.match(onboarding, /localStorage\.setItem\("ras-active-tenant", createdTenantId\)/);
  assert.match(onboarding, /invalidateQueries\(\{ queryKey: \["memberships", userId\] \}\)/);
});

test("report date controls remain available when a report request fails", () => {
  const errorStart = reports.indexOf("if (report.isError)");
  const errorEnd = reports.indexOf("if (report.isLoading || !data)", errorStart);
  const errorBlock = reports.slice(errorStart, errorEnd);
  assert.ok(errorStart >= 0 && errorEnd > errorStart);
  assert.match(errorBlock, /Input type="date" value=\{from\}/);
  assert.match(errorBlock, /Input type="date" value=\{to\}/);
  assert.match(errorBlock, /report\.refetch\(\)/);
});

test("all-branch report queries retain authorized general expenses with a null branch", () => {
  assert.ok((reports.match(/branch_id\.is\.null,branch_id\.in\./g) ?? []).length >= 2);
});

test("empty CSV exports give the user explicit feedback", () => {
  assert.match(reports, /rows\.length === 0[\s\S]*?toast\.info\("لا توجد بيانات لتصديرها/);
  assert.match(reports, /if \(!csv\)[\s\S]*?toast\.error\("تعذر إنشاء ملف CSV/);
});

test("department creation defaults to an authorized company or branch and validates scope", () => {
  assert.match(departments, /membership\?\.company_id \?\? assignedBranch\?\.company_id \?\? companiesQ\.data\?\.\[0\]\?\.id/);
  assert.match(departments, /اختر الشركة أو الفرع قبل حفظ القسم/);
  assert.match(enterprise, /if \(!data\.branch_id && !data\.company_id\)/);
});

test("branch creation permits tenant owners while keeping company managers scoped", () => {
  assert.match(branchMigration, /private\.is_tenant_owner_user\(v_uid, new\.tenant_id\)/);
  assert.match(branchMigration, /ur\.company_id = new\.company_id and ur\.role in \('owner','manager'\)/);
  assert.match(branchMigration, /Branch company must belong to the same tenant/);
});

test("job-title permission and save requests have bounded server-side execution", () => {
  assert.match(enterprise, /has_permission[\s\S]*?abortSignal\(AbortSignal\.timeout\(10_000\)\)/);
  assert.match(enterprise, /job_titles[\s\S]*?abortSignal\(AbortSignal\.timeout\(15_000\)\)/);
  assert.match(jobTitles, /جارٍ الإضافة/);
  assert.match(jobTitles, /انتهت مهلة الحفظ/);
});

test("role access and role-data failures have visible retry paths", () => {
  assert.match(activeTenant, /AUTH_QUERY_TIMEOUT_MS = 15_000/);
  assert.match(activeTenant, /retryAccess:/);
  assert.match(roles, /permissionsError \|\| membershipError \|\| tenantError/);
  assert.match(roles, /retryAccess\(\)/);
  assert.match(roles, /customRolesQ\.isError/);
  assert.match(roles, /permsQ\.isError \|\| rolePermsQ\.isError/);
});

test("company detail route is registered and list actions open the selected company", () => {
  assert.match(routeTree, /companies\.\$companyId/);
  assert.match(companyDetails, /createFileRoute\("\/_authenticated\/companies\/\$companyId"\)/);
  assert.match(companies, /<a href=\{`\/companies\/\$\{encodeURIComponent\(c\.id\)\}`\}/);
  assert.match(companies, /عرض التفاصيل<\/a>/);
});

test("POS credential status uses server-only credentials and accepts the modern Supabase secret key variable", () => {
  assert.match(posAccess, /client\.server/);
  assert.match(serverSupabaseClient, /SUPABASE_SERVICE_ROLE_KEY \|\| process\.env\.SUPABASE_SECRET_KEY/);
  assert.match(serverSupabaseClient, /SUPABASE_URL \|\| process\.env\.VITE_SUPABASE_URL/);
  assert.doesNotMatch(browserSupabaseClient, /SUPABASE_SECRET_KEY|SUPABASE_SERVICE_ROLE_KEY/);
});

test("profile saves refresh the header's independent profile query", () => {
  assert.match(profile, /invalidateQueries\(\{ queryKey: \["topbar-profile-name", user\?\.id\] \}\)/);
  assert.match(topbar, /queryKey: \["topbar-profile-name", user\?\.id\]/);
});

test("global header search supports Arabic and English inventory aliases", () => {
  assert.match(topbar, /"\/inventory": \["المخزون", "inventory", "رصيد المخزون"/);
  assert.match(topbar, /globalSearchAliases\[item\.url\]/);
});

test("table refresh cannot issue an unscoped query without a selected branch", () => {
  assert.match(tables, /اختر الفرع أولاً لعرض الطاولات أو تحديث قائمتها/);
  assert.match(tables, /disabled=\{!branchId \|\| tables\.isFetching\}/);
  assert.match(tables, /if \(branchId\) void tables\.refetch\(\)/);
});

test("category edit dialog remounts with the selected category's values", () => {
  assert.match(categories, /CategoryDialog key=\{editing\?\.id \?\? "new"\}/);
});

test("cancelled role creation clears the form before the next open", () => {
  assert.match(roles, /setOpen\(false\);\s*setEditingRole\(null\);\s*setForm\(\{ name: "", description: "", copy_from_builtin: "", copy_from_custom: "" \}\);\s*\}\}>إلغاء/);
});

test("dashboard welcome content reserves mobile space for the background control", () => {
  assert.match(dashboard, /pt-16 sm:min-h-\[220px\] sm:px-10 sm:py-7/);
});


test("enterprise company, department, job-title and employment-type mutations are tenant-scoped", () => {
  for (const table of ["companies", "departments", "job_titles", "employment_types"]) {
    const sectionStart = enterprise.indexOf(`from("${table}")`);
    assert.ok(sectionStart >= 0, `missing ${table} operations`);
    const section = enterprise.slice(sectionStart, sectionStart + 1800);
    assert.match(section, /\\.eq\\("tenant_id", data\\.tenant_id\\)/, `expected ${table} mutations to scope by tenant_id`);
  }
});

test("initial super-owner UUID allowlist is not embedded in the browser route", () => {
  const bootstrapRoute = read("src/routes/bootstrap-owner.tsx");
  assert.doesNotMatch(bootstrapRoute, /INITIAL_OWNER_ID|bc6e84c8-9f68-473e-b51f-6fef900b779d/);
  assert.match(bootstrapRoute, /bootstrap-first-super-owner/);
});


test("cash session preview reconciles customer collections, supplier payments and payroll with server formula", () => {
  const cashSessions = read("src/routes/_authenticated/cash-sessions.tsx");
  assert.match(cashSessions, /from\("customer_payments" as any\)/);
  assert.match(cashSessions, /from\("supplier_payments"\)/);
  assert.match(cashSessions, /from\("payroll_runs"\)/);
  assert.match(cashSessions, /salesCash - cashRefunds - supplierCash \+ customerCash - payrollCash/);
});

test("POS does not label an offline drafts-only workspace as an open shift", () => {
  assert.match(pos, /وضع المسودات دون وردية — البيع متوقف/);
  assert.match(pos, /openSession\.data \?/);
});
