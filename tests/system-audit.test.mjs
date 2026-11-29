import test from "node:test";
import assert from "node:assert/strict";
import { classifyDatabaseProbe, safeAuditError, summarizeAudit, auditHistoryKey, calculateAuditProgress } from "../src/lib/system-audit.mjs";
test("database probes distinguish access denial, missing schema and success", () => {
  assert.equal(classifyDatabaseProbe(null), "passed");
  assert.equal(classifyDatabaseProbe({ code: "42501" }), "warning");
  assert.equal(classifyDatabaseProbe({ code: "PGRST205" }), "failed");
  assert.equal(classifyDatabaseProbe({ code: "08006" }), "warning");
});
test("diagnostic errors redact URLs and bearer/JWT values", () => {
  const result = safeAuditError({ code: "401", message: "https://internal.example Bearer abc.def.ghi eyJabc.def.ghi" });
  assert.equal(result.code, "401");
  assert.doesNotMatch(result.message, /internal\.example|abc\.def|eyJabc/);
});
test("score excludes skipped checks", () => {
  const summary = summarizeAudit([{ state: "passed" }, { state: "warning" }, { state: "not_run" }]);
  assert.equal(summary.score, 50);
  assert.equal(summary.overall, "partial");
  assert.equal(summary.notRun, 1);
  assert.equal(summarizeAudit([]).overall, "unknown");
});
test("history key is versioned", () => assert.match(auditHistoryKey(), /system-audit-history-v1/));

test("system audit page is protected by audit.view and registered in both navigation surfaces", async () => {
  const { readFileSync } = await import("node:fs");
  const route = readFileSync(new URL("../src/routes/_authenticated/system-audit.tsx", import.meta.url), "utf8");
  const guard = readFileSync(new URL("../src/routes/_authenticated/route.tsx", import.meta.url), "utf8");
  const sidebar = readFileSync(new URL("../src/components/app-sidebar.tsx", import.meta.url), "utf8");
  const launcher = readFileSync(new URL("../src/components/app-launcher.tsx", import.meta.url), "utf8");
  const tree = readFileSync(new URL("../src/routeTree.gen.ts", import.meta.url), "utf8");
  assert.match(route, /createFileRoute\("\/_authenticated\/system-audit"\)/);
  assert.match(guard, /prefix: "\/system-audit", permission: "audit.view"/);
  assert.match(sidebar, /url: "\/system-audit".*permission: "audit.view"/);
  assert.match(launcher, /url: "\/system-audit".*permission: "audit.view"/);
  assert.match(tree, /AuthenticatedSystemAuditRouteImport/);
  assert.match(tree, /'\/_authenticated\/system-audit'/);
});

test("GitHub Actions results are never reported green while running or failed", async () => {
  const { classifyWorkflowRun, summarizeWorkflowJobs } = await import("../src/lib/system-audit.mjs");
  assert.equal(classifyWorkflowRun({ status: "completed", conclusion: "success" }), "passed");
  assert.equal(classifyWorkflowRun({ status: "in_progress", conclusion: null }), "warning");
  assert.equal(classifyWorkflowRun({ status: "completed", conclusion: "failure" }), "failed");
  assert.equal(classifyWorkflowRun(null), "warning");
  assert.deepEqual(summarizeWorkflowJobs([
    { status: "completed", conclusion: "success" },
    { status: "completed", conclusion: "failure" },
    { status: "in_progress", conclusion: null },
    { status: "completed", conclusion: "skipped" },
  ]), { total: 4, success: 1, failed: 1, running: 1, skipped: 1 });
});

test("progress excludes unsupported checks and counts cancelled checks as resolved, not passed", () => {
  const progress = calculateAuditProgress([
    { state: "passed" },
    { state: "warning" },
    { state: "pending" },
    { state: "not_run" },
    { state: "cancelled" },
  ]);
  assert.deepEqual(progress, { eligible: 4, resolved: 3, percent: 75 });
  assert.deepEqual(calculateAuditProgress([{ state: "not_run" }]), { eligible: 0, resolved: 0, percent: 0 });
});
