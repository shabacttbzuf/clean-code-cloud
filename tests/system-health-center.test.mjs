import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  buildHealthReportHtml,
  calculateProgressPercent,
  canAccessHistoryEntry,
  classifyCiWorkflowRun,
  classifyDatabaseError,
  compareHealthScans,
  mapGithubConclusionToHealthStatus,
  redactSensitiveText,
  runWithBoundedConcurrency,
  summarizeHealthTests,
} from "../src/lib/system-health.ts";

const healthPage = readFileSync(
  new URL("../src/routes/_authenticated/health.tsx", import.meta.url),
  "utf8",
);
const systemHealthSource = readFileSync(
  new URL("../src/lib/system-health.ts", import.meta.url),
  "utf8",
);
const healthFunctions = readFileSync(
  new URL("../src/lib/health.functions.ts", import.meta.url),
  "utf8",
);
const routeGuard = readFileSync(
  new URL("../src/routes/_authenticated/route.tsx", import.meta.url),
  "utf8",
);
const sidebar = readFileSync(new URL("../src/components/app-sidebar.tsx", import.meta.url), "utf8");
const launcher = readFileSync(
  new URL("../src/components/app-launcher.tsx", import.meta.url),
  "utf8",
);

function makeTest(overrides) {
  return {
    category: "auth",
    executionMode: "browser",
    name: overrides.id,
    description: overrides.id,
    status: "not_run",
    ...overrides,
  };
}

test("System Health Center route, route guard, sidebar, and app launcher integration", () => {
  assert.match(healthPage, /createFileRoute\("\/_authenticated\/health"\)/);
  assert.match(routeGuard, /\{ prefix: "\/health", permission: "audit\.view" \}/);
  assert.match(sidebar, /url: "\/health"/);
  assert.match(sidebar, /صحة النظام والتدقيق/);
  assert.match(launcher, /"\/health"/);
  assert.match(launcher, /url: "\/health"/);
  assert.match(launcher, /فحص صحة النظام ومكوناته والتدقيق الشامل/);
});

test("Health page includes required checks, server-only non-browser checks, and zero direct audit_logs browser inserts", () => {
  for (const id of [
    "auth_session",
    "auth_user_match",
    "auth_service_health",
    "auth_permissions",
    "perm_super_owner",
    "perm_tenant_scope",
    "perm_rls_enforcement",
    "db_profiles",
    "db_companies",
    "db_branches",
    "db_products",
    "db_sales",
    "db_notifications",
    "db_expenses",
    "db_cash_sessions",
    "db_payroll_runs",
    "supabase_rest",
    "supabase_service_key_guard",
    "ci_github_actions",
    "conn_internet",
    "conn_supabase_ping",
    "conn_service_worker",
    "conn_offline_first",
    "srv_pgtap_suite",
    "srv_playwright_e2e",
    "srv_bundle_secret_grep",
  ]) {
    assert.ok(healthPage.includes(id), `Missing check ${id} in health page`);
  }

  // Client must never write directly to audit_logs (revoked by migration) or spoof history in localStorage
  assert.doesNotMatch(healthPage, /from\("audit_logs"\)\.insert/);
  assert.doesNotMatch(healthPage, /localStorage\.setItem\([^)]*health[_-]?history/i);
  // Server functions enforce requireSupabaseAuth and never leak any key values
  assert.match(healthFunctions, /requireSupabaseAuth/);
  assert.match(healthFunctions, /assertHealthAuditAccess/);
  assert.match(healthPage, /AbortController/);
  assert.match(healthPage, /stopTests/);
});

test("Score calculation and progress percentage never count not_run or cancelled tests as passed", () => {
  const mixed = [
    makeTest({ id: "t1", status: "success" }),
    makeTest({ id: "t2", status: "warning" }),
    makeTest({ id: "t3", status: "not_run", executionMode: "browser" }),
    makeTest({ id: "t4", status: "not_run", executionMode: "server_or_cli" }),
  ];

  // 2 completed browser checks out of 3 runnable browser checks -> 67% progress
  assert.equal(calculateProgressPercent(mixed), 67);

  const summary = summarizeHealthTests(mixed);
  assert.equal(summary.successCount, 1);
  assert.equal(summary.warningCount, 1);
  assert.equal(summary.notRunCount, 2);
  // Score only divides over executed tests: (1 + 0.5) / 2 = 75%
  assert.equal(summary.scorePercent, 75);
  assert.equal(summary.overallStatus, "warning");

  // All browser tests passed, but server_or_cli tests are not_run -> NEVER report overall "success"
  const browserPassOnly = [
    makeTest({ id: "b1", status: "success" }),
    makeTest({ id: "s1", status: "not_run", executionMode: "server_or_cli" }),
  ];
  const browserOnlySummary = summarizeHealthTests(browserPassOnly);
  assert.equal(browserOnlySummary.overallStatus, "warning");
  assert.match(browserOnlySummary.overallLabel, /لم تُنفذ/);

  // Cancelled run reports cancelled overall, never success
  const cancelledSummary = summarizeHealthTests([
    makeTest({ id: "b1", status: "success" }),
    makeTest({ id: "b2", status: "cancelled" }),
  ]);
  assert.equal(cancelledSummary.overallStatus, "cancelled");
});

test("Database error classification distinguishes permission denied, missing resource, and connection failure", () => {
  const denied = classifyDatabaseError(
    { code: "42501", message: "permission denied for table payroll_runs" },
    "payroll_runs",
  );
  assert.equal(denied.probeStatus, "permission_denied");
  assert.equal(denied.testStatus, "warning");
  assert.equal(denied.label, "الوصول مرفوض بسبب الصلاحيات");

  const missing = classifyDatabaseError(
    { code: "42P01", message: "relation does not exist" },
    "unknown_tbl",
  );
  assert.equal(missing.probeStatus, "missing_resource");
  assert.equal(missing.testStatus, "failure");
  assert.equal(missing.label, "الجدول أو المورد غير موجود");

  const missingPostgrest = classifyDatabaseError(
    { code: "PGRST205", message: "Could not find the table" },
    "x",
  );
  assert.equal(missingPostgrest.probeStatus, "missing_resource");

  const networkErr = classifyDatabaseError(
    { message: "Failed to fetch: network timeout" },
    "sales",
  );
  assert.equal(networkErr.probeStatus, "connection_error");
  assert.equal(networkErr.testStatus, "failure");
  assert.equal(networkErr.label, "تعذر الاتصال");
});

test("CI classification maps run/job statuses accurately and never treats skipped jobs as success", () => {
  assert.equal(mapGithubConclusionToHealthStatus("completed", "skipped"), "warning");
  assert.equal(mapGithubConclusionToHealthStatus("completed", "failure"), "failure");
  assert.equal(mapGithubConclusionToHealthStatus("completed", "success"), "success");

  const classified = classifyCiWorkflowRun(
    {
      run_number: 42,
      head_sha: "abcdef1234567890",
      status: "completed",
      conclusion: "success",
    },
    [
      {
        id: 1,
        name: "verify",
        status: "completed",
        conclusion: "success",
        steps: [
          { name: "Typecheck", status: "completed", conclusion: "success" },
          { name: "Lint changed server modules", status: "completed", conclusion: "success" },
          { name: "Tests", status: "completed", conclusion: "success" },
          { name: "Production build", status: "completed", conclusion: "success" },
          {
            name: "Run PostgreSQL pgTAP acceptance checks",
            status: "completed",
            conclusion: "skipped",
          },
        ],
      },
    ],
  );

  assert.equal(classified.runNumber, 42);
  assert.equal(classified.commitSha, "abcdef1");
  assert.equal(classified.passedCount, 4);
  assert.equal(classified.failedCount, 0);
  assert.equal(classified.skippedCount, 1);
  // Even if run conclusion was success, a skipped pgTAP step makes overall CI status "warning"
  assert.equal(classified.testStatus, "warning");
  assert.match(classified.reason ?? "", /skipped/);

  const missingRun = classifyCiWorkflowRun(null, []);
  assert.equal(missingRun.testStatus, "not_run");
});

test("Token and secret redaction strips JWTs, Bearer tokens, Supabase keys, and URL credentials", () => {
  const raw =
    "Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjMifQ.sig_value apikey=sb_secret_12345 url=https://admin:topsecret@db.example.com";
  const clean = redactSensitiveText(raw);
  assert.doesNotMatch(clean, /eyJhbGciOi/);
  assert.doesNotMatch(clean, /sb_secret_12345/);
  assert.doesNotMatch(clean, /topsecret/);
  assert.match(clean, /\[REDACTED/);

  const html = buildHealthReportHtml({
    createdAt: "2026-12-03T12:00:00Z",
    systemVersion: "1.0.0",
    commitSha: "abc1234",
    summary: summarizeHealthTests([
      makeTest({
        id: "auth_session",
        status: "failure",
        reason: "Failed with Bearer eyJhbGciOiJIUzI1NiJ9.payload123.sig_value",
      }),
    ]),
    durationMs: 1200,
    tests: [
      makeTest({
        id: "auth_session",
        status: "failure",
        reason: "Failed with Bearer eyJhbGciOiJIUzI1NiJ9.payload123.sig_value",
      }),
    ],
  });
  assert.doesNotMatch(html, /payload123/);
  assert.match(html, /abc1234/);
});

test("Tenant, company, and branch isolation restricts scan history visibility properly", () => {
  const tenantA = "11111111-1111-1111-1111-111111111111";
  const tenantB = "22222222-2222-2222-2222-222222222222";
  const comp1 = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa";
  const comp2 = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb";
  const branch1 = "cccccccc-cccc-cccc-cccc-cccccccccccc";
  const branch2 = "dddddddd-dddd-dddd-dddd-dddddddddddd";

  const branchManagerScope = {
    isSuperOwner: false,
    isTenantWide: false,
    hasCompanyWideAdmin: false,
    allowedCompanyIds: [comp1],
    allowedBranchIds: [branch1],
  };

  // Same tenant + same branch -> allowed
  assert.equal(
    canAccessHistoryEntry(
      branchManagerScope,
      "user-1",
      {
        user_id: "other-user",
        tenant_id: tenantA,
        scope: { tenantId: tenantA, companyId: comp1, branchId: branch1 },
      },
      tenantA,
    ),
    true,
  );
  // Same tenant + DIFFERENT branch -> denied
  assert.equal(
    canAccessHistoryEntry(
      branchManagerScope,
      "user-1",
      {
        user_id: "user-1",
        tenant_id: tenantA,
        scope: { tenantId: tenantA, companyId: comp1, branchId: branch2 },
      },
      tenantA,
    ),
    false,
  );
  // DIFFERENT tenant -> denied
  assert.equal(
    canAccessHistoryEntry(
      branchManagerScope,
      "user-1",
      {
        user_id: "user-1",
        tenant_id: tenantB,
        scope: { tenantId: tenantB, companyId: comp1, branchId: branch1 },
      },
      tenantA,
    ),
    false,
  );

  // Company-wide admin sees branches in comp1, NOT comp2
  const companyAdminScope = {
    isSuperOwner: false,
    isTenantWide: false,
    hasCompanyWideAdmin: true,
    allowedCompanyIds: [comp1],
    allowedBranchIds: [],
  };
  assert.equal(
    canAccessHistoryEntry(
      companyAdminScope,
      "user-2",
      {
        user_id: "other",
        tenant_id: tenantA,
        scope: { tenantId: tenantA, companyId: comp1, branchId: branch2 },
      },
      tenantA,
    ),
    true,
  );
  assert.equal(
    canAccessHistoryEntry(
      companyAdminScope,
      "user-2",
      {
        user_id: "other",
        tenant_id: tenantA,
        scope: { tenantId: tenantA, companyId: comp2, branchId: branch1 },
      },
      tenantA,
    ),
    false,
  );

  // Super Owner can read across tenants
  assert.equal(
    canAccessHistoryEntry(
      {
        isSuperOwner: true,
        isTenantWide: true,
        hasCompanyWideAdmin: true,
        allowedCompanyIds: [],
        allowedBranchIds: [],
      },
      "so-1",
      {
        user_id: "other",
        tenant_id: tenantB,
        scope: { tenantId: tenantB, companyId: comp2, branchId: branch2 },
      },
      null,
    ),
    true,
  );
});

test("Bounded concurrency runner respects AbortSignal cancellation", async () => {
  const controller = new AbortController();
  let active = 0;
  let maxObserved = 0;
  let executedCount = 0;

  const tasks = Array.from({ length: 8 }, (_, idx) => async () => {
    active += 1;
    maxObserved = Math.max(maxObserved, active);
    await new Promise((resolve) => setTimeout(resolve, 15));
    executedCount += 1;
    active -= 1;
    if (idx === 1) {
      controller.abort();
    }
    return idx;
  });

  const results = await runWithBoundedConcurrency(tasks, 2, controller.signal);
  assert.ok(maxObserved <= 2, `Expected concurrency <= 2, got ${maxObserved}`);
  assert.ok(executedCount < 8, "AbortSignal should prevent remaining queued tasks from running");
  assert.ok(results.some((r) => r.status === "aborted"));
});

test("Scan comparison identifies regressions and improvements accurately", () => {
  const current = [
    makeTest({ id: "a", name: "Test A", status: "success" }),
    makeTest({ id: "b", name: "Test B", status: "failure" }),
  ];
  const previous = {
    id: "prev-1",
    created_at: "2026-12-01T10:00:00Z",
    user_id: "u1",
    tenant_id: "t1",
    action: "HEALTH_SCAN",
    changes: {
      total: 2,
      success: 1,
      warning: 1,
      failure: 0,
      duration: 500,
      tests: [
        { id: "a", name: "Test A", status: "warning" },
        { id: "b", name: "Test B", status: "success" },
      ],
    },
  };

  const diff = compareHealthScans(current, previous);
  assert.ok(diff);
  assert.equal(diff.improved.length, 1);
  assert.equal(diff.improved[0].id, "a");
  assert.equal(diff.regressed.length, 1);
  assert.equal(diff.regressed[0].id, "b");
  assert.equal(diff.deltas.failure, 1);
});

test("System Health Center does not overstate runtime security probes", () => {
  assert.match(healthPage, /لا يستطيع إثبات أن RLS مفعّل/);
  assert.match(healthPage, /لا يفحص ملفات JavaScript المبنية/);
  assert.match(healthPage, /تعذر حفظ سجل التدقيق/);
  assert.match(healthPage, /historyQuery\.isError/);
  assert.match(healthPage, /recordResultFn/);
  assert.match(healthPage, /auditSaved/);
});

test("System Health Center never reports cancelled or partial scans as successful", () => {
  assert.match(
    healthPage,
    /scanCancelled && summary\.cancelledCount > 0\s*\?\s*"أُلغي الفحص — النتائج غير مكتملة"/,
  );
  assert.match(healthPage, /setScanCancelled\(true\)/);
  assert.match(healthPage, /controller\.signal\.aborted/);
  assert.match(systemHealthSource, /notRunCount > 0/);
  assert.match(systemHealthSource, /completedCount === 0/);
  assert.match(systemHealthSource, /أُلغي الفحص قبل اكتماله|فحص غير مكتمل/);
  assert.match(healthPage, /جارٍ إيقاف الفحص بأمان بعد إنهاء الاختبار الجاري/);
});

test("System Health Center reports authentication lookup errors explicitly", () => {
  assert.match(healthPage, /data: userRes, error: userError/);
  assert.match(healthPage, /if \(userError \|\| !authId\)/);
  assert.match(healthPage, /userError\?\.message/);
});

test("System Health Center does not treat missing or pending CI runs as healthy", () => {
  assert.match(healthPage, /classifyCiWorkflowRun/);
  assert.match(systemHealthSource, /لم يتم العثور على تشغيلات سابقة لـ GitHub Actions/);
  assert.match(systemHealthSource, /runStatus !== "completed"/);
  assert.match(
    systemHealthSource,
    /runConclusion === "failure"|runConclusion === "cancelled"|runConclusion === "skipped"/,
  );
});

test("System Health Center descriptions match the actual scope of tenant, RLS, and local storage probes", () => {
  assert.match(healthPage, /لا يختبر منع الوصول بين المؤسسات/);
  assert.match(
    healthPage,
    /التحقق الفعلي من RLS والعزل يتم عبر كتالوج قاعدة البيانات واختبارات pgTAP/,
  );
  assert.match(healthPage, /التحقق من توفر LocalStorage للتخزين المحلي/);
  assert.doesNotMatch(healthPage, /التحقق من توفر LocalStorage وIndexedDB/);
});
