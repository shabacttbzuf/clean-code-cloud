import { createServerFn } from "@tanstack/react-start";
import type { SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";
import type { Database } from "@/integrations/supabase/types";

async function assertPermission(supabase: SupabaseClient<Database>, userId: string, tenantId: string, permissionKey: string) {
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
    const { data: result, error } = await context.supabase.rpc("run_monthly_payroll", {
      _tenant_id: data.tenant_id,
      _branch_id: data.branch_id ?? null,
      _month: data.month,
      _year: data.year,
    });
    if (error) throw new Error(error.message);

    const payrollResult = result as { run_id?: string; employees_count?: number } | null;
    if (!payrollResult?.run_id || !Number.isFinite(Number(payrollResult.employees_count))) {
      throw new Error("تعذر التحقق من نتيجة إنشاء مسير الرواتب.");
    }

    return {
      run_id: payrollResult.run_id,
      employees_count: Number(payrollResult.employees_count),
    };
  });

export const approvePayroll = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((data) => z.object({ id: z.string().uuid(), tenant_id: z.string().uuid() }).parse(data))
  .handler(async ({ data, context }) => {
    await assertPermission(context.supabase, context.userId, data.tenant_id, "payroll.approve");
    const { data: result, error } = await context.supabase.rpc("approve_payroll_run", {
      _tenant_id: data.tenant_id,
      _run_id: data.id,
    });
    if (error) throw new Error(error.message);
    const approvedResult = result as { status?: string } | null;
    if (approvedResult?.status !== "approved") {
      throw new Error("تعذر التحقق من اعتماد دورة الرواتب.");
    }
    return { ok: true };
  });

export const markPayrollPaid = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((data) =>
    z.object({
      id: z.string().uuid(),
      tenant_id: z.string().uuid(),
      payment_method: z.enum(["cash", "card", "transfer"]),
      cash_session_id: z.string().uuid().nullable(),
      payment_reference: z.string().trim().max(120).nullable(),
    }).parse(data),
  )
  .handler(async ({ data, context }) => {
    await assertPermission(context.supabase, context.userId, data.tenant_id, "payroll.approve");
    const { data: result, error } = await context.supabase.rpc("mark_payroll_paid", {
      _tenant_id: data.tenant_id,
      _run_id: data.id,
      _payment_method: data.payment_method,
      _cash_session_id: data.cash_session_id,
      _payment_reference: data.payment_reference,
    });
    if (error) throw new Error(error.message);
    const paymentResult = result as { status?: string; already_paid?: boolean } | null;
    if (paymentResult?.status !== "paid") {
      throw new Error("تعذر التحقق من تسجيل صرف الرواتب.");
    }
    return { ok: true, already_paid: paymentResult.already_paid === true };
  });

/**
 * Reject a payroll run while retaining its calculated item and total snapshots.
 * Bonus/deduction details are copied before source rows are released for reruns.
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
