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

    // Preflight the immutable payroll snapshot before allowing approval. The
    // database trigger in the payroll-history migration repeats this check
    // atomically, so this also provides a clear error in the application.
    const { data: run, error: runError } = await context.supabase
      .from("payroll_runs")
      .select("id, status, total_gross, total_net, total_bonuses, total_deductions")
      .eq("id", data.id)
      .eq("tenant_id", data.tenant_id)
      .maybeSingle();
    if (runError) throw new Error(runError.message);
    if (!run) throw new Error("دورة الرواتب غير موجودة ضمن هذه المؤسسة.");
    if (run.status !== "draft") {
      throw new Error("لا يمكن اعتماد دورة الرواتب: يجب أن تكون في حالة مسودة.");
    }

    const pageSize = 500;
    const payrollItems: Array<{
      gross: number;
      net: number;
      bonuses_total: number;
      deductions_total: number;
    }> = [];
    for (let offset = 0; ; offset += pageSize) {
      const { data: page, error: itemsError } = await context.supabase
        .from("payroll_items")
        .select("gross, net, bonuses_total, deductions_total")
        .eq("tenant_id", data.tenant_id)
        .eq("payroll_run_id", data.id)
        .range(offset, offset + pageSize - 1);
      if (itemsError) throw new Error(itemsError.message);
      payrollItems.push(...(page ?? []));
      if (!page || page.length < pageSize) break;
    }

    if (payrollItems.length === 0) {
      throw new Error("لا يمكن اعتماد دورة رواتب فارغة؛ لا توجد بنود موظفين.");
    }

    const money = (value: unknown) => {
      const amount = Number(value);
      if (!Number.isFinite(amount)) throw new Error("تحتوي دورة الرواتب على مبلغ غير صالح.");
      return Math.round((amount + Number.EPSILON) * 100) / 100;
    };
    const totals = payrollItems.reduce(
      (sum, item) => {
        const gross = money(item.gross);
        const net = money(item.net);
        const bonuses = money(item.bonuses_total);
        const deductions = money(item.deductions_total);
        if (gross < 0 || net < 0 || bonuses < 0 || deductions < 0) {
          throw new Error("لا يمكن اعتماد الرواتب لوجود مبلغ سالب في أحد بنود الموظفين.");
        }
        if (net !== money(gross - deductions)) {
          throw new Error("يوجد بند راتب لا يتطابق فيه الصافي مع الإجمالي بعد الحسميات.");
        }
        sum.gross += gross;
        sum.net += net;
        sum.bonuses += bonuses;
        sum.deductions += deductions;
        return sum;
      },
      { gross: 0, net: 0, bonuses: 0, deductions: 0 },
    );

    const checks = [
      ["الإجمالي", run.total_gross, totals.gross],
      ["الصافي", run.total_net, totals.net],
      ["المكافآت", run.total_bonuses, totals.bonuses],
      ["الحسميات", run.total_deductions, totals.deductions],
    ] as const;
    for (const [label, recorded, calculated] of checks) {
      if (money(recorded) !== money(calculated)) {
        throw new Error(`لا يمكن اعتماد الرواتب: مجموع ${label} لا يطابق بنود الموظفين.`);
      }
    }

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
    if (!updated) throw new Error("تعذر اعتماد دورة الرواتب؛ ربما تغيرت حالتها أثناء المراجعة.");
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
