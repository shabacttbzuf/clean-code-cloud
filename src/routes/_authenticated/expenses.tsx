import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useMemo, useState } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useActiveTenant } from "@/hooks/use-active-tenant";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter, DialogTrigger } from "@/components/ui/dialog";
import { Loader2, Plus, DollarSign } from "lucide-react";
import { toast } from "sonner";
import { PageHeader } from "@/components/page-header";
import { formatMoney, formatDate, formatLocalDateKey } from "@/lib/format";
import { fetchAllQueryRows } from "@/lib/report-analytics";
import { getOrCreateIdempotencyKey, clearIdempotencyKey } from "@/lib/idempotency.mjs";

export const Route = createFileRoute("/_authenticated/expenses")({ component: Page });

type Expense = { id: string; amount: number; description: string | null; paid_at: string; category_id: string | null; branch_id: string | null };
type OpenCashSession = { id: string; branch_id: string; opened_at: string };

function Page() {
  const { tenantId, userId, tenant, membership, isSuperOwner, hasPermission } = useActiveTenant();
  const canCreateExpense = isSuperOwner || hasPermission("expenses.create") || hasPermission("expenses.manage");
  const qc = useQueryClient();
  const [open, setOpen] = useState(false);

  const cats = useQuery({
    queryKey: ["expense-categories-min", tenantId, userId, membership?.company_id ?? "tenant", membership?.branch_id ?? "all"],
    queryFn: async () => fetchAllQueryRows<{ id: string; name: string; icon: string | null }>(
      supabase.from("expense_categories").select("id, name, icon").eq("tenant_id", tenantId!).order("id"),
    ),
    enabled: !!tenantId,
  });
  const branches = useQuery({
    queryKey: ["branches-exp", tenantId, membership?.company_id, membership?.branch_id, isSuperOwner],
    queryFn: async () => {
      let query = supabase.from("branches").select("id, name").eq("tenant_id", tenantId!);
      if (!isSuperOwner && membership?.branch_id) query = query.eq("id", membership.branch_id);
      else if (!isSuperOwner && membership?.company_id) query = query.eq("company_id", membership.company_id);
      return fetchAllQueryRows<{ id: string; name: string }>(query.order("id"));
    },
    enabled: !!tenantId,
  });
  const q = useQuery({
    queryKey: ["expenses", tenantId, userId, membership?.company_id ?? "tenant", membership?.branch_id ?? "all"],
    queryFn: async () => fetchAllQueryRows<Expense>(
      supabase
        .from("expenses")
        .select("id, amount, description, paid_at, category_id, branch_id")
        .eq("tenant_id", tenantId!)
        .order("paid_at", { ascending: false })
        .order("id", { ascending: false }),
    ),
    enabled: !!tenantId,
  });

  const catMap = useMemo(() => new Map((cats.data ?? []).map((c) => [c.id, c])), [cats.data]);
  const brMap = useMemo(() => new Map((branches.data ?? []).map((b) => [b.id, b.name])), [branches.data]);
  const total = (q.data ?? []).reduce((s, e) => s + Number(e.amount), 0);

  const [amount, setAmount] = useState("");
  const [categoryId, setCategoryId] = useState<string>("none");
  const [branchId, setBranchId] = useState<string>("none");
  const [description, setDescription] = useState("");
  const [paymentMethod, setPaymentMethod] = useState<"cash" | "card" | "transfer">("cash");
  const [cashSessionId, setCashSessionId] = useState("none");
  const defaultPaidAt = formatLocalDateKey();
  const [paidAt, setPaidAt] = useState(defaultPaidAt);
  const cashSessions = useQuery({
    queryKey: ["open-expense-cash-sessions", tenantId, branchId, userId],
    queryFn: async () => {
      if (!tenantId || branchId === "none") return [];
      return fetchAllQueryRows<OpenCashSession>(supabase.from("cash_sessions")
        .select("id, branch_id, opened_at").eq("tenant_id", tenantId)
        .eq("branch_id", branchId).eq("status", "open").order("opened_at", { ascending: false }));
    },
    enabled: !!tenantId && branchId !== "none" && paymentMethod === "cash",
  });

  useEffect(() => {
    const dirty = open && (
      amount.trim() !== "" || categoryId !== "none" || branchId !== "none" ||
      description.trim() !== "" || paidAt !== defaultPaidAt || paymentMethod !== "cash" || cashSessionId !== "none"
    );
    window.dispatchEvent(new CustomEvent("ras-workspace-dirty-change", {
      detail: { path: "/expenses", dirty },
    }));
    return () => { window.dispatchEvent(new CustomEvent("ras-workspace-dirty-change", {
      detail: { path: "/expenses", dirty: false },
    })); };
  }, [open, amount, categoryId, branchId, description, paidAt, defaultPaidAt]);

  const create = useMutation({
    mutationFn: async () => {
      if (!canCreateExpense) throw new Error("لا تملك صلاحية إضافة المصروفات.");
      const amt = Number(amount);
      if (!Number.isFinite(amt) || amt <= 0) throw new Error("مبلغ غير صالح");
      if (!tenantId || !userId) throw new Error("المؤسسة أو المستخدم غير محدد.");
      if (paymentMethod === "cash" && (branchId === "none" || cashSessionId === "none")) throw new Error("حدد الفرع والوردية النقدية المفتوحة لتسجيل المصروف النقدي.");
      const expenseArgs = {
        _tenant_id: tenantId,
        _user_id: userId,
        _amount: amt,
        _category_id: categoryId === "none" ? null : categoryId,
        _branch_id: branchId === "none" ? null : branchId,
        _description: description || null,
        _paid_at: paidAt,
        _expense_payment_method: paymentMethod,
        _expense_cash_session_id: paymentMethod === "cash" ? cashSessionId : null,
      };
      const idempotencyScope = `expense:${tenantId}:${userId}`;
      const idempotencyKey = getOrCreateIdempotencyKey(idempotencyScope, expenseArgs);
      const { error } = await supabase.rpc("create_expense_idempotent", {
        ...expenseArgs,
        _idempotency_key: idempotencyKey,
      });
      if (error) {
        if (error.code === "PGRST202") {
          throw new Error("يتطلب تسجيل المصروف تحديث قاعدة البيانات لمنع تكرار القيود. لم يتم تسجيل المصروف؛ حدّث قاعدة البيانات ثم أعد المحاولة.");
        }
        throw error;
      }
      clearIdempotencyKey(idempotencyScope, idempotencyKey);
    },
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ["expenses"] });
      qc.invalidateQueries({ queryKey: ["cash-sessions"] });
      toast.success("تم"); setOpen(false);
      setAmount(""); setDescription(""); setCategoryId("none"); setBranchId("none");
      setPaymentMethod("cash"); setCashSessionId("none");
    },
    onError: (e) => toast.error(e instanceof Error ? e.message : "فشل"),
  });

  return (
    <div className="space-y-6">
      <PageHeader title="المصروفات" subtitle={`إجمالي ${formatMoney(total)} ${tenant?.currency ?? ""} · لا تُحذف السجلات المالية مباشرة؛ يلزم إلغاء محاسبي موثق`} action={canCreateExpense && (
        <Dialog open={open} onOpenChange={setOpen}>
          <DialogTrigger asChild><Button><Plus className="ml-2 h-4 w-4" />مصروف جديد</Button></DialogTrigger>
          <DialogContent>
            <DialogHeader><DialogTitle>مصروف جديد</DialogTitle></DialogHeader>
            <form className="space-y-3" onSubmit={(e) => { e.preventDefault(); create.mutate(); }}>
              <div className="grid grid-cols-2 gap-3">
                <div className="space-y-2"><Label>المبلغ</Label><Input type="number" min="0" step="0.01" value={amount} onChange={(e) => setAmount(e.target.value)} required /></div>
                <div className="space-y-2"><Label>التاريخ</Label><Input type="date" value={paidAt} onChange={(e) => setPaidAt(e.target.value)} required /></div>
              </div>
              <div className="grid grid-cols-2 gap-3">
                <div className="space-y-2"><Label>التصنيف</Label>
                  <Select value={categoryId} onValueChange={setCategoryId}>
                    <SelectTrigger><SelectValue /></SelectTrigger>
                    <SelectContent>
                      <SelectItem value="none">بدون</SelectItem>
                      {(cats.data ?? []).map((c) => <SelectItem key={c.id} value={c.id}>{c.icon ?? "💰"} {c.name}</SelectItem>)}
                    </SelectContent>
                  </Select>
                </div>
                <div className="space-y-2"><Label>الفرع</Label>
                  <Select value={branchId} onValueChange={(value) => { setBranchId(value); setCashSessionId("none"); }}>
                    <SelectTrigger><SelectValue /></SelectTrigger>
                    <SelectContent>
                      <SelectItem value="none">عام</SelectItem>
                      {(branches.data ?? []).map((b) => <SelectItem key={b.id} value={b.id}>{b.name}</SelectItem>)}
                    </SelectContent>
                  </Select>
                </div>
              </div>
              <div className="grid grid-cols-2 gap-3">
                <div className="space-y-2"><Label>طريقة الدفع</Label><Select value={paymentMethod} onValueChange={(v) => { setPaymentMethod(v as "cash" | "card" | "transfer"); setCashSessionId("none"); }}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="cash">نقداً</SelectItem><SelectItem value="card">بطاقة</SelectItem><SelectItem value="transfer">تحويل</SelectItem></SelectContent></Select></div>
                {paymentMethod === "cash" && <div className="space-y-2"><Label>الوردية النقدية</Label><Select value={cashSessionId} onValueChange={setCashSessionId} disabled={branchId === "none" || cashSessions.isLoading}><SelectTrigger><SelectValue placeholder="اختر الوردية المفتوحة" /></SelectTrigger><SelectContent>{(cashSessions.data ?? []).map((s) => <SelectItem key={s.id} value={s.id}>{formatDate(s.opened_at)}</SelectItem>)}</SelectContent></Select>{branchId !== "none" && !cashSessions.isLoading && (cashSessions.data?.length ?? 0) === 0 && <p className="text-xs text-destructive">لا توجد وردية مفتوحة لهذا الفرع.</p>}</div>}
              </div>
              <div className="space-y-2"><Label>الوصف</Label><Textarea value={description} onChange={(e) => setDescription(e.target.value)} rows={2} /></div>
              <DialogFooter><Button type="submit" disabled={!canCreateExpense || create.isPending || (paymentMethod === "cash" && (branchId === "none" || cashSessionId === "none"))}>{create.isPending && <Loader2 className="ml-2 h-4 w-4 animate-spin" />}حفظ</Button></DialogFooter>
            </form>
          </DialogContent>
        </Dialog>
      )} />

      {q.isLoading ? <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-primary" /></div>
      : !q.data || q.data.length === 0 ? (
        <Card><CardContent className="flex flex-col items-center gap-3 py-16 text-center">
          <DollarSign className="h-10 w-10 text-muted-foreground/50" /><p className="text-muted-foreground">لا توجد مصروفات</p>
        </CardContent></Card>
      ) : (
        <Card><CardContent className="p-0"><div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="bg-muted/50 text-right"><tr>
              <th className="p-3 font-medium">التاريخ</th>
              <th className="p-3 font-medium">التصنيف</th>
              <th className="p-3 font-medium">الفرع</th>
              <th className="p-3 font-medium">الوصف</th>
              <th className="p-3 font-medium">المبلغ</th>
              <th className="p-3"></th>
            </tr></thead>
            <tbody>
              {q.data.map((e) => {
                const cat = e.category_id ? catMap.get(e.category_id) : null;
                return (
                  <tr key={e.id} className="border-t hover:bg-muted/30">
                    <td className="p-3 text-muted-foreground">{formatDate(e.paid_at)}</td>
                    <td className="p-3">{cat ? `${cat.icon ?? "💰"} ${cat.name}` : "—"}</td>
                    <td className="p-3 text-muted-foreground">{e.branch_id ? (brMap.get(e.branch_id) ?? "—") : "عام"}</td>
                    <td className="p-3">{e.description ?? "—"}</td>
                    <td className="p-3 num font-bold text-destructive">{formatMoney(e.amount)}</td>
                    <td className="p-3 text-xs text-muted-foreground">يتطلب إلغاءً محاسبياً موثقاً</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div></CardContent></Card>
      )}
    </div>
  );
}
