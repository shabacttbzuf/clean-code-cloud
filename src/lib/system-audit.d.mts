export type AuditState = "pending" | "running" | "passed" | "warning" | "failed" | "not_run" | "cancelled";
export function classifyDatabaseProbe(error: unknown): AuditState;
export function safeAuditError(error: unknown): { code: string; message: string };
export function summarizeAudit(results: Array<{ state: AuditState }>): { total: number; passed: number; warning: number; failed: number; notRun: number; cancelled: number; score: number; overall: "failed" | "partial" | "passed" | "unknown" };
export function auditHistoryKey(): string;
