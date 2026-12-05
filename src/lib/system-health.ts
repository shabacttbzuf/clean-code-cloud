export type HealthTestStatus =
  "success" | "warning" | "failure" | "running" | "not_run" | "cancelled";

export type HealthTestCategory =
  "auth" | "permissions" | "database" | "supabase" | "ci" | "connectivity" | "server_cli";

export type HealthExecutionMode = "browser" | "server_or_cli";

export type DatabaseProbeStatus =
  "available" | "permission_denied" | "missing_resource" | "connection_error" | "not_run";

export type HealthTestItem = {
  id: string;
  category: HealthTestCategory;
  executionMode: HealthExecutionMode;
  name: string;
  description: string;
  status: HealthTestStatus;
  durationMs?: number;
  executedAt?: string;
  details?: string;
  reason?: string;
  remediation?: string;
  meta?: Record<string, string | number | boolean | null>;
};

export type HealthSummaryStats = {
  total: number;
  browserTotal: number;
  completedCount: number;
  successCount: number;
  warningCount: number;
  failureCount: number;
  notRunCount: number;
  cancelledCount: number;
  runningCount: number;
  progressPercent: number;
  scorePercent: number;
  overallStatus: HealthTestStatus;
  overallLabel: string;
  overallInterpretation: string;
};

export type DatabaseErrorClassification = {
  probeStatus: Exclude<DatabaseProbeStatus, "available" | "not_run">;
  testStatus: "warning" | "failure";
  label: string;
  reason: string;
  remediation: string;
};

export type CiJobSummary = {
  id: string;
  name: string;
  key: "typescript" | "lint" | "tests" | "build" | "browser" | "supabase" | "other";
  label: string;
  status: string;
  conclusion: string | null;
  mappedStatus: HealthTestStatus;
};

export type CiWorkflowClassification = {
  testStatus: "success" | "warning" | "failure" | "not_run";
  runNumber: number | null;
  commitSha: string | null;
  runStatus: string | null;
  runConclusion: string | null;
  htmlUrl: string | null;
  passedCount: number;
  failedCount: number;
  skippedCount: number;
  jobs: CiJobSummary[];
  details: string;
  reason?: string;
  remediation?: string;
};

export type HealthHistoryScope = {
  tenantId: string | null;
  companyId: string | null;
  branchId: string | null;
};

export type HealthHistoryTestSnapshot = {
  id: string;
  name: string;
  status: HealthTestStatus;
};

export type HealthHistoryEntry = {
  id: string;
  created_at: string;
  user_id: string | null;
  tenant_id: string | null;
  action: string;
  changes: {
    total: number;
    success: number;
    warning: number;
    failure: number;
    notRun?: number;
    cancelled?: number;
    duration: number;
    overallStatus?: HealthTestStatus;
    overallLabel?: string;
    systemVersion?: string | null;
    commitSha?: string | null;
    scope?: HealthHistoryScope;
    tests?: HealthHistoryTestSnapshot[];
  } | null;
};

export type ScanDiffItem = {
  id: string;
  name: string;
  previousStatus: HealthTestStatus;
  currentStatus: HealthTestStatus;
  change: "improved" | "regressed" | "unchanged";
};

export type ScanComparison = {
  previousId: string;
  previousDate: string;
  deltas: {
    success: number;
    warning: number;
    failure: number;
    notRun: number;
  };
  improved: ScanDiffItem[];
  regressed: ScanDiffItem[];
  unchangedCount: number;
  summaryText: string;
};

const SENSITIVE_PATTERNS: Array<[RegExp, string]> = [
  [/eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}(?:\.[A-Za-z0-9_-]+)?/g, "[REDACTED_JWT]"],
  [/Bearer\s+[A-Za-z0-9._~+/=-]{6,}/gi, "Bearer [REDACTED_TOKEN]"],
  [/sb_secret_[A-Za-z0-9_-]+/g, "[REDACTED_SB_SECRET]"],
  [/sb_publishable_[A-Za-z0-9_-]+/g, "[REDACTED_SB_KEY]"],
  [
    /((?:apikey|api_key|access_token|refresh_token|token|password|secret|authorization)\s*[:=]\s*)([^\s,;'"&]+)/gi,
    "$1[REDACTED]",
  ],
  [/(https?:\/\/)([^:@\s/]+):([^@\s/]+)@/gi, "$1[REDACTED]:[REDACTED]@"],
];

export function redactSensitiveText(input: unknown): string {
  if (input === null || input === undefined) return "";
  let output =
    typeof input === "string"
      ? input
      : input instanceof Error
        ? input.message
        : JSON.stringify(input);
  for (const [pattern, replacement] of SENSITIVE_PATTERNS) {
    output = output.replace(pattern, replacement);
  }
  return output;
}

export function calculateProgressPercent(
  tests: ReadonlyArray<Pick<HealthTestItem, "status" | "executionMode">>,
): number {
  const runnable = tests.filter((t) => t.executionMode !== "server_or_cli");
  const base = runnable.length > 0 ? runnable : tests;
  if (base.length === 0) return 0;
  const completed = base.filter(
    (t) =>
      t.status === "success" ||
      t.status === "warning" ||
      t.status === "failure" ||
      t.status === "cancelled",
  ).length;
  return Math.round((completed / base.length) * 100);
}

export function summarizeHealthTests(tests: ReadonlyArray<HealthTestItem>): HealthSummaryStats {
  const total = tests.length;
  const browserTotal = tests.filter((t) => t.executionMode !== "server_or_cli").length;
  let successCount = 0;
  let warningCount = 0;
  let failureCount = 0;
  let notRunCount = 0;
  let cancelledCount = 0;
  let runningCount = 0;

  for (const t of tests) {
    if (t.status === "success") successCount += 1;
    else if (t.status === "warning") warningCount += 1;
    else if (t.status === "failure") failureCount += 1;
    else if (t.status === "cancelled") cancelledCount += 1;
    else if (t.status === "running") runningCount += 1;
    else notRunCount += 1;
  }

  const completedCount = successCount + warningCount + failureCount;
  const progressPercent = calculateProgressPercent(tests);

  // Score only evaluates executed checks; not_run/cancelled/running are never counted as passed.
  const executedDenominator = successCount + warningCount + failureCount;
  const scorePercent =
    executedDenominator === 0
      ? 0
      : Math.round(((successCount + warningCount * 0.5) / executedDenominator) * 100);

  let overallStatus: HealthTestStatus;
  let overallLabel: string;
  let overallInterpretation: string;

  if (runningCount > 0) {
    overallStatus = "running";
    overallLabel = "جارٍ تنفيذ الفحص الشامل...";
    overallInterpretation = "يتم فحص مكونات النظام تباعاً، يرجى انتظار اكتمال الاختبارات.";
  } else if (completedCount === 0 && cancelledCount > 0) {
    overallStatus = "cancelled";
    overallLabel = "تم إلغاء الفحص قبل اكتماله";
    overallInterpretation = "أُوقف الفحص من قبل المستخدم ولم تكتمل نتائج الاعتماد.";
  } else if (completedCount === 0) {
    overallStatus = "not_run";
    overallLabel = "لم يبدأ الفحص بعد";
    overallInterpretation = "اضغط «بدء الفحص الشامل» لتشغيل اختبارات المتصفح والخادم.";
  } else if (failureCount > 0) {
    overallStatus = "failure";
    overallLabel = "رُصدت إخفاقات تتطلب معالجة";
    overallInterpretation = "يوجد اختبارات فاشلة تؤثر على الجاهزية أو الاتصال أو الصلاحيات.";
  } else if (cancelledCount > 0) {
    overallStatus = "cancelled";
    overallLabel = "فحص غير مكتمل (أُلغي جزئياً)";
    overallInterpretation = "توقفت بعض الاختبارات قبل تنفيذها ولا يمكن اعتماد النتيجة كنهائية.";
  } else if (warningCount > 0) {
    overallStatus = "warning";
    overallLabel = "ناجح مع تحذيرات تتطلب مراجعة";
    overallInterpretation =
      "الفحوصات الأساسية تعمل ولكن توجد ملاحظات أو فحوصات خادم غير منفذة في المتصفح.";
  } else if (notRunCount > 0) {
    overallStatus = "warning";
    overallLabel = "فحص المتصفح سليم — توجد فحوصات خادم/CLI لم تُنفذ";
    overallInterpretation =
      "نجحت اختبارات المتصفح، بينما تتطلب اختبارات قاعدة البيانات العميقة وCI بيئة الخادم.";
  } else {
    overallStatus = "success";
    overallLabel = "النظام سليم — جميع الفحوصات ناجحة";
    overallInterpretation = "اجتازت جميع المكونات المفحوصة التحقق دون أخطاء أو تحذيرات.";
  }

  return {
    total,
    browserTotal,
    completedCount,
    successCount,
    warningCount,
    failureCount,
    notRunCount,
    cancelledCount,
    runningCount,
    progressPercent,
    scorePercent,
    overallStatus,
    overallLabel,
    overallInterpretation,
  };
}

export function classifyDatabaseError(
  error:
    { code?: string | null; message?: string | null; status?: number | null } | null | undefined,
  tableName = "",
): DatabaseErrorClassification {
  const code = String(error?.code ?? "").toUpperCase();
  const status = typeof error?.status === "number" ? error.status : null;
  const rawMessage = redactSensitiveText(error?.message ?? "");
  const lower = rawMessage.toLowerCase();

  if (
    code === "42501" ||
    status === 401 ||
    status === 403 ||
    lower.includes("permission denied") ||
    lower.includes("row-level security") ||
    lower.includes("insufficient_privilege")
  ) {
    return {
      probeStatus: "permission_denied",
      testStatus: "warning",
      label: "الوصول مرفوض بسبب الصلاحيات",
      reason:
        rawMessage || `تم رفض الوصول إلى ${tableName || "المورد"} بموجب سياسات الصلاحيات (42501).`,
      remediation: "تحقق من دور المستخدم وصلاحيات RLS الخاصة بالجدول.",
    };
  }

  if (
    code === "42P01" ||
    code === "PGRST205" ||
    code === "PGRST204" ||
    status === 404 ||
    lower.includes("does not exist") ||
    lower.includes("could not find the table") ||
    lower.includes("not found")
  ) {
    return {
      probeStatus: "missing_resource",
      testStatus: "failure",
      label: "الجدول أو المورد غير موجود",
      reason: rawMessage || `المورد ${tableName || "المطلوب"} غير موجود في مخطط قاعدة البيانات.`,
      remediation: "تأكد من تطبيق جميع الترحيلات (Migrations) على قاعدة البيانات.",
    };
  }

  return {
    probeStatus: "connection_error",
    testStatus: "failure",
    label: "تعذر الاتصال",
    reason: rawMessage || "تعذر الاتصال بقاعدة البيانات أو انتهت المهلة الزمنية.",
    remediation: "تحقق من اتصال الشبكة وتوفر خدمة Supabase وإعدادات البيئة.",
  };
}

function mapGithubStepOrJobKey(name: string): CiJobSummary["key"] {
  const lower = name.toLowerCase();
  if (lower.includes("typecheck") || lower.includes("typescript")) return "typescript";
  if (lower.includes("lint") || lower.includes("eslint")) return "lint";
  if (lower.includes("pgtap") || lower.includes("supabase") || lower.includes("migrations"))
    return "supabase";
  if (lower.includes("browser") || lower.includes("playwright") || lower.includes("chromium"))
    return "browser";
  if (lower.includes("build") || lower.includes("apk")) return "build";
  if (lower.includes("test")) return "tests";
  return "other";
}

function arabicCiLabel(key: CiJobSummary["key"], fallbackName: string): string {
  switch (key) {
    case "typescript":
      return "فحص TypeScript";
    case "lint":
      return "فحص Lint";
    case "tests":
      return "الاختبارات الآلية (Tests)";
    case "build":
      return "بناء الإنتاج (Production Build)";
    case "browser":
      return "اختبارات المتصفح (Playwright)";
    case "supabase":
      return "Supabase واختبارات pgTAP";
    default:
      return fallbackName;
  }
}

export function mapGithubConclusionToHealthStatus(
  status: string | null | undefined,
  conclusion: string | null | undefined,
): HealthTestStatus {
  const normalizedStatus = (status ?? "").toLowerCase();
  const normalizedConclusion = (conclusion ?? "").toLowerCase();

  if (normalizedStatus !== "completed" && normalizedStatus !== "") {
    if (normalizedStatus === "in_progress" || normalizedStatus === "queued") return "running";
  }
  if (normalizedConclusion === "success") return "success";
  if (
    normalizedConclusion === "failure" ||
    normalizedConclusion === "timed_out" ||
    normalizedConclusion === "startup_failure"
  ) {
    return "failure";
  }
  if (normalizedConclusion === "cancelled") return "cancelled";
  // Never treat "skipped" or "neutral" as "success"
  if (
    normalizedConclusion === "skipped" ||
    normalizedConclusion === "neutral" ||
    normalizedConclusion === "action_required"
  ) {
    return "warning";
  }
  return "not_run";
}

export type RawGithubWorkflowRun = {
  run_number?: number | null;
  head_sha?: string | null;
  status?: string | null;
  conclusion?: string | null;
  html_url?: string | null;
  jobs_url?: string | null;
};

export type RawGithubStep = {
  name?: string | null;
  status?: string | null;
  conclusion?: string | null;
};

export type RawGithubJob = {
  id?: number | string | null;
  name?: string | null;
  status?: string | null;
  conclusion?: string | null;
  steps?: RawGithubStep[] | null;
};

export function classifyCiWorkflowRun(
  run: RawGithubWorkflowRun | null | undefined,
  rawJobs: RawGithubJob[] = [],
): CiWorkflowClassification {
  if (!run) {
    return {
      testStatus: "not_run",
      runNumber: null,
      commitSha: null,
      runStatus: null,
      runConclusion: null,
      htmlUrl: null,
      passedCount: 0,
      failedCount: 0,
      skippedCount: 0,
      jobs: [],
      details: "لم يتم العثور على تشغيلات سابقة لـ GitHub Actions على الفرع main.",
      reason: "لا تتوفر تشغيلات CI منشورة حالياً.",
      remediation: "تحقق من إعدادات مستودع GitHub أو تشغيل سير العمل يدوياً.",
    };
  }

  const jobs: CiJobSummary[] = [];
  for (const job of rawJobs) {
    const jobName = String(job.name ?? "CI Job");
    const steps = Array.isArray(job.steps) ? job.steps : [];
    const relevantSteps = steps.filter((s) => {
      const k = mapGithubStepOrJobKey(String(s.name ?? ""));
      return k !== "other";
    });

    if (relevantSteps.length > 0) {
      relevantSteps.forEach((step, idx) => {
        const sName = String(step.name ?? `Step ${idx + 1}`);
        const key = mapGithubStepOrJobKey(sName);
        jobs.push({
          id: `${job.id ?? jobName}:${idx}`,
          name: sName,
          key,
          label: arabicCiLabel(key, sName),
          status: String(step.status ?? "unknown"),
          conclusion: step.conclusion ?? null,
          mappedStatus: mapGithubConclusionToHealthStatus(step.status, step.conclusion),
        });
      });
    } else {
      const key = mapGithubStepOrJobKey(jobName);
      jobs.push({
        id: String(job.id ?? jobName),
        name: jobName,
        key,
        label: arabicCiLabel(key, jobName),
        status: String(job.status ?? "unknown"),
        conclusion: job.conclusion ?? null,
        mappedStatus: mapGithubConclusionToHealthStatus(job.status, job.conclusion),
      });
    }
  }

  const passedCount = jobs.filter((j) => j.mappedStatus === "success").length;
  const failedCount = jobs.filter((j) => j.mappedStatus === "failure").length;
  const skippedCount = jobs.filter(
    (j) => (j.conclusion ?? "").toLowerCase() === "skipped" || j.mappedStatus === "warning",
  ).length;

  const runNumber = typeof run.run_number === "number" ? run.run_number : null;
  const commitSha = run.head_sha ? String(run.head_sha).slice(0, 7) : null;
  const runStatus = run.status ?? null;
  const runConclusion = run.conclusion ?? null;

  let testStatus: CiWorkflowClassification["testStatus"] = "success";
  let reason: string | undefined;
  let remediation: string | undefined;

  if (runConclusion === "failure" || runConclusion === "timed_out" || failedCount > 0) {
    testStatus = "failure";
    reason = `انتهى تشغيل CI #${runNumber ?? "—"} بالفشل (${failedCount} مهام فاشلة).`;
    remediation = "راجع تفاصيل المهام الفاشلة في GitHub Actions وعالجها قبل النشر.";
  } else if (
    runStatus !== "completed" ||
    skippedCount > 0 ||
    runConclusion === "cancelled" ||
    runConclusion === "skipped"
  ) {
    testStatus = "warning";
    reason =
      skippedCount > 0
        ? `يحتوي تشغيل CI على ${skippedCount} مهام متخطاة (skipped) ولا تُحسب كنجاح.`
        : `حالة التشغيل الحالية: ${runStatus ?? "غير معروف"} (${runConclusion ?? "قيد التنفيذ"}).`;
    remediation = "راجع الخطوات المتخطاة أو قيد التنفيذ في GitHub Actions.";
  }

  const details = `التشغيل #${runNumber ?? "—"} | Commit ${commitSha ?? "—"} | الحالة: ${runStatus ?? "—"} | النتيجة: ${runConclusion ?? "قيد التشغيل"} | ناجح: ${passedCount} · فاشل: ${failedCount} · متخطى/تحذير: ${skippedCount}`;

  return {
    testStatus,
    runNumber,
    commitSha,
    runStatus,
    runConclusion,
    htmlUrl: run.html_url ?? null,
    passedCount,
    failedCount,
    skippedCount,
    jobs,
    details,
    reason,
    remediation,
  };
}

const STATUS_RANK: Record<HealthTestStatus, number> = {
  success: 3,
  warning: 2,
  not_run: 1,
  cancelled: 1,
  running: 1,
  failure: 0,
};

export function compareHealthScans(
  currentTests: ReadonlyArray<HealthTestItem>,
  previousEntry: HealthHistoryEntry | null | undefined,
): ScanComparison | null {
  if (!previousEntry?.changes) return null;
  const summary = summarizeHealthTests(currentTests);
  const prev = previousEntry.changes;

  const deltas = {
    success: summary.successCount - (prev.success ?? 0),
    warning: summary.warningCount - (prev.warning ?? 0),
    failure: summary.failureCount - (prev.failure ?? 0),
    notRun: summary.notRunCount - (prev.notRun ?? 0),
  };

  const improved: ScanDiffItem[] = [];
  const regressed: ScanDiffItem[] = [];
  let unchangedCount = 0;

  if (Array.isArray(prev.tests) && prev.tests.length > 0) {
    const prevMap = new Map(prev.tests.map((item) => [item.id, item] as const));
    for (const current of currentTests) {
      const prevItem = prevMap.get(current.id);
      if (!prevItem) continue;
      const prevRank = STATUS_RANK[prevItem.status] ?? 1;
      const currRank = STATUS_RANK[current.status] ?? 1;
      if (currRank > prevRank) {
        improved.push({
          id: current.id,
          name: current.name,
          previousStatus: prevItem.status,
          currentStatus: current.status,
          change: "improved",
        });
      } else if (currRank < prevRank) {
        regressed.push({
          id: current.id,
          name: current.name,
          previousStatus: prevItem.status,
          currentStatus: current.status,
          change: "regressed",
        });
      } else {
        unchangedCount += 1;
      }
    }
  }

  const summaryParts: string[] = [];
  if (deltas.failure < 0) summaryParts.push(`تراجع الإخفاق بمقدار ${Math.abs(deltas.failure)}`);
  else if (deltas.failure > 0) summaryParts.push(`زيادة الإخفاق بمقدار ${deltas.failure}`);
  if (deltas.success > 0) summaryParts.push(`تحسن النجاح بمقدار +${deltas.success}`);
  else if (deltas.success < 0) summaryParts.push(`انخفض النجاح بمقدار ${Math.abs(deltas.success)}`);

  return {
    previousId: previousEntry.id,
    previousDate: previousEntry.created_at,
    deltas,
    improved,
    regressed,
    unchangedCount,
    summaryText:
      summaryParts.length > 0
        ? summaryParts.join(" · ")
        : "مطابق للفحص السابق في النتائج الإجمالية",
  };
}

export type ActorHealthScope = {
  isSuperOwner: boolean;
  isTenantWide: boolean;
  hasCompanyWideAdmin: boolean;
  allowedCompanyIds: string[];
  allowedBranchIds: string[];
};

export function canAccessHistoryEntry(
  actorScope: ActorHealthScope,
  actorUserId: string,
  entry: {
    user_id: string | null;
    tenant_id: string | null;
    scope?: HealthHistoryScope | null;
  },
  requestedTenantId: string | null,
): boolean {
  if (actorScope.isSuperOwner) {
    return requestedTenantId ? entry.tenant_id === requestedTenantId : true;
  }
  if (!requestedTenantId || entry.tenant_id !== requestedTenantId) {
    return false;
  }
  if (actorScope.isTenantWide) {
    return true;
  }

  const entryCompanyId = entry.scope?.companyId ?? null;
  const entryBranchId = entry.scope?.branchId ?? null;

  if (actorScope.hasCompanyWideAdmin) {
    if (entryCompanyId) {
      return actorScope.allowedCompanyIds.includes(entryCompanyId);
    }
    return entry.user_id === actorUserId;
  }

  if (actorScope.allowedBranchIds.length > 0) {
    if (entryBranchId) {
      return actorScope.allowedBranchIds.includes(entryBranchId);
    }
    return entry.user_id === actorUserId && !entryCompanyId;
  }

  if (actorScope.allowedCompanyIds.length > 0) {
    if (entryCompanyId) {
      return actorScope.allowedCompanyIds.includes(entryCompanyId);
    }
    return entry.user_id === actorUserId;
  }

  return entry.user_id === actorUserId;
}

export async function runWithBoundedConcurrency<T>(
  tasks: ReadonlyArray<() => Promise<T>>,
  concurrency: number,
  signal?: AbortSignal,
): Promise<Array<{ status: "fulfilled"; value: T } | { status: "aborted" }>> {
  const limit = Math.max(1, Math.floor(concurrency));
  const results: Array<{ status: "fulfilled"; value: T } | { status: "aborted" }> = new Array(
    tasks.length,
  );
  let cursor = 0;

  async function worker() {
    while (cursor < tasks.length) {
      if (signal?.aborted) {
        return;
      }
      const index = cursor;
      cursor += 1;
      if (signal?.aborted) {
        results[index] = { status: "aborted" };
        continue;
      }
      const value = await tasks[index]();
      results[index] = { status: "fulfilled", value };
    }
  }

  const workers = Array.from({ length: Math.min(limit, tasks.length) }, () => worker());
  await Promise.all(workers);

  for (let i = 0; i < results.length; i += 1) {
    if (!results[i]) results[i] = { status: "aborted" };
  }
  return results;
}

export function statusLabelAr(status: HealthTestStatus): string {
  switch (status) {
    case "success":
      return "ناجح";
    case "warning":
      return "تحذير";
    case "failure":
      return "فشل";
    case "running":
      return "قيد التنفيذ...";
    case "cancelled":
      return "أُلغي";
    default:
      return "لم يُنفذ";
  }
}

export function categoryLabelAr(category: HealthTestCategory): string {
  switch (category) {
    case "auth":
      return "المصادقة والجلسات";
    case "permissions":
      return "الصلاحيات وعزل البيانات";
    case "database":
      return "فحوصات قاعدة البيانات";
    case "supabase":
      return "موارد Supabase وأمن المفاتيح";
    case "ci":
      return "الجودة وGitHub CI";
    case "connectivity":
      return "الاتصال والعمل دون اتصال";
    case "server_cli":
      return "فحوصات الخادم والـ CLI (خارج المتصفح)";
  }
}

function escapeHtml(value: string): string {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

export function buildHealthReportHtml(input: {
  createdAt: string;
  systemVersion: string;
  commitSha: string | null;
  summary: HealthSummaryStats;
  durationMs: number | null;
  tests: ReadonlyArray<HealthTestItem>;
}): string {
  const rows = input.tests
    .map((test) => {
      const detail = redactSensitiveText(test.details || test.reason || "لم يتم تنفيذ الفحص");
      const remediation = test.remediation
        ? `<div class="rem">المعالجة: ${escapeHtml(redactSensitiveText(test.remediation))}</div>`
        : "";
      return `<tr>
        <td><b>${escapeHtml(test.name)}</b><div class="sub">${escapeHtml(test.description)}</div></td>
        <td>${escapeHtml(categoryLabelAr(test.category))}</td>
        <td><span class="badge status-${escapeHtml(test.status)}">${escapeHtml(statusLabelAr(test.status))}</span></td>
        <td class="num">${test.durationMs !== undefined ? `${test.durationMs}ms` : "—"}</td>
        <td>${escapeHtml(detail)}${remediation}</td>
      </tr>`;
    })
    .join("");

  return `<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8" />
<title>تقرير مركز صحة النظام — إدارة الوتيري بلس</title>
<style>
  body { font-family: Tahoma, Arial, sans-serif; color: #0f172a; margin: 24px; direction: rtl; }
  h1 { margin: 0 0 6px; font-size: 20px; }
  .meta { font-size: 12px; color: #475569; margin-bottom: 16px; display: flex; flex-wrap: wrap; gap: 16px; }
  .cards { display: grid; grid-template-columns: repeat(5, 1fr); gap: 8px; margin-bottom: 16px; }
  .card { border: 1px solid #cbd5e1; border-radius: 8px; padding: 10px; }
  .card .k { font-size: 11px; color: #64748b; }
  .card .v { font-size: 18px; font-weight: 700; margin-top: 4px; }
  table { width: 100%; border-collapse: collapse; font-size: 12px; }
  th, td { border: 1px solid #cbd5e1; padding: 8px; text-align: right; vertical-align: top; }
  th { background: #f1f5f9; }
  .sub { font-size: 11px; color: #64748b; margin-top: 2px; }
  .rem { font-size: 11px; color: #b45309; margin-top: 4px; }
  .num { font-family: monospace; white-space: nowrap; }
  .badge { padding: 2px 8px; border-radius: 4px; font-weight: 700; font-size: 11px; display: inline-block; }
  .status-success { background: #dcfce7; color: #166534; }
  .status-warning { background: #fef3c7; color: #92400e; }
  .status-failure { background: #fee2e2; color: #991b1b; }
  .status-not_run, .status-cancelled { background: #e2e8f0; color: #334155; }
  @media print { body { margin: 10mm; } }
</style>
</head>
<body>
  <h1>إدارة الوتيري بلس — تقرير مركز صحة النظام والتدقيق الشامل</h1>
  <div class="meta">
    <div><b>تاريخ التقرير:</b> ${escapeHtml(new Date(input.createdAt).toLocaleString("ar-EG"))}</div>
    <div><b>إصدار النظام:</b> ${escapeHtml(input.systemVersion)}</div>
    <div><b>Commit SHA:</b> ${escapeHtml(input.commitSha ?? "غير متاح في بيئة التشغيل")}</div>
    <div><b>المدة:</b> ${input.durationMs !== null ? `${(input.durationMs / 1000).toFixed(2)} ثانية` : "—"}</div>
    <div><b>النتيجة الإجمالية:</b> ${escapeHtml(input.summary.overallLabel)} (${input.summary.scorePercent}%)</div>
  </div>
  <div class="cards">
    <div class="card"><div class="k">ناجح</div><div class="v">${input.summary.successCount}</div></div>
    <div class="card"><div class="k">تحذير</div><div class="v">${input.summary.warningCount}</div></div>
    <div class="card"><div class="k">فشل</div><div class="v">${input.summary.failureCount}</div></div>
    <div class="card"><div class="k">لم يُنفذ</div><div class="v">${input.summary.notRunCount}</div></div>
    <div class="card"><div class="k">أُلغي</div><div class="v">${input.summary.cancelledCount}</div></div>
  </div>
  <table>
    <thead>
      <tr>
        <th>الاختبار</th>
        <th>التصنيف</th>
        <th>الحالة</th>
        <th>المدة</th>
        <th>التفاصيل والمعالجة</th>
      </tr>
    </thead>
    <tbody>${rows}</tbody>
  </table>
  <script>window.onload = function(){ setTimeout(function(){ window.print(); }, 150); };</script>
</body>
</html>`;
}
