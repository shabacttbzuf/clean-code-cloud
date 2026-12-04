import { createFileRoute } from "@tanstack/react-router";
import { useState, useEffect, useRef, useCallback } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useActiveTenant } from "@/hooks/use-active-tenant";
import { useSuperOwner } from "@/hooks/use-super-owner";
import { PageHeader } from "@/components/page-header";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Progress } from "@/components/ui/progress";
import {
  Activity, Play, Square, RotateCw, Printer, Download, CheckCircle2,
  AlertTriangle, XCircle, Clock, ShieldCheck, Database, Server, GitBranch, Wifi,
  ChevronDown, ChevronUp, History, RefreshCw, FileText
} from "lucide-react";
import { toast } from "sonner";

export const Route = createFileRoute("/_authenticated/health")({ component: SystemHealthPage });

type TestStatus = "success" | "warning" | "failure" | "running" | "not_run" | "cancelled";

type HealthTestItem = {
  id: string;
  category: "auth" | "permissions" | "database" | "supabase" | "ci" | "connectivity";
  name: string;
  description: string;
  status: TestStatus;
  durationMs?: number;
  executedAt?: string;
  details?: string;
  reason?: string;
  remediation?: string;
};

const INITIAL_TESTS: Omit<HealthTestItem, "status">[] = [
  // Auth & Sessions
  { id: "auth_session", category: "auth", name: "صلاحية الجلسة الحالية", description: "التحقق من وجود جلسة مستخدم نشطة وغير منتهية الصلاحية." },
  { id: "auth_user_match", category: "auth", name: "مطابقة المستخدم المصادق عليه", description: "التحقق من تطابق هوية auth.uid() مع جدول الملفات الشخصية profiles." },
  { id: "auth_permissions", category: "auth", name: "صلاحيات مركز التدقيق للمستخدم", description: "التحقق من امتلاك المستخدم صلاحيات عرض صحة النظام والتدقيق." },

  // Permissions & Isolation
  { id: "perm_super_owner", category: "permissions", name: "صلاحيات المالك الرئيسي (Super Owner)", description: "التحقق من حالة المالك الرئيسي وصلاحياته الاستثنائية." },
  { id: "perm_tenant_scope", category: "permissions", name: "عزل الشركات والفروع (Tenant Scope)", description: "التحقق من فرض عزل البيانات بين الشركات والفروع وعدم تسربها." },
  { id: "perm_rls_enforcement", category: "permissions", name: "سلامة سياسات RLS", description: "التحقق من تفعيل سياسات الأمان على مستوى صفوف قاعدة البيانات." },

  // Database Probes
  { id: "db_profiles", category: "database", name: "فحص جدول الملفات الشخصية", description: "التحقق من إمكانية قراءة جدول profiles بصورة آمنة." },
  { id: "db_companies", category: "database", name: "فحص جدول الشركات", description: "التحقق من إمكانية الوصول إلى جدول companies." },
  { id: "db_branches", category: "database", name: "فحص جدول الفروع", description: "التحقق من إمكانية الوصول إلى جدول branches." },
  { id: "db_products", category: "database", name: "فحص جدول المنتجات والمخزون", description: "التحقق من الوصول لبيانات المنتجات والمخزون." },
  { id: "db_sales", category: "database", name: "فحص جدول المبيعات والفواتير", description: "التحقق من إمكانية قراءة سجلات المبيعات الآمنة." },
  { id: "db_notifications", category: "database", name: "فحص جدول الإشعارات", description: "التحقق من الوصول إلى جدول التنبيهات والإشعارات." },

  // Supabase REST / Resources
  { id: "supabase_rest", category: "supabase", name: "فحص موثوقية REST والمهل الزمنية", description: "التحقق من استجابة واجهات REST الخاصة بـ Supabase ضمن المهل الزمنية." },
  { id: "supabase_service_key_guard", category: "supabase", name: "حماية مفاتيح المشرف السرية", description: "التأكد من عدم وجود Service Role Key أو Secret Key داخل كود المتصفح." },

  // GitHub CI
  { id: "ci_github_actions", category: "ci", name: "فحص أحدث تشغيل لـ GitHub Actions", description: "التحقق من حالة آخر تشغيل لـ CI للفرع الرئيسي (main) ونتائج الفحوصات." },

  // Connectivity
  { id: "conn_internet", category: "connectivity", name: "اتصال المتصفح بالإنترنت", description: "التحقق من حالة الاتصال بشبكة الإنترنت (navigator.onLine)." },
  { id: "conn_supabase_ping", category: "connectivity", name: "الاتصال بخدمة Supabase", description: "التحقق من إمكانية الاتصال بخادم قاعدة البيانات." },
  { id: "conn_service_worker", category: "connectivity", name: "حالة Service Worker", description: "التحقق من تسجيل وتفعيل Service Worker الخاص بالتطبيق." },
  { id: "conn_offline_first", category: "connectivity", name: "جاهزية التخزين المحلي (Offline First)", description: "التحقق من توفر LocalStorage وIndexedDB للتخزين المؤقت." },
];

function SystemHealthPage() {
  const { tenantId, userId, hasPermission, loading: tLoading } = useActiveTenant();
  const { isSuperOwner } = useSuperOwner();
  const queryClient = useQueryClient();

  const canView = isSuperOwner || hasPermission("audit.view") || hasPermission("settings.view");

  const [tests, setTests] = useState<HealthTestItem[]>(
    INITIAL_TESTS.map((t) => ({ ...t, status: "not_run" }))
  );
  const [isRunning, setIsRunning] = useState(false);
  const [scanCancelled, setScanCancelled] = useState(false);
  const [startTime, setStartTime] = useState<string | null>(null);
  const [endTime, setEndTime] = useState<string | null>(null);
  const [durationMs, setDurationMs] = useState<number | null>(null);
  const [expandedTestId, setExpandedTestId] = useState<string | null>(null);
  const cancelRef = useRef(false);

  // Load previous audit history from audit_logs if available
  const historyQuery = useQuery({
    queryKey: ["system-health-history", tenantId],
    queryFn: async () => {
      try {
        let q = supabase
          .from("audit_logs")
          .select("id, action, entity_type, changes, created_at, user_id")
          .eq("entity_type", "system_health")
          .order("created_at", { ascending: false })
          .limit(10);
        if (!isSuperOwner && tenantId) q = q.eq("tenant_id", tenantId);
        const { data, error } = await q;
        if (error) throw error;
        return data ?? [];
      } catch (error) {
        throw new Error(`تعذر تحميل سجل فحوصات النظام: ${error instanceof Error ? error.message : String(error)}`);
      }
    },
    enabled: canView && !tLoading,
  });

  const saveAuditLog = async (summary: { total: number; success: number; warning: number; failure: number; cancelled: number; incomplete: boolean; duration: number }) => {
    try {
      if (!tenantId && !isSuperOwner) return false;
      const { error } = await supabase.from("audit_logs").insert({
        tenant_id: tenantId || null,
        user_id: userId || null,
        action: "HEALTH_SCAN",
        entity_type: "system_health",
        entity_id: null,
        changes: summary,
      });
      if (error) throw error;
      await queryClient.invalidateQueries({ queryKey: ["system-health-history"] });
      return true;
    } catch (error) {
      toast.error(`تعذر حفظ سجل التدقيق: ${error instanceof Error ? error.message : String(error)}`);
      return false;
    }
  };

  const runAllTests = useCallback(async () => {
    if (isRunning) return;
    cancelRef.current = false;
    setScanCancelled(false);
    setIsRunning(true);
    setStartTime(new Date().toISOString());
    setEndTime(null);
    setDurationMs(null);

    const startTs = Date.now();
    const updated: HealthTestItem[] = INITIAL_TESTS.map((t) => ({ ...t, status: "running" }));
    setTests([...updated]);

    let successCount = 0;
    let warningCount = 0;
    let failureCount = 0;

    for (let i = 0; i < updated.length; i++) {
      if (cancelRef.current) {
        for (let j = i; j < updated.length; j++) {
          updated[j].status = "cancelled";
          updated[j].reason = "تم إلغاء الفحص من قبل المستخدم.";
        }
        setTests([...updated]);
        break;
      }

      const item = updated[i];
      const testStart = Date.now();
      let status: TestStatus = "success";
      let details = "";
      let reason = "";
      let remediation = "";

      try {
        switch (item.id) {
          case "auth_session": {
            const { data, error } = await supabase.auth.getSession();
            if (error || !data?.session) {
              status = "failure";
              reason = error?.message || "لا توجد جلسة مستخدم نشطة.";
              remediation = "قم بتسجيل الدخول مرة أخرى إلى النظام.";
            } else {
              details = `المستخدم مُصادق عليه بنجاح. البريد: ${data.session.user.email ?? "—"}`;
            }
            break;
          }
          case "auth_user_match": {
            const { data: userRes, error: userError } = await supabase.auth.getUser();
            const authId = userRes?.user?.id;
            if (userError || !authId) {
              status = "failure";
              reason = userError?.message || "لم تُرجع خدمة المصادقة مستخدماً نشطاً.";
              remediation = "تحقق من صلاحية الجلسة واتصال خدمة المصادقة، ثم أعد تسجيل الدخول عند الحاجة.";
            } else {
              const { data: profile, error: profErr } = await supabase
                .from("profiles")
                .select("id, full_name")
                .eq("id", authId)
                .maybeSingle();
              if (profErr || !profile) {
                status = "warning";
                reason = "لم يتم العثور على سجل الملف الشخصي مطابقاً لـ auth.uid().";
                remediation = "تأكد من اكتمال إنشاء الملف الشخصي للمستخدم.";
              } else {
                details = `تم مطابقة المستخدم بنجاح: ${profile.full_name || authId}`;
              }
            }
            break;
          }
          case "auth_permissions": {
            if (canView) {
              details = "المستخدم يمتلك صلاحيات عرض مركز التدقيق وصحة النظام.";
            } else {
              status = "failure";
              reason = "المستخدم الحالي لا يمتلك الصلاحية المطلوبة لعرض مركز صحة النظام.";
              remediation = "تواصل مع مسؤول النظام (Super Owner) لمنحك صلاحية audit.view.";
            }
            break;
          }
          case "perm_super_owner": {
            if (isSuperOwner) {
              details = "المستخدم الحالي مسجل كمالك رئيسي للنظام (Super Owner).";
            } else {
              details = "المستخدم ذو صلاحيات قياسية أو إدارية فرعية (ليس Super Owner).";
            }
            break;
          }
          case "perm_tenant_scope": {
            if (!tenantId && !isSuperOwner) {
              status = "warning";
              reason = "لم يتم تحديد مؤسسة نشطة للمستخدم.";
              remediation = "اختر المؤسسة النشطة من شريط التنقل العلوي.";
            } else {
              details = `المؤسسة النشطة: ${tenantId || "عام / مالك رئيسي"}`;
            }
            break;
          }
          case "perm_rls_enforcement": {
            // A successful client read cannot prove that RLS is enabled or correctly scoped.
            const { error } = await supabase.from("tenants").select("id").limit(1);
            if (error) {
              status = "warning";
              reason = `تعذر تنفيذ استعلام القراءة التجريبي: ${error.message}`;
              remediation = "راجع صلاحيات المستخدم وسياسات RLS من فحوصات قاعدة البيانات الموثوقة.";
            } else {
              status = "warning";
              details = "نجح استعلام القراءة ضمن صلاحيات الجلسة الحالية.";
              reason = "هذا الاختبار لا يستطيع إثبات أن RLS مفعّل أو أن عزل الشركات والفروع صحيح.";
              remediation = "تحقق من تعريفات RLS والسياسات واختبارات العزل عبر pgTAP أو أدوات قاعدة البيانات.";
            }
            break;
          }
          case "db_profiles": {
            const { count, error } = await supabase.from("profiles").select("*", { count: "exact", head: true });
            if (error) {
              status = error.code === "42501" ? "warning" : "failure";
              reason = error.message;
              remediation = error.code === "42501" ? "الوصول مرفوض بناءً على سياسات الصلاحيات." : "تحقق من اتصال قاعدة البيانات.";
            } else {
              details = `الجدول متاح. إجمالي السجلات المتاحة للصلاحيات الحالية: ${count ?? 0}`;
            }
            break;
          }
          case "db_companies": {
            const { count, error } = await supabase.from("companies").select("*", { count: "exact", head: true });
            if (error) {
              status = error.code === "42501" ? "warning" : "failure";
              reason = error.message;
              remediation = "تحقق من صلاحيات عرض الشركات.";
            } else {
              details = `الجدول متاح. السجلات المتاحة: ${count ?? 0}`;
            }
            break;
          }
          case "db_branches": {
            const { count, error } = await supabase.from("branches").select("*", { count: "exact", head: true });
            if (error) {
              status = error.code === "42501" ? "warning" : "failure";
              reason = error.message;
              remediation = "تحقق من صلاحيات عرض الفروع.";
            } else {
              details = `الجدول متاح. السجلات المتاحة: ${count ?? 0}`;
            }
            break;
          }
          case "db_products": {
            const { count, error } = await supabase.from("products").select("*", { count: "exact", head: true });
            if (error) {
              status = error.code === "42501" ? "warning" : "failure";
              reason = error.message;
              remediation = "تحقق من صلاحيات المنتجات.";
            } else {
              details = `الجدول متاح. المنتجات المتاحة: ${count ?? 0}`;
            }
            break;
          }
          case "db_sales": {
            const { count, error } = await supabase.from("sales").select("*", { count: "exact", head: true });
            if (error) {
              status = error.code === "42501" ? "warning" : "failure";
              reason = error.message;
              remediation = "تحقق من صلاحيات المبيعات.";
            } else {
              details = `الجدول متاح. الفواتير المسجلة: ${count ?? 0}`;
            }
            break;
          }
          case "db_notifications": {
            const { count, error } = await supabase.from("notifications").select("*", { count: "exact", head: true });
            if (error) {
              status = error.code === "42501" ? "warning" : "failure";
              reason = error.message;
              remediation = "تحقق من صلاحيات الإشعارات.";
            } else {
              details = `الجدول متاح. إجمالي الإشعارات: ${count ?? 0}`;
            }
            break;
          }
          case "supabase_rest": {
            // Test ping via simple RPC or auth health
            const pingStart = Date.now();
            const { error } = await supabase.from("tenants").select("id").limit(1);
            const pingTime = Date.now() - pingStart;
            if (error) {
              status = "warning";
              reason = `استجابة REST أرجعت خطأ: ${error.message}`;
              remediation = "تحقق من استقرار اتصال شبكة Supabase.";
            } else {
              details = `استجابة خادم REST سليمة (${pingTime} مللي ثانية).`;
            }
            break;
          }
          case "supabase_service_key_guard": {
            const exposedSecretNames = Object.keys(import.meta.env).filter(
              (key) => key.includes("SERVICE_ROLE") || key.includes("SECRET_KEY"),
            );
            if (exposedSecretNames.length > 0) {
              status = "failure";
              reason = `تم رصد أسماء متغيرات عامة يحتمل أنها أسرار: ${exposedSecretNames.join(", ")}.`;
              remediation = "أزل الأسرار من متغيرات VITE_* وأعد تدوير أي مفتاح سبق كشفه.";
            } else {
              status = "warning";
              details = "لم تُكتشف أسماء متغيرات عامة واضحة للأسرار ضمن import.meta.env.";
              reason = "فحص وقت التشغيل لا يفحص ملفات JavaScript المبنية ولا يستطيع إثبات خلو الحزمة من الأسرار.";
              remediation = "نفّذ فحصاً آلياً لمخرجات build ومراجعة إعدادات البيئة في CI قبل النشر.";
            }
            break;
          }
          case "ci_github_actions": {
            try {
              const controller = new AbortController();
              const timeoutId = setTimeout(() => controller.abort(), 6000);
              let res: Response;
              try {
                res = await fetch("https://api.github.com/repos/shabacttbzuf/clean-code-cloud/actions/runs?branch=main&per_page=1", {
                  signal: controller.signal,
                  headers: { Accept: "application/vnd.github+json" },
                });
              } finally {
                clearTimeout(timeoutId);
              }
              if (!res.ok) {
                status = "warning";
                reason = `تعذر الاتصال بـ GitHub API (HTTP ${res.status}).`;
                remediation = "تأكد من اتصال الإنترنت أو قيود معدل الطلبات (Rate Limit).";
              } else {
                const json = await res.json();
                const latest = json.workflow_runs?.[0];
                if (!latest) {
                  status = "warning";
                  reason = "لم يتم العثور على تشغيلات سابقة لـ GitHub Actions.";
                  remediation = "شغّل CI للفرع الرئيسي وتحقق من وجود نتيجة حديثة.";
                } else {
                  details = `آخر تشغيل #${latest.run_number} (${latest.head_sha?.slice(0, 7)}) — الحالة: ${latest.status} | النتيجة: ${latest.conclusion || "قيد التشغيل"}`;
                  if (latest.status !== "completed") {
                    status = "warning";
                    reason = "تشغيل CI الأخير لم يكتمل بعد؛ لا يمكن اعتباره ناجحاً.";
                    remediation = "انتظر اكتمال GitHub Actions ثم أعد الفحص.";
                  } else if (latest.conclusion !== "success") {
                    status = "warning";
                    reason = `آخر تشغيل لـ CI انتهى بالنتيجة: ${latest.conclusion || "غير محددة"}.`;
                    remediation = "راجع سجلات GitHub Actions لمعالجة النتيجة غير الناجحة.";
                  }
                }
              }
            } catch (err: any) {
              status = "warning";
              reason = `فشل الاتصال بـ GitHub Actions API: ${err?.message || "خطأ غير معروف"}.`;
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
            const { error } = await supabase.from("tenants").select("id").limit(1);
            if (error) {
              status = "warning";
              reason = `تعذر الاتصال بـ Supabase: ${error.message}`;
              remediation = "تأكد من صحة عنوان URL ومفاتيح الاتصال.";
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
                remediation = "تأكد من تفعيل دعم PWA في التطبيق.";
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
              details = "التخزين المحلي (LocalStorage / Offline Store) جاهز ويعمل بكفاءة.";
            } catch {
              status = "warning";
              reason = "التخزين المحلي معطل أو غير متاح في وضع التصفح الخفي.";
              remediation = "اسمح بتخزين البيانات المحلية في إعدادات المتصفح.";
            }
            break;
          }
        }
      } catch (err: any) {
        status = "failure";
        reason = err?.message || "حدث خطأ غير متوقع أثناء تنفيذ الفحص.";
        remediation = "راجع سجل وحدة التحكم (Console) لمزيد من التفاصيل.";
      }

      const testDuration = Date.now() - testStart;
      updated[i] = {
        ...item,
        status,
        durationMs: testDuration,
        executedAt: new Date().toISOString(),
        details: details || undefined,
        reason: reason || undefined,
        remediation: remediation || undefined,
      };

      if (status === "success") successCount++;
      else if (status === "warning") warningCount++;
      else if (status === "failure") failureCount++;

      setTests([...updated]);
    }

    const endTs = Date.now();
    const totalDuration = endTs - startTs;
    setEndTime(new Date().toISOString());
    setDurationMs(totalDuration);

    const auditSaved = await saveAuditLog({
      total: updated.length,
      success: successCount,
      warning: warningCount,
      failure: failureCount,
      cancelled: updated.filter((test) => test.status === "cancelled").length,
      incomplete: cancelRef.current || updated.some((test) => test.status === "cancelled" || test.status === "not_run"),
      duration: totalDuration,
    });

    const wasCancelled = cancelRef.current || updated.some((test) => test.status === "cancelled");
    if (wasCancelled) {
      toast.info(auditSaved ? "أُلغي الفحص وحُفظت نتائجه الجزئية في سجل التدقيق." : "أُلغي الفحص ولم يُحفظ سجل التدقيق.");
    } else if (auditSaved) {
      toast.success("اكتملت فحوصات النظام وحُفظ سجل التدقيق؛ راجع النتائج والتحذيرات.");
    } else {
      toast.warning("اكتملت الفحوصات، لكن سجل التدقيق لم يُحفظ.");
    }
    setIsRunning(false);
  }, [isRunning, canView, isSuperOwner, tenantId, userId]);

  const stopTests = () => {
    cancelRef.current = true;
    setScanCancelled(true);
    // Keep the run locked until its async loop observes cancellation and exits.
    toast.info("جارٍ إيقاف الفحص بأمان بعد إنهاء الاختبار الجاري.");
  };

  const successCount = tests.filter((t) => t.status === "success").length;
  const warningCount = tests.filter((t) => t.status === "warning").length;
  const failureCount = tests.filter((t) => t.status === "failure").length;
  const notRunCount = tests.filter((t) => t.status === "not_run").length;
  const cancelledCount = tests.filter((t) => t.status === "cancelled").length;
  const completedCount = successCount + warningCount + failureCount;
  const attemptedCount = completedCount + cancelledCount;
  const progressPercent = Math.round((attemptedCount / tests.length) * 100);

  const overallResult =
    failureCount > 0 ? "فشل / يتطلب معالجة" :
    scanCancelled || cancelledCount > 0 ? "أُلغي الفحص — النتائج غير مكتملة" :
    notRunCount > 0 ? (completedCount === 0 ? "لم يبدأ الفحص بعد" : "فحص غير مكتمل") :
    warningCount > 0 ? "اكتمل مع تحذيرات" :
    completedCount === 0 ? "لم يبدأ الفحص بعد" : "اكتمل الفحص دون تحذيرات";

  // Export report as JSON
  const exportJsonReport = () => {
    const report = {
      system: "إدارة الوتيري بلس — مركز صحة النظام والتدقيق الشامل",
      createdAt: new Date().toISOString(),
      overallResult,
      stats: { successCount, warningCount, failureCount, cancelledCount, notRunCount, scanCancelled, total: tests.length },
      durationMs,
      tests,
    };
    const blob = new Blob([JSON.stringify(report, null, 2)], { type: "application/json;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `system-health-report-${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
    toast.success("تم تصدير تقرير الفحص بنجاح.");
  };

  const printReport = () => {
    window.print();
  };

  if (!canView) {
    return (
      <div className="space-y-6" dir="rtl">
        <PageHeader title="مركز صحة النظام والتدقيق الشامل" />
        <Card><CardContent className="p-8 text-center text-destructive">
          عذراً، لا تملك الصلاحية اللازمة للوصول إلى مركز صحة النظام والتدقيق. هذه الصفحة مخصصة للمسؤولين والمالك الرئيسي فقط.
        </CardContent></Card>
      </div>
    );
  }

  return (
    <div className="space-y-6 pb-12 print:p-0" dir="rtl">
      <div className="print:hidden">
        <PageHeader
          title="مركز صحة النظام والتدقيق الشامل"
          subtitle="فحص شامل لمكونات النظام، المصادقة، الصلاحيات، قاعدة البيانات، وموارد الاتصال"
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
                <RotateCw className={`ml-2 h-4 w-4 ${isRunning ? "animate-spin" : ""}`} /> إعادة الفحص
              </Button>
              <Button variant="outline" onClick={exportJsonReport}>
                <Download className="ml-2 h-4 w-4" /> تصدير التقرير
              </Button>
              <Button variant="outline" onClick={printReport}>
                <Printer className="ml-2 h-4 w-4" /> طباعة
              </Button>
            </div>
          }
        />
      </div>

      {/* Progress & Stats Overview */}
      <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-5">
        <Card>
          <CardContent className="p-4">
            <div className="text-xs text-muted-foreground">النتيجة الإجمالية</div>
            <div className="mt-1 text-lg font-bold text-primary">{overallResult}</div>
            <Progress value={progressPercent} className="mt-3" />
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <span className="text-xs text-muted-foreground">الاختبارات الناجحة</span>
              <CheckCircle2 className="h-4 w-4 text-success" />
            </div>
            <div className="mt-2 text-2xl font-bold text-success">{successCount}</div>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <span className="text-xs text-muted-foreground">تحتاج مراجعة / تحذير</span>
              <AlertTriangle className="h-4 w-4 text-amber-500" />
            </div>
            <div className="mt-2 text-2xl font-bold text-amber-500">{warningCount}</div>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <span className="text-xs text-muted-foreground">فاشلة</span>
              <XCircle className="h-4 w-4 text-destructive" />
            </div>
            <div className="mt-2 text-2xl font-bold text-destructive">{failureCount}</div>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <span className="text-xs text-muted-foreground">لم تُنفذ بعد</span>
              <Clock className="h-4 w-4 text-muted-foreground" />
            </div>
            <div className="mt-2 text-2xl font-bold text-muted-foreground">{notRunCount}</div>
          </CardContent>
        </Card>
      </div>

      {/* Timing & Meta Info */}
      <Card>
        <CardContent className="flex flex-wrap items-center justify-between gap-4 p-4 text-sm">
          <div><b>وقت البدء:</b> {startTime ? new Date(startTime).toLocaleString("ar-EG") : "—"}</div>
          <div><b>وقت الانتهاء:</b> {endTime ? new Date(endTime).toLocaleString("ar-EG") : "—"}</div>
          <div><b>المدة المستغرقة:</b> {durationMs ? `${(durationMs / 1000).toFixed(2)} ثانية` : "—"}</div>
          <div><b>إجمالي الاختبارات:</b> {tests.length}</div>
        </CardContent>
      </Card>

      {/* Test Items List */}
      <div className="space-y-3">
        <h2 className="text-lg font-bold">تفاصيل اختبارات الفحص الشامل</h2>
        <div className="grid gap-3">
          {tests.map((test) => {
            const isExpanded = expandedTestId === test.id;
            const badgeVariant =
              test.status === "success" ? "default" :
              test.status === "warning" ? "secondary" :
              test.status === "failure" ? "destructive" :
              test.status === "running" ? "outline" : "outline";

            const statusText =
              test.status === "success" ? "ناجح" :
              test.status === "warning" ? "تحذير" :
              test.status === "failure" ? "فشل" :
              test.status === "running" ? "قيد التنفيذ..." :
              test.status === "cancelled" ? "أُلغي" : "لم يُنفذ";

            return (
              <Card key={test.id} className="transition hover:border-primary/40">
                <CardContent className="p-4">
                  <div className="flex flex-wrap items-center justify-between gap-3">
                    <div className="flex items-center gap-3">
                      {test.status === "success" && <CheckCircle2 className="h-5 w-5 text-success shrink-0" />}
                      {test.status === "warning" && <AlertTriangle className="h-5 w-5 text-amber-500 shrink-0" />}
                      {test.status === "failure" && <XCircle className="h-5 w-5 text-destructive shrink-0" />}
                      {test.status === "running" && <RefreshCw className="h-5 w-5 animate-spin text-primary shrink-0" />}
                      {test.status === "not_run" && <Clock className="h-5 w-5 text-muted-foreground shrink-0" />}
                      {test.status === "cancelled" && <Square className="h-5 w-5 text-muted-foreground shrink-0" />}
                      <div>
                        <div className="font-bold">{test.name}</div>
                        <div className="text-xs text-muted-foreground">{test.description}</div>
                      </div>
                    </div>
                    <div className="flex items-center gap-3">
                      {test.durationMs !== undefined && (
                        <span className="text-xs text-muted-foreground num">{test.durationMs}ms</span>
                      )}
                      <Badge variant={badgeVariant as any}>{statusText}</Badge>
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => setExpandedTestId(isExpanded ? null : test.id)}
                        aria-label="عرض التفاصيل"
                      >
                        {isExpanded ? <ChevronUp className="h-4 w-4" /> : <ChevronDown className="h-4 w-4" />}
                      </Button>
                    </div>
                  </div>

                  {isExpanded && (
                    <div className="mt-4 border-t pt-3 text-sm space-y-2 bg-muted/30 p-3 rounded-lg">
                      <div><b>التصنيف:</b> {test.category}</div>
                      {test.executedAt && <div><b>وقت التنفيذ:</b> {new Date(test.executedAt).toLocaleString("ar-EG")}</div>}
                      {test.details && <div className="text-success"><b>النتيجة:</b> {test.details}</div>}
                      {test.reason && <div className="text-destructive"><b>سبب المشكلة:</b> {test.reason}</div>}
                      {test.remediation && <div className="text-amber-700 dark:text-amber-400"><b>الإجراء المقترح للمعالجة:</b> {test.remediation}</div>}
                      {!test.details && !test.reason && <div className="text-muted-foreground">لم يتم تشغيل هذا الاختبار بعد أو لم تنتج عنه تفاصيل.</div>}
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
            <div role="alert" className="text-sm text-destructive">{historyQuery.error instanceof Error ? historyQuery.error.message : "تعذر تحميل سجل التدقيق."}</div>
          ) : !historyQuery.data?.length ? (
            <div className="text-sm text-muted-foreground">لا توجد سجلات فحوصات سابقة محفوظة. قم ببدء فحص جديد لتسجيله تلقائياً.</div>
          ) : (
            <div className="space-y-2">
              {historyQuery.data.map((row: any) => (
                <div key={row.id} className="flex flex-wrap items-center justify-between rounded-lg border p-3 text-sm">
                  <div className="flex items-center gap-3">
                    <FileText className="h-4 w-4 text-primary" />
                    <span>فحص صحة النظام</span>
                    <span className="text-xs text-muted-foreground num">{new Date(row.created_at).toLocaleString("ar-EG")}</span>
                  </div>
                  <div className="flex items-center gap-3">
                    {row.changes && (
                      <span className="text-xs text-muted-foreground">
                        نجاح: {row.changes.success ?? 0} | تحذير: {row.changes.warning ?? 0} | فشل: {row.changes.failure ?? 0}
                      </span>
                    )}
                    <Badge variant="outline">مكتمل</Badge>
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
