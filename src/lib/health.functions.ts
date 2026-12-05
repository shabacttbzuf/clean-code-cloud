import { createServerFn } from "@tanstack/react-start";
import type { SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";
import type { Database, Json } from "@/integrations/supabase/types";
import {
  canAccessHistoryEntry,
  redactSensitiveText,
  type ActorHealthScope,
  type HealthHistoryEntry,
  type HealthHistoryScope,
  type HealthTestStatus,
} from "./system-health";

const SYSTEM_VERSION = "1.0.0";

const scopeSchema = z.object({
  tenantId: z.string().uuid().nullable().optional(),
  companyId: z.string().uuid().nullable().optional(),
  branchId: z.string().uuid().nullable().optional(),
});

const testStatusSchema = z.enum([
  "success",
  "warning",
  "failure",
  "running",
  "not_run",
  "cancelled",
]);

const recordHealthInputSchema = scopeSchema.extend({
  total: z.number().int().min(0).max(200),
  success: z.number().int().min(0).max(200),
  warning: z.number().int().min(0).max(200),
  failure: z.number().int().min(0).max(200),
  notRun: z.number().int().min(0).max(200),
  cancelled: z.number().int().min(0).max(200),
  duration: z.number().min(0).max(3_600_000),
  overallStatus: testStatusSchema,
  overallLabel: z.string().max(240),
  commitSha: z.string().max(64).nullable().optional(),
  tests: z
    .array(
      z.object({
        id: z.string().max(80),
        name: z.string().max(180),
        status: testStatusSchema,
      }),
    )
    .max(100),
});

export function resolveServerCommitSha(): string | null {
  const raw =
    process.env.VERCEL_GIT_COMMIT_SHA ||
    process.env.COMMIT_REF ||
    process.env.GITHUB_SHA ||
    process.env.VITE_COMMIT_SHA ||
    "";
  const trimmed = raw.trim();
  return trimmed ? trimmed.slice(0, 7) : null;
}

async function assertHealthAuditAccess(
  supabase: SupabaseClient<Database>,
  userId: string,
  scopeInput: { tenantId?: string | null; companyId?: string | null; branchId?: string | null },
): Promise<ActorHealthScope> {
  const { data: isSuperOwner, error: ownerErr } = await supabase.rpc("is_super_owner", {
    _user_id: userId,
  });
  if (ownerErr) throw new Error(redactSensitiveText(ownerErr.message));

  if (isSuperOwner === true) {
    return {
      isSuperOwner: true,
      isTenantWide: true,
      hasCompanyWideAdmin: true,
      allowedCompanyIds: [],
      allowedBranchIds: [],
    };
  }

  const tenantId = scopeInput.tenantId ?? null;
  if (!tenantId) {
    throw new Error("غير مصرح: يجب تحديد المؤسسة النشطة للوصول إلى مركز صحة النظام.");
  }

  const [{ data: canAudit, error: auditErr }, { data: canSettings, error: settingsErr }] =
    await Promise.all([
      supabase.rpc("has_permission", {
        _user_id: userId,
        _tenant_id: tenantId,
        _permission_key: "audit.view",
      }),
      supabase.rpc("has_permission", {
        _user_id: userId,
        _tenant_id: tenantId,
        _permission_key: "settings.view",
      }),
    ]);

  if (auditErr) throw new Error(redactSensitiveText(auditErr.message));
  if (settingsErr) throw new Error(redactSensitiveText(settingsErr.message));
  if (canAudit !== true && canSettings !== true) {
    throw new Error(
      "غير مصرح: الوصول إلى مركز صحة النظام والتدقيق يتطلب صلاحية audit.view أو المالك الرئيسي.",
    );
  }

  const { data: roles, error: rolesErr } = await supabase
    .from("user_roles")
    .select("role, company_id, branch_id")
    .eq("user_id", userId)
    .eq("tenant_id", tenantId);
  if (rolesErr) throw new Error(redactSensitiveText(rolesErr.message));

  const actorRoles = roles ?? [];
  if (actorRoles.length === 0) {
    throw new Error("غير مصرح: لا تملك عضوية نشطة في المؤسسة المحددة.");
  }

  const isTenantWide = actorRoles.some((r) => r.company_id === null && r.branch_id === null);
  const allowedCompanyIds = Array.from(
    new Set(actorRoles.map((r) => r.company_id).filter((id): id is string => !!id)),
  );
  const allowedBranchIds = Array.from(
    new Set(actorRoles.map((r) => r.branch_id).filter((id): id is string => !!id)),
  );
  const hasCompanyWideAdmin = actorRoles.some(
    (r) =>
      r.company_id !== null && r.branch_id === null && (r.role === "owner" || r.role === "manager"),
  );

  if (
    !isTenantWide &&
    scopeInput.companyId &&
    allowedCompanyIds.length > 0 &&
    !allowedCompanyIds.includes(scopeInput.companyId)
  ) {
    throw new Error("غير مصرح: الشركة المطلوبة خارج نطاق صلاحياتك.");
  }

  if (
    !isTenantWide &&
    !hasCompanyWideAdmin &&
    scopeInput.branchId &&
    allowedBranchIds.length > 0 &&
    !allowedBranchIds.includes(scopeInput.branchId)
  ) {
    throw new Error("غير مصرح: الفرع المطلوب خارج نطاق صلاحياتك.");
  }

  return {
    isSuperOwner: false,
    isTenantWide,
    hasCompanyWideAdmin,
    allowedCompanyIds,
    allowedBranchIds,
  };
}

export const verifyHealthAuditScope = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((data) => scopeSchema.parse(data))
  .handler(async ({ data, context }) => {
    const actorScope = await assertHealthAuditAccess(context.supabase, context.userId, data);

    const hasUrl = Boolean(process.env.SUPABASE_URL || process.env.VITE_SUPABASE_URL);
    const hasPublishable = Boolean(
      process.env.SUPABASE_PUBLISHABLE_KEY || process.env.VITE_SUPABASE_PUBLISHABLE_KEY,
    );
    const hasServiceSecret = Boolean(
      process.env.SUPABASE_SERVICE_ROLE_KEY || process.env.SUPABASE_SECRET_KEY,
    );
    const leakedViteSecrets = Object.keys(process.env).filter(
      (k) =>
        k.startsWith("VITE_") &&
        (k.includes("SERVICE_ROLE") || k.includes("SECRET_KEY") || k.includes("ADMIN")),
    );

    const serverIssues: string[] = [];
    if (!hasUrl) serverIssues.push("متغير SUPABASE_URL غير مضبوط على الخادم");
    if (!hasPublishable) serverIssues.push("المفتاح العام لـ Supabase غير مضبوط على الخادم");
    if (!hasServiceSecret)
      serverIssues.push("مفتاح الخدمة الإداري (Service/Secret Key) غير متوفر على الخادم");
    if (leakedViteSecrets.length > 0) {
      serverIssues.push(`أسماء متغيرات بيئة عامة قد تكشف أسراراً: ${leakedViteSecrets.join(", ")}`);
    }

    return {
      authorized: true,
      userId: context.userId,
      isSuperOwner: actorScope.isSuperOwner,
      scope: actorScope,
      serverEnvOk: serverIssues.length === 0,
      serverIssues,
      systemVersion: SYSTEM_VERSION,
      commitSha: resolveServerCommitSha(),
    };
  });

export const getHealthScanHistory = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((data) => scopeSchema.parse(data))
  .handler(async ({ data, context }): Promise<HealthHistoryEntry[]> => {
    const actorScope = await assertHealthAuditAccess(context.supabase, context.userId, data);
    const { supabaseAdmin } = await import("@/integrations/supabase/client.server");

    let query = supabaseAdmin
      .from("audit_logs")
      .select("id, action, entity_type, changes, created_at, user_id, tenant_id")
      .eq("entity_type", "system_health")
      .order("created_at", { ascending: false })
      .limit(30);

    const requestedTenantId = data.tenantId ?? null;
    if (!actorScope.isSuperOwner) {
      query = query.eq("tenant_id", requestedTenantId!);
    } else if (requestedTenantId) {
      query = query.eq("tenant_id", requestedTenantId);
    }

    const { data: rows, error } = await query;
    if (error) {
      throw new Error(`تعذر تحميل سجل الفحوصات: ${redactSensitiveText(error.message)}`);
    }

    const parsed: HealthHistoryEntry[] = [];
    for (const row of rows ?? []) {
      const rawChanges =
        row.changes && typeof row.changes === "object" && !Array.isArray(row.changes)
          ? (row.changes as Record<string, unknown>)
          : null;
      const rawScope =
        rawChanges?.scope &&
        typeof rawChanges.scope === "object" &&
        !Array.isArray(rawChanges.scope)
          ? (rawChanges.scope as Record<string, unknown>)
          : null;
      const entryScope: HealthHistoryScope | null = rawScope
        ? {
            tenantId: typeof rawScope.tenantId === "string" ? rawScope.tenantId : null,
            companyId: typeof rawScope.companyId === "string" ? rawScope.companyId : null,
            branchId: typeof rawScope.branchId === "string" ? rawScope.branchId : null,
          }
        : null;

      if (
        !canAccessHistoryEntry(
          actorScope,
          context.userId,
          { user_id: row.user_id, tenant_id: row.tenant_id, scope: entryScope },
          requestedTenantId,
        )
      ) {
        continue;
      }

      if (
        !actorScope.isSuperOwner &&
        data.companyId &&
        entryScope?.companyId &&
        entryScope.companyId !== data.companyId
      ) {
        continue;
      }

      if (
        !actorScope.isSuperOwner &&
        data.branchId &&
        entryScope?.branchId &&
        entryScope.branchId !== data.branchId
      ) {
        continue;
      }

      const rawTests = Array.isArray(rawChanges?.tests) ? rawChanges.tests : undefined;
      const sanitizedTests = rawTests
        ? rawTests
            .filter((t): t is Record<string, unknown> => !!t && typeof t === "object")
            .slice(0, 100)
            .map((t) => ({
              id: redactSensitiveText(String(t.id ?? "")),
              name: redactSensitiveText(String(t.name ?? "")),
              status: (typeof t.status === "string" ? t.status : "not_run") as HealthTestStatus,
            }))
        : undefined;

      parsed.push({
        id: row.id,
        created_at: row.created_at,
        user_id: row.user_id,
        tenant_id: row.tenant_id,
        action: row.action,
        changes: rawChanges
          ? {
              total: Number(rawChanges.total ?? 0),
              success: Number(rawChanges.success ?? 0),
              warning: Number(rawChanges.warning ?? 0),
              failure: Number(rawChanges.failure ?? 0),
              notRun: rawChanges.notRun !== undefined ? Number(rawChanges.notRun) : undefined,
              cancelled:
                rawChanges.cancelled !== undefined ? Number(rawChanges.cancelled) : undefined,
              duration: Number(rawChanges.duration ?? 0),
              overallStatus:
                typeof rawChanges.overallStatus === "string"
                  ? (rawChanges.overallStatus as HealthTestStatus)
                  : undefined,
              overallLabel:
                typeof rawChanges.overallLabel === "string"
                  ? redactSensitiveText(rawChanges.overallLabel)
                  : undefined,
              systemVersion:
                typeof rawChanges.systemVersion === "string"
                  ? redactSensitiveText(rawChanges.systemVersion)
                  : null,
              commitSha:
                typeof rawChanges.commitSha === "string"
                  ? redactSensitiveText(rawChanges.commitSha)
                  : null,
              scope: entryScope ?? undefined,
              tests: sanitizedTests,
            }
          : null,
      });
      if (parsed.length >= 10) break;
    }

    return parsed;
  });

export const recordHealthScanResult = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((data) => recordHealthInputSchema.parse(data))
  .handler(async ({ data, context }) => {
    await assertHealthAuditAccess(context.supabase, context.userId, data);
    const { supabaseAdmin } = await import("@/integrations/supabase/client.server");

    const sanitizedPayload: Json = {
      total: data.total,
      success: data.success,
      warning: data.warning,
      failure: data.failure,
      notRun: data.notRun,
      cancelled: data.cancelled,
      duration: Math.round(data.duration),
      overallStatus: data.overallStatus,
      overallLabel: redactSensitiveText(data.overallLabel),
      systemVersion: SYSTEM_VERSION,
      commitSha: data.commitSha ? redactSensitiveText(data.commitSha) : resolveServerCommitSha(),
      scope: {
        tenantId: data.tenantId ?? null,
        companyId: data.companyId ?? null,
        branchId: data.branchId ?? null,
      },
      tests: data.tests.map((t) => ({
        id: redactSensitiveText(t.id),
        name: redactSensitiveText(t.name),
        status: t.status,
      })),
    };

    const { data: inserted, error } = await supabaseAdmin
      .from("audit_logs")
      .insert({
        tenant_id: data.tenantId ?? null,
        user_id: context.userId,
        action: "HEALTH_SCAN",
        entity_type: "system_health",
        entity_id: null,
        changes: sanitizedPayload,
      })
      .select("id, created_at")
      .single();

    if (error) {
      throw new Error(`تعذر حفظ سجل التدقيق: ${redactSensitiveText(error.message)}`);
    }

    return {
      ok: true,
      id: inserted.id,
      createdAt: inserted.created_at,
    };
  });
