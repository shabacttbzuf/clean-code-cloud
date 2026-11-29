export const AUDIT_STATES = Object.freeze(["pending", "running", "passed", "warning", "failed", "not_run", "cancelled"]);
export function classifyDatabaseProbe(error) {
  if (!error) return "passed";
  const code = String(error.code ?? "");
  if (["42501", "PGRST301", "PGRST302", "401", "403"].includes(code)) return "warning";
  if (["PGRST205", "42P01", "42703"].includes(code)) return "failed";
  return "warning";
}
export function safeAuditError(error) {
  const code = typeof error?.code === "string" ? error.code.slice(0, 32) : "UNKNOWN";
  const message = typeof error?.message === "string" ? error.message : "تعذر إكمال الفحص.";
  return { code, message: message.replace(/https?:\/\/\S+/gi, "[رابط محذوف]").replace(/Bearer\s+[A-Za-z0-9._-]+/gi, "Bearer [محذوف]").replace(/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/g, "[رمز محذوف]").slice(0, 220) };
}
export function summarizeAudit(results) {
  const summary = { total: results.length, passed: 0, warning: 0, failed: 0, notRun: 0, cancelled: 0 };
  for (const item of results) {
    if (item.state === "passed") summary.passed++;
    else if (item.state === "warning") summary.warning++;
    else if (item.state === "failed") summary.failed++;
    else if (item.state === "not_run" || item.state === "pending") summary.notRun++;
    else if (item.state === "cancelled") summary.cancelled++;
  }
  const executed = summary.passed + summary.warning + summary.failed;
  summary.score = executed ? Math.round(summary.passed / executed * 100) : 0;
  summary.overall = summary.failed ? "failed" : summary.warning || summary.notRun || summary.cancelled ? "partial" : executed ? "passed" : "unknown";
  return summary;
}
export function auditHistoryKey() { return "ras-system-audit-history-v1"; }

export function classifyWorkflowRun(run) {
  if (!run || typeof run !== "object") return "warning";
  if (run.status !== "completed") return "warning";
  if (run.conclusion === "success") return "passed";
  if (["failure", "timed_out", "action_required"].includes(run.conclusion)) return "failed";
  return "warning";
}
export function summarizeWorkflowJobs(jobs) {
  const list = Array.isArray(jobs) ? jobs : [];
  const counts = { total: list.length, success: 0, failed: 0, running: 0, skipped: 0 };
  for (const job of list) {
    if (job.conclusion === "success") counts.success++;
    else if (["failure", "timed_out", "cancelled"].includes(job.conclusion)) counts.failed++;
    else if (job.status === "in_progress" || job.status === "queued") counts.running++;
    else if (job.conclusion === "skipped") counts.skipped++;
  }
  return counts;
}

/**
 * Progress counts only executable checks. Unsupported checks (not_run) are
 * excluded from the denominator; cancelled checks are resolved but not passed.
 */
export function calculateAuditProgress(results) {
  const list = Array.isArray(results) ? results : [];
  const eligible = list.filter((item) => item.state !== "not_run");
  const resolved = eligible.filter((item) =>
    ["passed", "warning", "failed", "cancelled"].includes(item.state),
  ).length;
  return {
    eligible: eligible.length,
    resolved,
    percent: eligible.length ? Math.round((resolved / eligible.length) * 100) : 0,
  };
}
