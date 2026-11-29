export type AuditState = "pending" | "running" | "passed" | "warning" | "failed" | "not_run" | "cancelled";
export function classifyDatabaseProbe(error: unknown): AuditState;
export function safeAuditError(error: unknown): { code: string; message: string };
export function summarizeAudit(results: Array<{ state: AuditState }>): { total: number; passed: number; warning: number; failed: number; notRun: number; cancelled: number; score: number; overall: "failed" | "partial" | "passed" | "unknown" };
export function auditHistoryKey(): string;

export function classifyWorkflowRun(run: { status?: string; conclusion?: string | null } | null | undefined): AuditState;
export function summarizeWorkflowJobs(jobs: Array<{ status?: string; conclusion?: string | null }> | null | undefined): { total: number; success: number; failed: number; running: number; skipped: number };
export function calculateAuditProgress(results: Array<{ state: AuditState }>): { eligible: number; resolved: number; percent: number };
