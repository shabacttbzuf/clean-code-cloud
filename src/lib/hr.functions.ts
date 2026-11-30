import { createServerFn } from "@tanstack/react-start";
import { z } from "zod";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";

async function assertPermission(supabase: any, userId: string, tenantId: string, permissionKey: string) {
  const { data, error } = await supabase.rpc("has_permission", {
    _user_id: userId,
    _tenant_id: tenantId,
    _permission_key: permissionKey,
  });
  if (error) throw new Error(error.message);
  if (data !== true) throw new Error(`غير مصرح: الصلاحية المطلوبة ${permissionKey}.`);
}

/** Compute + create a payroll run for a given month/year (+optional branch). */
export const runMonthlyPayroll = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((data) =>
    z
      .object({
        tenant_id: z.string().uuid(),
        branch_id: z.string().uuid().nullable().optional(),
        month: z.number().int().min(1).max(12),
        year: z.number().int().min(2020).max(2100),
      })
      .parse(data),
  )
  .handler(async ({ data, context }) => {
    await assertPermission(context.supabase, context.userId, data.tenant_id, "payroll.run");
    const supabase = context.supabase;

    // Enforce the actual tenant/company/branch membership, not just the
    // branch_id field. Company-wide runs are permitted only for a matching
    // company membership; underlying HR reads remain protected by company RLS.
    const { data: actorMemberships, error: membershipError } = await supabase
      .from("user_roles")
      .select("branch_id, company_id, role")
      .eq("user_id", context.userId)
      .eq("tenant_id", data.tenant_id);
    if (membershipError) throw new Error(membershipError.message);
    const memberships = (actorMemberships ?? []) as Array<{
      branch_id: string | null;
      company_id: string | null;
      role: string;
    }>;
    const { data: isSuperOwner, error: superOwnerError } = await supabase.rpc("is_super_owner", {
      _user_id: context.userId,
    });
    if (superOwnerError) throw new Error(superOwnerError.message);

    if (isSuperOwner !== true) {
      const isTenantOwner = memberships.some(
        (membership) =>
          membership.role === "owner" &&
          membership.company_id === null &&
          membership.branch_id === null,
      );

      const { data: actorProfile, error: profileError } = await supabase
        .from("profiles")
        .select("company_id")
        .eq("id", context.userId)
        .eq("tenant_id", data.tenant_id)
        .maybeSingle();
      if (profileError) throw new Error(profileError.message);

      // A company-wide run (branch_id = null) is valid for a company-scoped
      // member only when the profile and membership identify the same company.
      // Employee, attendance, bonus and deduction reads remain RLS-scoped.
      const hasCompanyWideMembership =
        actorProfile?.company_id !== null &&
        actorProfile?.company_id !== undefined &&
        memberships.some(
          (membership) =>
            membership.branch_id === null &&
            membership.company_id === actorProfile.company_id,
        );

      if (!data.branch_id) {
        if (!isTenantOwner && !hasCompanyWideMembership) {
          throw new Error("لا يمكن تشغيل رواتب دون فرع خارج نطاق الشركة المصرح بها.");
        }
      } else {
        const { data: requestedBranch, error: branchError } = await supabase
          .from("branches")
          .select("id, company_id, is_active")
          .eq("id", data.branch_id)
          .eq("tenant_id", data.tenant_id)
          .maybeSingle();
        if (branchError) throw new Error(branchError.message);
        if (!requestedBranch || requestedBranch.is_active !== true) {
          throw new Error("الفرع المطلوب غير موجود أو غير نشط ضمن المؤسسة.");
        }

        const hasBranchMembership = memberships.some(
          (membership) =>
            membership.branch_id === data.branch_id &&
            (membership.company_id === null || membership.company_id === requestedBranch.company_id),
        );
        const hasCompanyMembership =
          requestedBranch.company_id !== null &&
          memberships.some(
            (membership) =>
              membership.branch_id === null &&
              membership.company_id === requestedBranch.company_id,
          );

        if (!isTenantOwner && !hasBranchMembership && !hasCompanyMembership) {
          throw new Error("لا يمكن تشغيل الرواتب خارج نطاق الشركة أو الفرع المصرح به.");
        }
      }
    }

    const { data: payrollResult, error: payrollError } = await (supabase.rpc as any)("create_payroll_run_atomic", {
      _tenant_id: data.tenant_id,
      _branch_id: data.branch_id ?? null,
      _period_month: data.month,
      _period_year: data.year,
    });
    if (payrollError) throw new Error(payrollError.message);
    if (!payrollResult || typeof payrollResult.run_id !== "string") {
      throw new Error("تعذر إنشاء دورة الرواتب بصورة ذرية.");
    }
    return {
      run_id: payrollResult.run_id,
      employees_count: Number(payrollResult.employees_count ?? 0),
    };
  });

export const approvePayroll = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((data) => z.object({ id: z.string().uuid(), tenant_id: z.string().uuid() }).parse(data))
  .handler(async ({ data, context }) => {
    await assertPermission(context.supabase, context.userId, data.tenant_id, "payroll.approve");
    const { data: updated, error } = await context.supabase
      .from("payroll_runs")
      .update({
        status: "approved",
        approved_by: context.userId,
        approved_at: new Date().toISOString(),
      })
      .eq("id", data.id)
      .eq("tenant_id", data.tenant_id)
      .eq("status", "draft")
      .select("id")
      .maybeSingle();
    if (error) throw new Error(error.message);
    if (!updated) throw new Error("لا يمكن اعتماد دورة الرواتب: يجب أن تكون في حالة مسودة.");
    return { ok: true };
  });

export const markPayrollPaid = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((data) => z.object({ id: z.string().uuid(), tenant_id: z.string().uuid() }).parse(data))
  .handler(async ({ data, context }) => {
    await assertPermission(context.supabase, context.userId, data.tenant_id, "payroll.approve");
    const { data: updated, error } = await context.supabase
      .from("payroll_runs")
      .update({ status: "paid", paid_at: new Date().toISOString() })
      .eq("id", data.id)
      .eq("tenant_id", data.tenant_id)
      .eq("status", "approved")
      .select("id")
      .maybeSingle();
    if (error) throw new Error(error.message);
    if (!updated) throw new Error("لا يمكن صرف دورة الرواتب: يجب أن تكون معتمدة أولاً.");
    return { ok: true };
  });

/**
 * Reject a payroll run. Detaches its items' bonuses/deductions so they can be
 * re-picked by the next run, deletes items, and sets the run to `rejected`
 * with a stored reason. The month can be re-run afterwards.
 */
export const rejectPayroll = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((data) =>
    z.object({
      id: z.string().uuid(),
      tenant_id: z.string().uuid(),
      reason: z.string().min(1).max(500),
    }).parse(data),
  )
  .handler(async ({ data, context }) => {
    await assertPermission(context.supabase, context.userId, data.tenant_id, "payroll.approve");
    const { supabaseAdmin } = await import("@/integrations/supabase/client.server");
    const { error } = await supabaseAdmin.rpc("reject_payroll_run", {
      _run_id: data.id,
      _tenant_id: data.tenant_id,
      _reason: data.reason,
      _actor_id: context.userId,
    });
    if (error) throw new Error(error.message);
    return { ok: true };
  });
