import { createFileRoute } from "@tanstack/react-router";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useServerFn } from "@tanstack/react-start";
import { supabase } from "@/integrations/supabase/client";
import { useActiveTenant } from "@/hooks/use-active-tenant";
import { useSuperOwner } from "@/hooks/use-super-owner";
import {
  getHealthScanHistory,
  recordHealthScanResult,
  verifyHealthAuditScope,
} from "@/lib/health.functions";
import {
  buildHealthReportHtml,
  categoryLabelAr,
  classifyCiWorkflowRun,
  classifyDatabaseError,
  compareHealthScans,
  redactSensitiveText,
  runWithBoundedConcurrency,
  statusLabelAr,
  summarizeHealthTests,
  type CiJobSummary,
  type HealthTestCategory,
  type HealthTestItem,
  type HealthTestStatus,
  type RawGithubJob,
  type RawGithubWorkflowRun,
} from "@/lib/system-health";
import { PageHeader } from "@/components/page-header";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Progress } from "@/components/ui/progress";
import {
  AlertTriangle,
  CheckCircle2,
  ChevronDown,
  ChevronUp,
  Clock,
  Download,
  FileCode2,
  FileText,
  History,
  Play,
  Printer,
  RefreshCw,
  RotateCw,
  Server,
  ShieldCheck,
  Square,
  XCircle,
} from "lucide-react";
import { toast } from "sonner";

export const Route = createFileRoute("/_authenticated/health")({
  component: SystemHealthPage,
});

type HealthItemTemplate = Omit<HealthTestItem, "status">;

type HealthUiTestItem = HealthTestItem & {
  ciJobs?: CiJobSummary[];
  ciUrl?: string | null;
};

type ServerScopeState = {
  authorized: boolean;
  isSuperOwner: boolean;
  serverEnvOk: boolean;
  serverIssues: string[];
  systemVersion: string;
  commitSha: string | null;
};

const INITIAL_TESTS: HealthItemTemplate[] = [
  // Auth & Sessions
  {
    id: "auth_session",
    category: "auth",
    executionMode: "browser",
    name: "صلاحية الجلسة الحالية",
    description: "التحقق من وجود جلسة مستخدم نشطة وغير منتهية الصلاحية.",
  },
  {
    id: "auth_user_match",
    category: "auth",
    executionMode: "browser",
    name: "مطابقة المستخدم المصادق عليه",
    description: "التحقق من تطابق هوية auth.uid() مع جدول الملفات الشخصية profiles.",
  },
  {
    id: "auth_service_health",
    category: "auth",
    executionMode: "browser",
    name: "جاهزية خدمة المصادقة (Auth API)",
    description: "فحص استجابة خدمة Supabase Auth وحالة التحقق من الهوية عبر الخادم.",
  },
  {
    id: "auth_permissions",
    category: "auth",
    executionMode: "browser",
    name: "صلاحيات مركز التدقيق للمستخدم",
    description: "التحقق من امتلاك المستخدم صلاحيات عرض صحة النظام والتدقيق عبر الخادم.",
  },

  // Permissions & Isolation
  {
    id: "perm_super_owner",
    category: "permissions",
    executionMode: "browser",
    name: "صلاحيات المالك الرئيسي (Super Owner)",
    description: "التحقق من حالة المالك الرئيسي عبر بوابة التحقق الآمنة.",
  },
  {
    id: "perm_tenant_scope",
    category: "permissions",
    executionMode: "browser",
    name: "نطاق المؤسسة والفرع النشط",
    description: "التحقق من وجود نطاق مؤسسة نشط للجلسة الحالية؛ لا يختبر منع الوصول بين المؤسسات.",
  },
  {
    id: "perm_rls_enforcement",
    category: "permissions",
    executionMode: "browser",
    name: "فحص تمهيدي لسياسات RLS",
    description:
      "تنفيذ استعلام ضمن الجلسة الحالية؛ التحقق الفعلي من RLS والعزل يتم عبر كتالوج قاعدة البيانات واختبارات pgTAP.",
  },

  // Database Probes
  {
    id: "db_profiles",
    category: "database",
    executionMode: "browser",
    name: "فحص جدول الملفات الشخصية",
    description: "التحقق من إمكانية قراءة جدول profiles ضمن صلاحيات المستخدم.",
  },
  {
    id: "db_companies",
    category: "database",
    executionMode: "browser",
    name: "فحص جدول الشركات",
    description: "التحقق من إمكانية الوصول إلى جدول companies.",
  },
  {
    id: "db_branches",
    category: "database",
    executionMode: "browser",
    name: "فحص جدول الفروع",
    description: "التحقق من إمكانية الوصول إلى جدول branches.",
  },
  {
    id: "db_products",
    category: "database",
    executionMode: "browser",
    name: "فحص جدول المنتجات والمخزون",
    description: "التحقق من الوصول لبيانات المنتجات ضمن نطاق الشركة/المؤسسة.",
  },
  {
    id: "db_sales",
    category: "database",
    executionMode: "browser",
    name: "فحص جدول المبيعات والفواتير",
    description: "التحقق من إمكانية قراءة سجلات المبيعات الآمنة.",
  },
  {
    id: "db_notifications",
    category: "database",
    executionMode: "browser",
    name: "فحص جدول الإشعارات",
    description: "التحقق من الوصول إلى جدول التنبيهات والإشعارات.",
  },
  {
    id: "db_expenses",
    category: "database",
    executionMode: "browser",
    name: "فحص جدول المصروفات",
    description: "التحقق من إمكانية قراءة جدول expenses ضمن صلاحيات المحاسبة.",
  },
  {
    id: "db_cash_sessions",
    category: "database",
    executionMode: "browser",
    name: "فحص جدول ورديات الصندوق",
    description: "التحقق من إمكانية قراءة جدول cash_sessions ضمن نطاق الفرع.",
  },
  {
    id: "db_payroll_runs",
    category: "database",
    executionMode: "browser",
    name: "فحص جدول دورات الرواتب",
    description: "التحقق من إمكانية قراءة جدول payroll_runs ضمن صلاحيات الموارد البشرية.",
  },

  // Supabase REST & Key Security
  {
    id: "supabase_rest",
    category: "supabase",
    executionMode: "browser",
    name: "فحص موثوقية REST والمهل الزمنية",
    description: "التحقق من استجابة واجهات REST الخاصة بـ Supabase ضمن المهل الزمنية.",
  },
  {
    id: "supabase_service_key_guard",
    category: "supabase",
    executionMode: "browser",
    name: "حماية مفاتيح المشرف السرية",
    description:
      "التحقق من خلو بيئة المتصفح من أسماء مفاتيح الخدمة والتحقق من جاهزية أسرار الخادم.",
  },

  // GitHub CI
  {
    id: "ci_github_actions",
    category: "ci",
    executionMode: "browser",
    name: "فحص أحدث تشغيل لـ GitHub Actions",
    description: "التحقق من حالة آخر تشغيل ومهام CI للفرع الرئيسي (main).",
  },

  // Connectivity & Local Capabilities
  {
    id: "conn_internet",
    category: "connectivity",
    executionMode: "browser",
    name: "اتصال المتصفح بالإنترنت",
    description: "التحقق من حالة الاتصال بشبكة الإنترنت (navigator.onLine).",
  },
  {
    id: "conn_supabase_ping",
    category: "connectivity",
    executionMode: "browser",
    name: "الاتصال بخدمة Supabase",
    description: "التحقق من إمكانية الاتصال بخادم قاعدة البيانات.",
  },
  {
    id: "conn_service_worker",
    category: "connectivity",
    executionMode: "browser",
    name: "حالة Service Worker",
    description: "التحقق من تسجيل وتفعيل Service Worker الخاص بالتطبيق.",
  },
  {
    id: "conn_offline_first",
    category: "connectivity",
    executionMode: "browser",
    name: "جاهزية التخزين المحلي",
    description: "التحقق من توفر LocalStorage للتخزين المحلي.",
  },

  // Explicit Server / CLI non-browser verification items
  {
    id: "srv_pgtap_suite",
    category: "server_cli",
    executionMode: "server_or_cli",
    name: "اختبارات قاعدة البيانات (pgTAP & RLS)",
    description:
      "تُنفّذ عبر Supabase CLI / GitHub Actions (`supabase test db`) ولا تُحاكى داخل المتصفح.",
  },
  {
    id: "srv_playwright_e2e",
    category: "server_cli",
    executionMode: "server_or_cli",
    name: "اختبارات المتصفح والاستجابة (Playwright)",
    description: "تُنفّذ في بيئة CI عبر متصفح Chromium معزول ولا تُشغّل داخل جلسة المستخدم.",
  },
  {
    id: "srv_bundle_secret_grep",
    category: "server_cli",
    executionMode: "server_or_cli",
    name: "فحص حزمة البناء بحثاً عن الأسرار",
    description: "يُنفّذ على مخرجات البناء في الخادم أو خط CI بعد `npm run build`.",
  },
];

const DB_PROBE_TABLES: Record<
  string,
  {
    table:
      | "profiles"
      | "companies"
      | "branches"
      | "products"
      | "sales"
      | "notifications"
      | "expenses"
      | "cash_sessions"
      | "payroll_runs";
    label: string;
  }
> = {
  db_profiles: { table: "profiles", label: "الملفات الشخصية" },
  db_companies: { table: "companies", label: "الشركات" },
  db_branches: { table: "branches", label: "الفروع" },
  db_products: { table: "products", label: "المنتجات" },
  db_sales: { table: "sales", label: "المبيعات" },
  db_notifications: { table: "notifications", label: "الإشعارات" },
  db_expenses: { table: "expenses", label: "المصروفات" },
  db_cash_sessions: { table: "cash_sessions", label: "ورديات الصندوق" },
  db_payroll_runs: { table: "payroll_runs", label: "دورات الرواتب" },
};

function badgeVariantForStatus(
  status: HealthTestStatus,
): "default" | "secondary" | "destructive" | "outline" {
  switch (status) {
    case "success":
      return "default";
    case "warning":
      return "secondary";
    case "failure":
      return "destructive";
    default:
      return "outline";
  }
}

function makeAbortError(): Error {
  const err = new Error("Aborted");
  err.name = "AbortError";
  return err;
}

function isAbortLikeError(err: unknown): boolean {
  return (
    (err instanceof Error && err.name === "AbortError") ||
    (typeof DOMException !== "undefined" &&
      err instanceof DOMException &&
      err.name === "AbortError")
  );
}

async function fetchJsonWithTimeout<T>(
  url: string,
  parentSignal: AbortSignal,
  timeoutMs: number,
  headers: Record<string, string> = {},
): Promise<{ ok: boolean; status: number; data: T | null }> {
  if (parentSignal.aborted) throw makeAbortError();
  const localController = new AbortController();
  const onParentAbort = () => localController.abort();
  parentSignal.addEventListener("abort", onParentAbort, { once: true });
  const timeoutId = globalThis.setTimeout(() => localController.abort(), timeoutMs);
  try {
    const res = await fetch(url, {
      signal: localController.signal,
      headers,
    });
    if (!res.ok) {
      return { ok: false, status: res.status, data: null };
    }
    const json = (await res.json()) as T;
    return { ok: true, status: res.status, data: json };
  } finally {
    globalThis.clearTimeout(timeoutId);
    parentSignal.removeEventListener("abort", onParentAbort);
  }
}

function SystemHealthPage() {
  const {
    tenantId,
    activeCompanyId,
    activeBranchId,
    hasPermission,
    loading: tLoading,
  } = useActiveTenant();
  const { isSuperOwner } = useSuperOwner();
  const queryClient = useQueryClient();

  const verifyScopeFn = useServerFn(verifyHealthAuditScope);
  const getHistoryFn = useServerFn(getHealthScanHistory);
  const recordResultFn = useServerFn(recordHealthScanResult);

  const canView = isSuperOwner || hasPermission("audit.view") || hasPermission("settings.view");

  const [tests, setTests] = useState<HealthUiTestItem[]>(() =>
    INITIAL_TESTS.map((t) => ({
      ...t,
      status: "not_run",
      ...(t.executionMode === "server_or_cli"
        ? { details: "يتطلب التنفيذ من الخادم أو سطر الأوامر؛ لا يُحسب كناجح داخل المتصفح." }
        : {}),
    })),
  );
  const [isRunning, setIsRunning] = useState(false);
  const [scanCancelled, setScanCancelled] = useState(false);
  const [startTime, setStartTime] = useState<string | null>(null);
  const [endTime, setEndTime] = useState<string | null>(null);
  const [durationMs, setDurationMs] = useState<number | null>(null);
  const [expandedTestId, setExpandedTestId] = useState<string | null>(null);
  const [selectedCategory, setSelectedCategory] = useState<HealthTestCategory | "all" | "issues">(
    "all",
  );
  const [serverMeta, setServerMeta] = useState<{ systemVersion: string; commitSha: string | null }>(
    {
      systemVersion: "1.0.0",
      commitSha: null,
    },
  );

  const abortControllerRef = useRef<AbortController | null>(null);

  useEffect(() => {
    return () => {
      abortControllerRef.current?.abort();
    };
  }, []);

  const historyQuery = useQuery({
    queryKey: ["system-health-history", tenantId, activeCompanyId, activeBranchId, isSuperOwner],
    queryFn: async () => {
      try {
        return await getHistoryFn({
          data: {
            tenantId: tenantId ?? null,
            companyId: activeCompanyId ?? null,
            branchId: activeBranchId ?? null,
          },
        });
      } catch (error) {
        throw new Error(
          `تعذر تحميل سجل فحوصات النظام: ${redactSensitiveText(error instanceof Error ? error.message : String(error))}`,
        );
      }
    },
    enabled: canView && !tLoading && (Boolean(tenantId) || isSuperOwner),
  });

  const saveAuditLog = useCallback(
    async (
      finalTests: ReadonlyArray<HealthUiTestItem>,
      totalDuration: number,
      resolvedCommitSha: string | null,
    ): Promise<boolean> => {
      try {
        if (!tenantId && !isSuperOwner) return false;
        const stats = summarizeHealthTests(finalTests);
        await recordResultFn({
          data: {
            tenantId: tenantId ?? null,
            companyId: activeCompanyId ?? null,
            branchId: activeBranchId ?? null,
            total: stats.total,
            success: stats.successCount,
            warning: stats.warningCount,
            failure: stats.failureCount,
            notRun: stats.notRunCount,
            cancelled: stats.cancelledCount,
            duration: totalDuration,
            overallStatus: stats.overallStatus,
            overallLabel: stats.overallLabel,
            commitSha: resolvedCommitSha,
            tests: finalTests.map((t) => ({
              id: t.id,
              name: t.name,
              status: t.status,
            })),
          },
        });
        await queryClient.invalidateQueries({ queryKey: ["system-health-history"] });
        return true;
      } catch (error) {
        toast.error(
          `تعذر حفظ سجل التدقيق: ${redactSensitiveText(error instanceof Error ? error.message : String(error))}`,
        );
        return false;
      }
    },
    [activeBranchId, activeCompanyId, isSuperOwner, queryClient, recordResultFn, tenantId],
  );

  const runSingleCheck = useCallback(
    async (
      item: HealthItemTemplate,
      signal: AbortSignal,
      scopePromise: Promise<ServerScopeState | null>,
    ): Promise<HealthUiTestItem> => {
      if (item.executionMode === "server_or_cli") {
        return {
          ...item,
          status: "not_run",
          executedAt: new Date().toISOString(),
          details: "يتطلب التنفيذ من الخادم أو سطر الأوامر؛ لا يُحسب كناجح داخل المتصفح.",
        };
      }

      if (signal.aborted) {
        return {
          ...item,
          status: "cancelled",
          executedAt: new Date().toISOString(),
          reason: "تم إلغاء الفحص قبل بدء هذا الاختبار.",
        };
      }

      const testStart = Date.now();
      let status: HealthTestStatus = "success";
      let details = "";
      let reason = "";
      let remediation = "";
      let ciJobs: CiJobSummary[] | undefined;
      let ciUrl: string | null | undefined;

      try {
        const dbSpec = DB_PROBE_TABLES[item.id];
        if (dbSpec) {
          const { count, error } = await supabase
            .from(dbSpec.table)
            .select("*", { count: "exact", head: true })
            .abortSignal(signal);
          if (error) {
            const classified = classifyDatabaseError(error, dbSpec.table);
            status = classified.testStatus;
            reason = classified.reason;
            remediation = classified.remediation;
          } else {
            details = `الجدول متاح (${dbSpec.label}). إجمالي السجلات ضمن صلاحياتك: ${count ?? 0}`;
          }
        } else {
          switch (item.id) {
            case "auth_session": {
              const { data, error } = await supabase.auth.getSession();
              if (error || !data?.session) {
                status = "failure";
                reason = redactSensitiveText(error?.message) || "لا توجد جلسة مستخدم نشطة.";
                remediation = "قم بتسجيل الدخول مرة أخرى إلى النظام.";
              } else {
                const expMs = data.session.expires_at ? data.session.expires_at * 1000 : null;
                const minsLeft = expMs
                  ? Math.max(0, Math.round((expMs - Date.now()) / 60_000))
                  : null;
                details = `المستخدم مُصادق عليه (${data.session.user.email ?? "—"})${minsLeft !== null ? ` · متبقي للجلسة ${minsLeft} دقيقة` : ""}.`;
              }
              break;
            }
            case "auth_user_match": {
              const { data: userRes, error: userError } = await supabase.auth.getUser();
              const authId = userRes?.user?.id;
              if (userError || !authId) {
                status = "failure";
                reason =
                  redactSensitiveText(userError?.message) || "لم تُرجع خدمة المصادقة مستخدماً نشطاً.";
                remediation =
                  "تحقق من صلاحية الجلسة واتصال خدمة المصادقة، ثم أعد تسجيل الدخول عند الحاجة.";
              } else {
                const { data: profile, error: profErr } = await supabase
                  .from("profiles")
                  .select("id, full_name")
                  .eq("id", authId)
                  .abortSignal(signal)
                  .maybeSingle();
                if (profErr) {
                  const classified = classifyDatabaseError(profErr, "profiles");
                  status = classified.testStatus;
                  reason = classified.reason;
                  remediation = classified.remediation;
                } else if (!profile) {
                  status = "warning";
                  reason = "لم يتم العثور على سجل الملف الشخصي مطابقاً لـ auth.uid().";
                  remediation = "تأكد من اكتمال إنشاء الملف الشخصي للمستخدم.";
                } else {
                  details = `تمت مطابقة الهوية بنجاح: ${profile.full_name || authId}`;
                }
              }
              break;
            }
            case "auth_service_health": {
              const supabaseUrl = (
                import.meta.env.VITE_SUPABASE_URL as string | undefined
              )?.replace(/\/$/, "");
              const supabaseKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as
                string | undefined;
              const serverScope = await scopePromise;
              if (!supabaseUrl || !supabaseKey) {
                status = "failure";
                reason =
                  "متغيرات VITE_SUPABASE_URL أو VITE_SUPABASE_PUBLISHABLE_KEY غير مضبوطة في الواجهة.";
                remediation = "تحقق من ملف البيئة وإعادة بناء التطبيق.";
              } else {
                const pingStart = Date.now();
                const localController = new AbortController();
                const onAbort = () => localController.abort();
                signal.addEventListener("abort", onAbort, { once: true });
                const timer = globalThis.setTimeout(() => localController.abort(), 6_000);
                try {
                  const res = await fetch(`${supabaseUrl}/auth/v1/health`, {
                    headers: { apikey: supabaseKey },
                    signal: localController.signal,
                  });
                  const elapsed = Date.now() - pingStart;
                  if (res.ok) {
                    details = `خدمة المصادقة تستجيب بنجاح (${elapsed}ms)${serverScope?.authorized ? " · الجلسة موثقة على الخادم" : ""}.`;
                  } else {
                    status = "warning";
                    reason = `استجابة خدمة المصادقة أرجعت رمزاً غير متوقع (HTTP ${res.status}).`;
                    remediation = "راجع حالة خدمة Supabase Auth من لوحة المشروع.";
                  }
                } finally {
                  globalThis.clearTimeout(timer);
                  signal.removeEventListener("abort", onAbort);
                }
              }
              break;
            }
            case "auth_permissions": {
              const serverScope = await scopePromise;
              if (canView && serverScope?.authorized) {
                details = "تم التحقق من صلاحية مركز صحة النظام والتدقيق في الواجهة والخادم بنجاح.";
              } else if (canView) {
                status = "warning";
                reason = "تم التحقق في الواجهة فقط؛ تعذر إتمام التحقق من الخادم في هذه اللحظة.";
                remediation = "تأكد من صلاحية الجلسة وأعد المحاولة.";
              } else {
                status = "failure";
                reason = "المستخدم الحالي لا يمتلك الصلاحية المطلوبة لعرض مركز صحة النظام.";
                remediation = "تواصل مع مسؤول النظام (Super Owner) لمنحك صلاحية audit.view.";
              }
              break;
            }
            case "perm_super_owner": {
              const serverScope = await scopePromise;
              const ownerState = serverScope ? serverScope.isSuperOwner : isSuperOwner;
              details = ownerState
                ? "المستخدم الحالي مسجل كمالك رئيسي للنظام (Super Owner)."
                : "المستخدم بصلاحيات مؤسسة/شركة/فرع مقيدة (ليس Super Owner).";
              break;
            }
            case "perm_tenant_scope": {
              if (!tenantId && !isSuperOwner) {
                status = "warning";
                reason = "لم يتم تحديد مؤسسة نشطة للمستخدم.";
                remediation = "اختر المؤسسة النشطة من شريط التنقل العلوي.";
              } else {
                details = `المؤسسة النشطة: ${tenantId || "مالك رئيسي عام"}${activeCompanyId ? ` · الشركة: ${activeCompanyId.slice(0, 8)}` : ""}${activeBranchId ? ` · الفرع: ${activeBranchId.slice(0, 8)}` : ""}`;
              }
              break;
            }
            case "perm_rls_enforcement": {
              // A successful client read cannot prove that RLS is enabled or correctly scoped.
              const { error } = await supabase
                .from("tenants")
                .select("id")
                .limit(1)
                .abortSignal(signal);
              if (error) {
                status = "warning";
                reason = `تعذر تنفيذ استعلام القراءة التجريبي: ${redactSensitiveText(error.message)}`;
                remediation = "راجع صلاحيات المستخدم وسياسات RLS عبر اختبارات قاعدة البيانات.";
              } else {
                status = "warning";
                details = "نجح استعلام القراءة ضمن صلاحيات الجلسة الحالية.";
                reason = "هذا الاختبار لا يستطيع إثبات أن RLS مفعّل أو أن عزل الشركات والفروع صحيح.";
                remediation =
                  "التحقق الفعلي من RLS والعزل يتم عبر كتالوج قاعدة البيانات واختبارات pgTAP.";
              }
              break;
            }
            case "supabase_rest": {
              const pingStart = Date.now();
              const { error } = await supabase
                .from("tenants")
                .select("id")
                .limit(1)
                .abortSignal(signal);
              const pingTime = Date.now() - pingStart;
              if (error) {
                const classified = classifyDatabaseError(error, "tenants");
                status = classified.testStatus === "failure" ? "failure" : "warning";
                reason = classified.reason;
                remediation = classified.remediation;
              } else if (pingTime > 2_500) {
                status = "warning";
                details = `استجابة REST بطيئة نسبياً (${pingTime} مللي ثانية).`;
                reason = "تجاوز زمن الاستجابة 2.5 ثانية.";
                remediation = "تحقق من جودة الاتصال وزمن الاستجابة لخادم Supabase.";
              } else {
                details = `استجابة خادم REST سليمة (${pingTime} مللي ثانية).`;
              }
              break;
            }
            case "supabase_service_key_guard": {
              const exposedSecretNames = Object.keys(import.meta.env).filter(
                (key) => key.includes("SERVICE_ROLE") || key.includes("SECRET_KEY"),
              );
              const serverScope = await scopePromise;
              if (exposedSecretNames.length > 0) {
                status = "failure";
                reason = `تم رصد أسماء متغيرات عامة يحتمل أنها أسرار: ${exposedSecretNames.join(", ")}.`;
                remediation = "أزل الأسرار من متغيرات VITE_* وأعد تدوير أي مفتاح سبق كشفه.";
              } else if (serverScope && !serverScope.serverEnvOk) {
                status = "warning";
                details = "بيئة المتصفح خالية من أسماء مفاتيح الخدمة السرية.";
                reason = serverScope.serverIssues.join(" · ");
                remediation = "استكمل متغيرات الخادم في ملف البيئة أو منصة الاستضافة.";
              } else {
                status = "warning";
                details = "لم تُكتشف أسماء متغيرات عامة للأسرار في المتصفح، ومفاتيح الخادم مضبوطة.";
                reason =
                  "فحص وقت التشغيل لا يفحص ملفات JavaScript المبنية ولا يستطيع إثبات خلو الحزمة من الأسرار.";
                remediation = "نفّذ فحصاً آلياً لمخرجات البناء في CI قبل النشر.";
              }
              break;
            }
            case "ci_github_actions": {
              try {
                const runsRes = await fetchJsonWithTimeout<{
                  workflow_runs?: RawGithubWorkflowRun[];
                }>(
                  "https://api.github.com/repos/shabacttbzuf/clean-code-cloud/actions/runs?branch=main&per_page=1",
                  signal,
                  6_500,
                  { Accept: "application/vnd.github+json" },
                );
                if (!runsRes.ok || !runsRes.data) {
                  status = "warning";
                  reason = `تعذر الاتصال بـ GitHub API (HTTP ${runsRes.status}).`;
                  remediation = "تأكد من اتصال الإنترنت أو قيود معدل الطلبات (Rate Limit).";
                } else {
                  const latest = runsRes.data.workflow_runs?.[0];
                  let jobs: RawGithubJob[] = [];
                  if (latest?.jobs_url) {
                    const jobsRes = await fetchJsonWithTimeout<{ jobs?: RawGithubJob[] }>(
                      latest.jobs_url,
                      signal,
                      6_500,
                      { Accept: "application/vnd.github+json" },
                    );
                    if (jobsRes.ok && Array.isArray(jobsRes.data?.jobs)) {
                      jobs = jobsRes.data.jobs;
                    }
                  }
                  const classifiedCi = classifyCiWorkflowRun(latest, jobs);
                  status = classifiedCi.testStatus;
                  details = classifiedCi.details;
                  reason = classifiedCi.reason ?? "";
                  remediation = classifiedCi.remediation ?? "";
                  ciJobs = classifiedCi.jobs;
                  ciUrl = classifiedCi.htmlUrl;
                }
              } catch (err) {
                if (isAbortLikeError(err)) throw err;
                status = "warning";
                reason = `فشل الاتصال بـ GitHub Actions API: ${redactSensitiveText(err instanceof Error ? err.message : "خطأ غير معروف")}.`;
                remediation = "تحقق من اتصال الشبكة أو حجب النطاق.";
              }
              break;
            }
            case "conn_internet": {
              const online = typeof navigator !== "undefined" ? navigator.onLine : true;
              if (!online) {
                status = "failure";
                reason = "المتصفح غير متصل بالإنترنت حالياً (Offline).";
                remediation = "تحقق من اتصال الشبكة لديك.";
              } else {
                details = "المتصفح متصل بالإنترنت بنجاح.";
              }
              break;
            }
            case "conn_supabase_ping": {
              const { error } = await supabase
                .from("tenants")
                .select("id")
                .limit(1)
                .abortSignal(signal);
              if (error) {
                const classified = classifyDatabaseError(error, "tenants");
                status = classified.testStatus === "failure" ? "failure" : "warning";
                reason = classified.reason;
                remediation = classified.remediation;
              } else {
                details = "الاتصال بخدمة Supabase نشط وسليم.";
              }
              break;
            }
            case "conn_service_worker": {
              if (typeof window !== "undefined" && "serviceWorker" in navigator) {
                const reg = await navigator.serviceWorker.getRegistration();
                if (reg) {
                  details = `Service Worker مسجل بنجاح (النطاق: ${reg.scope})`;
                } else {
                  status = "warning";
                  reason = "لا يوجد Service Worker مسجل حالياً.";
                  remediation = "تأكد من تفعيل دعم PWA في بيئة الإنتاج.";
                }
              } else {
                status = "warning";
                reason = "خدمة Service Worker غير مدعومة في هذا المتصفح.";
                remediation = "استخدم متصفحاً حديثاً يدعم Service Workers.";
              }
              break;
            }
            case "conn_offline_first": {
              try {
                window.localStorage.setItem("__health_probe__", "1");
                window.localStorage.removeItem("__health_probe__");
                details = "تخزين LocalStorage متاح ويعمل.";
              } catch {
                status = "warning";
                reason = "التخزين المحلي معطل أو غير متاح في وضع التصفح الخفي.";
                remediation = "اسمح بتخزين البيانات المحلية في إعدادات المتصفح.";
              }
              break;
            }
          }
        }
      } catch (err) {
        if (isAbortLikeError(err) || signal.aborted) {
          return {
            ...item,
            status: "cancelled",
            durationMs: Date.now() - testStart,
            executedAt: new Date().toISOString(),
            reason: "تم إلغاء الفحص من قبل المستخدم.",
          };
        }
        status = "failure";
        reason = redactSensitiveText(
          err instanceof Error ? err.message : "حدث خطأ غير متوقع أثناء تنفيذ الفحص.",
        );
        remediation = "راجع تفاصيل الخطأ وإعدادات الشبكة أو الخادم.";
      }

      return {
        ...item,
        status,
        durationMs: Date.now() - testStart,
        executedAt: new Date().toISOString(),
        details: details || undefined,
        reason: reason || undefined,
        remediation: remediation || undefined,
        ciJobs,
        ciUrl,
      };
    },
    [activeBranchId, activeCompanyId, canView, isSuperOwner, tenantId],
  );

  const runAllTests = useCallback(async () => {
    if (isRunning) return;
    const controller = new AbortController();
    abortControllerRef.current = controller;

    setScanCancelled(false);
    setIsRunning(true);
    setStartTime(new Date().toISOString());
    setEndTime(null);
    setDurationMs(null);

    const startTs = Date.now();
    const initialState: HealthUiTestItem[] = INITIAL_TESTS.map((t) => ({
      ...t,
      status: t.executionMode === "server_or_cli" ? "not_run" : "running",
      ...(t.executionMode === "server_or_cli"
        ? { details: "يتطلب التنفيذ من الخادم أو سطر الأوامر؛ لا يُحسب كناجح داخل المتصفح." }
        : {}),
    }));
    setTests(initialState);

    const scopePromise: Promise<ServerScopeState | null> = verifyScopeFn({
      data: {
        tenantId: tenantId ?? null,
        companyId: activeCompanyId ?? null,
        branchId: activeBranchId ?? null,
      },
    })
      .then((res) => {
        setServerMeta({ systemVersion: res.systemVersion, commitSha: res.commitSha });
        return res;
      })
      .catch(() => null);

    const browserTemplates = INITIAL_TESTS.filter((t) => t.executionMode !== "server_or_cli");
    const workingMap = new Map<string, HealthUiTestItem>(
      initialState.map((item) => [item.id, item]),
    );

    const tasks = browserTemplates.map((template) => async () => {
      const completed = await runSingleCheck(template, controller.signal, scopePromise);
      workingMap.set(template.id, completed);
      setTests(
        INITIAL_TESTS.map(
          (t): HealthUiTestItem => workingMap.get(t.id) ?? { ...t, status: "not_run" },
        ),
      );
      return completed;
    });

    await runWithBoundedConcurrency(tasks, 4, controller.signal);

    // Mark any unexecuted browser checks as cancelled when aborted
    for (const template of browserTemplates) {
      const current = workingMap.get(template.id);
      if (current?.status === "running") {
        workingMap.set(template.id, {
          ...template,
          status: controller.signal.aborted ? "cancelled" : "not_run",
          executedAt: new Date().toISOString(),
          reason: controller.signal.aborted
            ? "تم إلغاء الفحص من قبل المستخدم."
            : "لم يكتمل تنفيذ الفحص.",
        });
      }
    }

    const finalTests: HealthUiTestItem[] = INITIAL_TESTS.map(
      (t): HealthUiTestItem => workingMap.get(t.id) ?? { ...t, status: "not_run" },
    );
    setTests(finalTests);

    const resolvedScope = await scopePromise;
    const totalDuration = Date.now() - startTs;
    setEndTime(new Date().toISOString());
    setDurationMs(totalDuration);

    const auditSaved = await saveAuditLog(
      finalTests,
      totalDuration,
      resolvedScope?.commitSha ?? serverMeta.commitSha,
    );

    const wasCancelled =
      controller.signal.aborted || finalTests.some((test) => test.status === "cancelled");
    if (wasCancelled) {
      toast.info(
        auditSaved
          ? "أُلغي الفحص وحُفظت نتائجه الجزئية في سجل التدقيق."
          : "أُلغي الفحص ولم يُحفظ سجل التدقيق.",
      );
    } else if (auditSaved) {
      toast.success("اكتملت فحوصات المتصفح وحُفظ سجل التدقيق؛ راجع النتائج والتحذيرات.");
    } else {
      toast.warning("اكتملت فحوصات المتصفح، لكن سجل التدقيق لم يُحفظ.");
    }
    setIsRunning(false);
  }, [
    activeBranchId,
    activeCompanyId,
    isRunning,
    runSingleCheck,
    saveAuditLog,
    serverMeta.commitSha,
    tenantId,
    verifyScopeFn,
  ]);

  const stopTests = useCallback(() => {
    abortControllerRef.current?.abort();
    setScanCancelled(true);
    toast.info("جارٍ إيقاف الفحص بأمان بعد إنهاء الاختبار الجاري.");
  }, []);

  const summary = useMemo(() => summarizeHealthTests(tests), [tests]);
  const previousEntry = historyQuery.data?.[0] ?? null;
  const comparison = useMemo(
    () => (summary.completedCount > 0 ? compareHealthScans(tests, previousEntry) : null),
    [previousEntry, summary.completedCount, tests],
  );

  const overallResultText =
    scanCancelled && summary.cancelledCount > 0
      ? "أُلغي الفحص — النتائج غير مكتملة"
      : summary.overallLabel;

  const filteredTests = useMemo(() => {
    if (selectedCategory === "all") return tests;
    if (selectedCategory === "issues") {
      return tests.filter(
        (t) => t.status === "failure" || t.status === "warning" || t.status === "cancelled",
      );
    }
    return tests.filter((t) => t.category === selectedCategory);
  }, [selectedCategory, tests]);

  const exportJsonReport = () => {
    const report = {
      system: "إدارة الوتيري بلس — مركز صحة النظام والتدقيق الشامل",
      createdAt: new Date().toISOString(),
      systemVersion: serverMeta.systemVersion,
      commitSha: serverMeta.commitSha,
      overallResult: overallResultText,
      summary,
      durationMs,
      tests: tests.map((t) => ({
        ...t,
        details: t.details ? redactSensitiveText(t.details) : undefined,
        reason: t.reason ? redactSensitiveText(t.reason) : undefined,
        remediation: t.remediation ? redactSensitiveText(t.remediation) : undefined,
      })),
    };
    const blob = new Blob([JSON.stringify(report, null, 2)], {
      type: "application/json;charset=utf-8;",
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `system-health-report-${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
    toast.success("تم تصدير تقرير الفحص (JSON) بنجاح.");
  };

  const exportHtmlReport = () => {
    const html = buildHealthReportHtml({
      createdAt: new Date().toISOString(),
      systemVersion: serverMeta.systemVersion,
      commitSha: serverMeta.commitSha,
      summary,
      durationMs,
      tests,
    });
    const blob = new Blob([html], { type: "text/html;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `system-health-report-${new Date().toISOString().slice(0, 10)}.html`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
    toast.success("تم تصدير تقرير الفحص القابل للطباعة (HTML) بنجاح.");
  };

  const printReport = () => {
    window.print();
  };

  if (!canView) {
    return (
      <div className="space-y-6" dir="rtl">
        <PageHeader title="مركز صحة النظام والتدقيق الشامل" />
        <Card>
          <CardContent className="p-8 text-center text-destructive">
            عذراً، لا تملك الصلاحية اللازمة للوصول إلى مركز صحة النظام والتدقيق. هذه الصفحة مخصصة
            للمسؤولين والمالك الرئيسي فقط.
          </CardContent>
        </Card>
      </div>
    );
  }

  return (
    <div className="space-y-6 pb-12 print:p-0" dir="rtl">
      <div className="print:hidden">
        <PageHeader
          title="مركز صحة النظام والتدقيق الشامل"
          subtitle="فحص شامل لمكونات النظام، المصادقة، الصلاحيات، قاعدة البيانات، حالة CI، وموارد الاتصال"
          action={
            <div className="flex flex-wrap gap-2">
              {isRunning ? (
                <Button variant="destructive" onClick={stopTests}>
                  <Square className="ml-2 h-4 w-4" /> إيقاف الفحص
                </Button>
              ) : (
                <Button onClick={runAllTests}>
                  <Play className="ml-2 h-4 w-4" /> بدء الفحص الشامل
                </Button>
              )}
              <Button variant="outline" onClick={runAllTests} disabled={isRunning}>
                <RotateCw className={`ml-2 h-4 w-4 ${isRunning ? "animate-spin" : ""}`} /> إعادة
                الفحص
              </Button>
              <Button variant="outline" onClick={exportJsonReport}>
                <Download className="ml-2 h-4 w-4" /> تصدير JSON
              </Button>
              <Button variant="outline" onClick={exportHtmlReport}>
                <FileCode2 className="ml-2 h-4 w-4" /> تصدير HTML
              </Button>
              <Button variant="outline" onClick={printReport}>
                <Printer className="ml-2 h-4 w-4" /> طباعة
              </Button>
            </div>
          }
        />
      </div>

      {/* Progress & Stats Overview */}
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-5">
        <Card className="sm:col-span-2 lg:col-span-1">
          <CardContent className="p-4">
            <div className="text-xs text-muted-foreground">النتيجة الإجمالية</div>
            <div className="mt-1 text-base font-bold text-primary">{overallResultText}</div>
            <div className="mt-1 text-xs text-muted-foreground">
              التقييم المنفّذ: <span className="font-semibold num">{summary.scorePercent}%</span> ·
              التقدم: <span className="font-semibold num">{summary.progressPercent}%</span>
            </div>
            <Progress value={summary.progressPercent} className="mt-3" />
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <span className="text-xs text-muted-foreground">الاختبارات الناجحة</span>
              <CheckCircle2 className="h-4 w-4 text-success" />
            </div>
            <div className="mt-2 text-2xl font-bold text-success num">{summary.successCount}</div>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <span className="text-xs text-muted-foreground">تحتاج مراجعة / تحذير</span>
              <AlertTriangle className="h-4 w-4 text-amber-500" />
            </div>
            <div className="mt-2 text-2xl font-bold text-amber-500 num">{summary.warningCount}</div>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <span className="text-xs text-muted-foreground">فاشلة</span>
              <XCircle className="h-4 w-4 text-destructive" />
            </div>
            <div className="mt-2 text-2xl font-bold text-destructive num">
              {summary.failureCount}
            </div>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <span className="text-xs text-muted-foreground">لم تُنفذ / أُلغيت</span>
              <Clock className="h-4 w-4 text-muted-foreground" />
            </div>
            <div className="mt-2 text-2xl font-bold text-muted-foreground num">
              {summary.notRunCount + summary.cancelledCount}
            </div>
          </CardContent>
        </Card>
      </div>

      {/* Timing & Meta Info */}
      <Card>
        <CardContent className="flex flex-wrap items-center justify-between gap-4 p-4 text-sm">
          <div>
            <b>وقت البدء:</b> {startTime ? new Date(startTime).toLocaleString("ar-EG") : "—"}
          </div>
          <div>
            <b>وقت الانتهاء:</b> {endTime ? new Date(endTime).toLocaleString("ar-EG") : "—"}
          </div>
          <div>
            <b>المدة المستغرقة:</b>{" "}
            {durationMs !== null ? `${(durationMs / 1000).toFixed(2)} ثانية` : "—"}
          </div>
          <div>
            <b>فحوصات المتصفح:</b> <span className="num">{summary.browserTotal}</span> ·{" "}
            <b>خادم/CLI:</b> <span className="num">{summary.total - summary.browserTotal}</span>
          </div>
          <div>
            <b>الإصدار:</b> <span className="num">{serverMeta.systemVersion}</span>
            {serverMeta.commitSha ? ` (${serverMeta.commitSha})` : ""}
          </div>
        </CardContent>
      </Card>

      {/* Comparison vs Last Scan */}
      {comparison && (
        <Card className="border-primary/20 bg-primary/5">
          <CardContent className="flex flex-wrap items-center justify-between gap-3 p-4 text-sm">
            <div className="flex items-center gap-2">
              <ShieldCheck className="h-4 w-4 text-primary" />
              <b>
                مقارنة مع آخر فحص محفوظ ({new Date(comparison.previousDate).toLocaleString("ar-EG")}
                ):
              </b>
              <span>{comparison.summaryText}</span>
            </div>
            <div className="text-xs text-muted-foreground">
              تحسّن: <b className="text-success num">{comparison.improved.length}</b> · تراجع:{" "}
              <b className="text-destructive num">{comparison.regressed.length}</b> · دون تغيير:{" "}
              <b className="num">{comparison.unchangedCount}</b>
            </div>
          </CardContent>
        </Card>
      )}

      {/* Filter Bar */}
      <div className="flex flex-wrap gap-2 print:hidden">
        {(
          [
            ["all", `الكل (${tests.length})`],
            [
              "issues",
              `الملاحظات والإخفاقات (${summary.warningCount + summary.failureCount + summary.cancelledCount})`,
            ],
            ["auth", categoryLabelAr("auth")],
            ["permissions", categoryLabelAr("permissions")],
            ["database", categoryLabelAr("database")],
            ["supabase", categoryLabelAr("supabase")],
            ["ci", categoryLabelAr("ci")],
            ["connectivity", categoryLabelAr("connectivity")],
            ["server_cli", categoryLabelAr("server_cli")],
          ] as Array<[typeof selectedCategory, string]>
        ).map(([key, label]) => (
          <Button
            key={key}
            size="sm"
            variant={selectedCategory === key ? "default" : "outline"}
            onClick={() => setSelectedCategory(key)}
          >
            {label}
          </Button>
        ))}
      </div>

      {/* Test Items List */}
      <div className="space-y-3">
        <h2 className="text-lg font-bold">تفاصيل اختبارات الفحص الشامل</h2>
        <div className="grid gap-3">
          {filteredTests.map((test) => {
            const isExpanded = expandedTestId === test.id;
            const badgeVariant = badgeVariantForStatus(test.status);
            const statusText = statusLabelAr(test.status);

            return (
              <Card key={test.id} className="transition hover:border-primary/40">
                <CardContent className="p-4">
                  <div className="flex flex-wrap items-center justify-between gap-3">
                    <div className="flex items-center gap-3">
                      {test.status === "success" && (
                        <CheckCircle2 className="h-5 w-5 shrink-0 text-success" />
                      )}
                      {test.status === "warning" && (
                        <AlertTriangle className="h-5 w-5 shrink-0 text-amber-500" />
                      )}
                      {test.status === "failure" && (
                        <XCircle className="h-5 w-5 shrink-0 text-destructive" />
                      )}
                      {test.status === "running" && (
                        <RefreshCw className="h-5 w-5 shrink-0 animate-spin text-primary" />
                      )}
                      {test.status === "not_run" &&
                        (test.executionMode === "server_or_cli" ? (
                          <Server className="h-5 w-5 shrink-0 text-muted-foreground" />
                        ) : (
                          <Clock className="h-5 w-5 shrink-0 text-muted-foreground" />
                        ))}
                      {test.status === "cancelled" && (
                        <Square className="h-5 w-5 shrink-0 text-muted-foreground" />
                      )}
                      <div>
                        <div className="flex flex-wrap items-center gap-2 font-bold">
                          <span>{test.name}</span>
                          {test.executionMode === "server_or_cli" && (
                            <Badge variant="outline" className="text-[11px]">
                              خادم / CLI
                            </Badge>
                          )}
                        </div>
                        <div className="text-xs text-muted-foreground">{test.description}</div>
                      </div>
                    </div>
                    <div className="flex items-center gap-3">
                      {test.durationMs !== undefined && (
                        <span className="num text-xs text-muted-foreground">
                          {test.durationMs}ms
                        </span>
                      )}
                      <Badge variant={badgeVariant}>{statusText}</Badge>
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => setExpandedTestId(isExpanded ? null : test.id)}
                        aria-label="عرض التفاصيل"
                      >
                        {isExpanded ? (
                          <ChevronUp className="h-4 w-4" />
                        ) : (
                          <ChevronDown className="h-4 w-4" />
                        )}
                      </Button>
                    </div>
                  </div>

                  {isExpanded && (
                    <div className="mt-4 space-y-2 rounded-lg border-t bg-muted/30 p-3 text-sm">
                      <div>
                        <b>التصنيف:</b> {categoryLabelAr(test.category)}
                      </div>
                      {test.executedAt && (
                        <div>
                          <b>وقت التنفيذ:</b> {new Date(test.executedAt).toLocaleString("ar-EG")}
                        </div>
                      )}
                      {test.details && (
                        <div className="text-success">
                          <b>النتيجة:</b> {test.details}
                        </div>
                      )}
                      {test.reason && (
                        <div className="text-destructive">
                          <b>سبب الملاحظة/الإخفاق:</b> {test.reason}
                        </div>
                      )}
                      {test.remediation && (
                        <div className="text-amber-700 dark:text-amber-400">
                          <b>الإجراء المقترح للمعالجة:</b> {test.remediation}
                        </div>
                      )}
                      {test.ciJobs && test.ciJobs.length > 0 && (
                        <div className="mt-2 space-y-1 border-t pt-2">
                          <div className="text-xs font-semibold">تفاصيل مهام GitHub Actions:</div>
                          <div className="flex flex-wrap gap-2">
                            {test.ciJobs.map((job) => (
                              <Badge
                                key={job.id}
                                variant={badgeVariantForStatus(job.mappedStatus)}
                                className="text-xs"
                              >
                                {job.label}: {statusLabelAr(job.mappedStatus)}
                              </Badge>
                            ))}
                          </div>
                        </div>
                      )}
                      {!test.details && !test.reason && (
                        <div className="text-muted-foreground">
                          لم يتم تشغيل هذا الاختبار بعد أو لم تنتج عنه تفاصيل.
                        </div>
                      )}
                    </div>
                  )}
                </CardContent>
              </Card>
            );
          })}
        </div>
      </div>

      {/* Previous Audit History */}
      <Card className="print:hidden">
        <CardHeader>
          <CardTitle className="flex items-center gap-2 text-base">
            <History className="h-5 w-5 text-primary" /> سجل فحوصات النظام السابقة
          </CardTitle>
        </CardHeader>
        <CardContent>
          {historyQuery.isLoading ? (
            <div className="text-sm text-muted-foreground">جارٍ تحميل السجل...</div>
          ) : historyQuery.isError ? (
            <div role="alert" className="text-sm text-destructive">
              {historyQuery.error instanceof Error
                ? historyQuery.error.message
                : "تعذر تحميل سجل التدقيق."}
            </div>
          ) : !historyQuery.data?.length ? (
            <div className="text-sm text-muted-foreground">
              لا توجد سجلات فحوصات سابقة محفوظة. قم ببدء فحص جديد لتسجيله تلقائياً.
            </div>
          ) : (
            <div className="space-y-2">
              {historyQuery.data.map((row) => (
                <div
                  key={row.id}
                  className="flex flex-wrap items-center justify-between gap-2 rounded-lg border p-3 text-sm"
                >
                  <div className="flex items-center gap-3">
                    <FileText className="h-4 w-4 text-primary" />
                    <span>فحص صحة النظام</span>
                    <span className="num text-xs text-muted-foreground">
                      {new Date(row.created_at).toLocaleString("ar-EG")}
                    </span>
                  </div>
                  <div className="flex items-center gap-3">
                    {row.changes && (
                      <span className="text-xs text-muted-foreground">
                        نجاح: {row.changes.success ?? 0} | تحذير: {row.changes.warning ?? 0} | فشل:{" "}
                        {row.changes.failure ?? 0}
                      </span>
                    )}
                    <Badge variant={badgeVariantForStatus(row.changes?.overallStatus ?? "success")}>
                      {row.changes?.overallLabel ?? "مكتمل"}
                    </Badge>
                  </div>
                </div>
              ))}
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  );
}
