import test from "node:test";
import assert from "node:assert/strict";
import { classifyDatabaseProbe, safeAuditError, summarizeAudit, auditHistoryKey } from "../src/lib/system-audit.mjs";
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
