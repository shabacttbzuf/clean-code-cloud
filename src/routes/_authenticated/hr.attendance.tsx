import { createFileRoute } from "@tanstack/react-router";
import { useMemo, useState } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useActiveTenant } from "@/hooks/use-active-tenant";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter, DialogTrigger } from "@/components/ui/dialog";
import { Plus, Loader2, Clock, Printer, LogIn, LogOut } from "lucide-react";
import { toast } from "sonner";
import { PageHeader } from "@/components/page-header";
import { formatDate, formatLocalDateKey } from "@/lib/format";
import { printHtmlDocumentWithFallback } from "@/lib/invoice-pdf";
import { fetchAllQueryRows } from "@/lib/report-analytics";
import type { Database } from "@/integrations/supabase/types";

export const Route = createFileRoute("/_authenticated/hr/attendance")({
  component: AttendancePage,
});

type Row = { id: string; employee_id: string; date: string; check_in: string | null; check_out: string | null; hours_worked: number; is_late: boolean; late_minutes: number | null; early_leave_minutes: number | null; overtime_hours: number | null; status: string; notes: string | null };
type Employee = { id: string; full_name: string };

const statusLabels: Record<string, string> = {
  present: "حاضر",
  late: "متأخر",
  early_leave: "انصراف مبكر",
  absent: "غائب",
  absent_excused: "غياب بعذر",
  absent_unexcused: "غياب بدون عذر",
  weekly_holiday: "عطلة أسبوعية",
  annual_leave: "إجازة سنوية",
  sick_leave: "إجازة مرضية",
  official_holiday: "عطلة رسمية",
  mission: "مأمورية",
  training: "تدريب",
  suspended: "موقوف",
  overtime: "ساعات إضافية",
  leave: "إجازة",
  holiday: "عطلة",
  half_day: "نصف يوم",
};
const statusColors: Record<string, string> = {
  present: "bg-success/15 text-success",
  late: "bg-chart-4/15 text-chart-4",
  early_leave: "bg-chart-4/15 text-chart-4",
  absent: "bg-destructive/15 text-destructive",
  absent_excused: "bg-chart-3/15 text-chart-3",
  absent_unexcused: "bg-destructive/15 text-destructive",
  weekly_holiday: "bg-chart-2/15 text-chart-2",
  annual_leave: "bg-chart-3/15 text-chart-3",
  sick_leave: "bg-chart-3/15 text-chart-3",
  official_holiday: "bg-chart-2/15 text-chart-2",
  mission: "bg-primary/15 text-primary",
  training: "bg-primary/15 text-primary",
  suspended: "bg-muted text-muted-foreground",
  overtime: "bg-success/15 text-success",
  leave: "bg-chart-3/15 text-chart-3",
  holiday: "bg-chart-2/15 text-chart-2",
  half_day: "bg-chart-4/15 text-chart-4",
};

function escapeHtml(value: unknown): string {
  const entities: Record<string, string> = {
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#39;",
  };
  return String(value ?? "").replace(/[&<>"']/g, (character) => entities[character] ?? character);
}

function AttendancePage() {
  const { tenantId, tenant, hasPermission } = useActiveTenant();
  const canCreateAttendance = hasPermission("hr.attendance.create") || hasPermission("hr.attendance.manage");
  const canEditAttendance = hasPermission("hr.attendance.edit") || hasPermission("hr.attendance.manage");
  const canPrintAttendance = hasPermission("hr.attendance.print");
  const qc = useQueryClient();
  const [open, setOpen] = useState(false);
  const [date, setDate] = useState(formatLocalDateKey());

  const rows = useQuery({
    queryKey: ["attendance", tenantId, date],
    queryFn: async (): Promise<Row[]> => fetchAllQueryRows<Row>(
      supabase.from("attendance").select("*").eq("tenant_id", tenantId!).eq("date", date).order("employee_id").order("id"),
    ),
    enabled: !!tenantId,
  });

  const employees = useQuery({
    queryKey: ["employees-min", tenantId],
    queryFn: async (): Promise<Employee[]> => fetchAllQueryRows<Employee>(
      supabase.from("employees").select("id, full_name").eq("tenant_id", tenantId!).eq("status", "active").order("full_name").order("id"),
    ),
    enabled: !!tenantId,
  });

  const empName = (id: string) => employees.data?.find((e) => e.id === id)?.full_name ?? "—";

  const quickPunch = useMutation({
    mutationFn: async ({ employeeId, kind }: { employeeId: string; kind: "in" | "out" }) => {
      const existing = (rows.data ?? []).find((r) => r.employee_id === employeeId);
      if (existing ? !canEditAttendance : !canCreateAttendance) throw new Error("لا تملك صلاحية تسجيل أو تعديل الحضور والانصراف.");
      const now = new Date().toISOString();
      if (kind === "in" && existing?.check_in) throw new Error("تم تسجيل دخول هذا الموظف مسبقاً اليوم");
      if (kind === "out" && !existing?.check_in) throw new Error("يجب تسجيل الدخول أولاً");
      if (kind === "out" && existing?.check_out) throw new Error("تم تسجيل الانصراف مسبقاً اليوم");
      const checkIn = kind === "in" ? now : existing!.check_in!;
      const checkOut = kind === "out" ? now : existing?.check_out ?? null;
      const hours = checkOut ? Math.max(0, (new Date(checkOut).getTime() - new Date(checkIn).getTime()) / 3600000) : 0;
      const { error } = await supabase.from("attendance").upsert({
        tenant_id: tenantId!, employee_id: employeeId, date,
        status: existing && ["absent", "absent_excused", "absent_unexcused", "weekly_holiday", "official_holiday", "annual_leave", "sick_leave", "suspended", "leave", "holiday"].includes(existing.status)
          ? "present" : existing?.status ?? "present",
        check_in: checkIn, check_out: checkOut,
        hours_worked: hours,
        is_late: existing?.is_late === true || (existing?.late_minutes ?? 0) > 0,
        late_minutes: existing?.late_minutes ?? 0,
        early_leave_minutes: existing?.early_leave_minutes ?? 0,
        overtime_hours: existing?.overtime_hours ?? 0,
        notes: existing?.notes ?? null,
      }, { onConflict: "employee_id,date" });
      if (error) throw error;
    },
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ["attendance", tenantId, date] });
      toast.success("تم تسجيل الحركة بنجاح");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "تعذر تسجيل الحركة"),
  });

  const printAttendance = () => {
    if (!canPrintAttendance) { toast.error("لا تملك صلاحية طباعة كشف الحضور."); return; }
    const list = rows.data ?? [];
    const body = list.map((r, index) => `<tr><td>${index + 1}</td><td>${escapeHtml(empName(r.employee_id))}</td><td>${escapeHtml(statusLabels[r.status] ?? r.status)}</td><td>${escapeHtml(r.check_in ? new Date(r.check_in).toLocaleTimeString("ar-YE") : "—")}</td><td>${escapeHtml(r.check_out ? new Date(r.check_out).toLocaleTimeString("ar-YE") : "—")}</td><td>${Number(r.hours_worked).toFixed(2)}</td><td>${Number(r.late_minutes ?? 0)}</td><td>${Number(r.early_leave_minutes ?? 0)}</td><td>${Number(r.overtime_hours ?? 0).toFixed(2)}</td><td>${escapeHtml(r.notes ?? "")}</td></tr>`).join("");
    const html = `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><title>كشف الحضور</title><style>body{font-family:Arial,sans-serif;padding:24px;color:#172033}header{border-bottom:2px solid #222;padding-bottom:12px;margin-bottom:18px}h1{margin:0 0 6px}table{width:100%;border-collapse:collapse;font-size:12px}th,td{border:1px solid #bbb;padding:8px;text-align:right}th{background:#eee}.foot{margin-top:24px;text-align:center;color:#666;font-size:11px}</style></head><body><header><h1>${escapeHtml(tenant?.name ?? "النشاط التجاري")}</h1><b>كشف الحضور والانصراف</b><div>التاريخ: ${escapeHtml(date)}</div></header><table><thead><tr><th>#</th><th>الموظف</th><th>الحالة</th><th>الدخول</th><th>الخروج</th><th>الساعات</th><th>التأخير (د)</th><th>الانصراف المبكر (د)</th><th>إضافي (س)</th><th>ملاحظات</th></tr></thead><tbody>${body || '<tr><td colspan="10">لا توجد سجلات</td></tr>'}</tbody></table><div class="foot">تم إنشاء الكشف من نظام إدارة الأعمال</div><script>window.onload=()=>window.print()</script></body></html>`;
    if (!printHtmlDocumentWithFallback(html, "width=1000,height=800")) {
      toast.error("تعذر فتح معاينة الطباعة.");
    }
  };

  const create = useMutation({
    mutationFn: async (v: { employee_id: string; date: string; status: string; check_in: string; check_out: string; late_minutes: number; early_leave_minutes: number; overtime_hours: number; notes: string }) => {
      const { data: existingRecord, error: existingRecordError } = await supabase.from("attendance")
        .select("id").eq("tenant_id", tenantId!).eq("employee_id", v.employee_id).eq("date", v.date).maybeSingle();
      if (existingRecordError) throw existingRecordError;
      if (existingRecord ? !canEditAttendance : !canCreateAttendance) throw new Error("لا تملك صلاحية إضافة أو تعديل سجلات الحضور.");
      let hours = 0;
      let checkOutDate = v.date;
      if (v.check_in && v.check_out) {
        const [h1, m1] = v.check_in.split(":").map(Number);
        const [h2, m2] = v.check_out.split(":").map(Number);
        const startMinutes = h1 * 60 + m1;
        let endMinutes = h2 * 60 + m2;
        if (endMinutes < startMinutes) {
          endMinutes += 24 * 60;
          const [y, m, d] = v.date.split("-").map(Number);
          checkOutDate = formatLocalDateKey(new Date(y, m - 1, d + 1));
        }
        hours = Math.max(0, (endMinutes - startMinutes) / 60);
      }
      const payload: Database["public"]["Tables"]["attendance"]["Insert"] = {
        tenant_id: tenantId!, employee_id: v.employee_id, date: v.date, status: v.status,
        check_in: v.check_in ? new Date(`${v.date}T${v.check_in}:00`).toISOString() : null,
        check_out: v.check_out ? new Date(`${checkOutDate}T${v.check_out}:00`).toISOString() : null,
        hours_worked: hours,
        is_late: v.status === "late" || v.late_minutes > 0,
        late_minutes: v.late_minutes,
        early_leave_minutes: v.early_leave_minutes,
        overtime_hours: v.overtime_hours,
        notes: v.notes || null,
      };
      const { error } = await supabase.from("attendance").upsert(payload, { onConflict: "employee_id,date" });
      if (error) throw error;
    },
    onSuccess: () => { qc.invalidateQueries({ queryKey: ["attendance", tenantId, date] }); toast.success("تم"); setOpen(false); },
    onError: (e) => toast.error(e instanceof Error ? e.message : "فشل"),
  });

  return (
    <div className="space-y-6">
      <PageHeader title="سجل الحضور" subtitle={formatDate(date)}
        action={<div className="flex flex-wrap gap-2">{canPrintAttendance && <Button variant="outline" onClick={printAttendance}><Printer className="ml-2 h-4 w-4" />طباعة الكشف</Button>}{(canCreateAttendance || canEditAttendance) && (
          <Dialog open={open} onOpenChange={setOpen}>
            <DialogTrigger asChild><Button><Plus className="ml-2 h-4 w-4" />تسجيل يدوي</Button></DialogTrigger>
            <AttendanceDialog defaultDate={date} employees={employees.data ?? []} onSubmit={(v) => create.mutate(v)} pending={create.isPending} />
          </Dialog>
        )}</div>}
      />

      <div className="flex items-center gap-2">
        <Label>التاريخ</Label>
        <Input type="date" value={date} onChange={(e) => setDate(e.target.value)} className="w-44" />
      </div>

      {(canCreateAttendance || canEditAttendance) && (
        <Card><CardContent className="space-y-3 p-4">
          <div><h3 className="font-semibold">التسجيل السريع</h3><p className="text-xs text-muted-foreground">تسجيل دخول أو انصراف بنقرة واحدة، مع منع التكرار والانصراف قبل تسجيل الدخول.</p></div>
          <div className="grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
            {(employees.data ?? []).map((employee) => {
              const record = (rows.data ?? []).find((r) => r.employee_id === employee.id);
              const completed = !!record?.check_in && !!record?.check_out;
              const next = !record?.check_in ? "in" : "out";
              return <div key={employee.id} className="flex items-center justify-between gap-2 rounded-lg border p-3">
                <div className="min-w-0"><div className="truncate text-sm font-medium">{employee.full_name}</div><div className="text-[11px] text-muted-foreground">{completed ? "اكتمل الدوام" : next === "in" ? "لم يسجل الدخول" : "تم الدخول — بانتظار الانصراف"}</div></div>
                <Button size="sm" variant={completed ? "secondary" : "default"} disabled={completed || quickPunch.isPending || !rows.isFetched} onClick={() => quickPunch.mutate({ employeeId: employee.id, kind: next })}>
                  {next === "in" ? <LogIn className="ml-1 h-4 w-4" /> : <LogOut className="ml-1 h-4 w-4" />}{next === "in" ? "دخول" : "انصراف"}
                </Button>
              </div>;
            })}
          </div>
        </CardContent></Card>
      )}

      {rows.isLoading ? (
        <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-primary" /></div>
      ) : (rows.data ?? []).length === 0 ? (
        <Card><CardContent className="flex flex-col items-center gap-3 py-16 text-center">
          <Clock className="h-10 w-10 text-muted-foreground/50" />
          <p className="text-muted-foreground">لا يوجد سجل حضور لهذا اليوم</p>
        </CardContent></Card>
      ) : (
        <Card><CardContent className="p-0">
          <table className="w-full text-sm">
            <thead className="bg-muted/50 text-right">
              <tr>
                <th className="p-3 font-medium">الموظف</th>
                <th className="p-3 font-medium">الحالة</th>
                <th className="p-3 font-medium">دخول</th>
                <th className="p-3 font-medium">خروج</th>
                <th className="p-3 font-medium">ساعات</th>
                <th className="p-3 font-medium">تأخير (د)</th>
                <th className="p-3 font-medium">انصراف مبكر (د)</th>
                <th className="p-3 font-medium">إضافي (س)</th>
              </tr>
            </thead>
            <tbody>
              {(rows.data ?? []).map((r) => (
                <tr key={r.id} className="border-t">
                  <td className="p-3">{empName(r.employee_id)}</td>
                  <td className="p-3"><span className={`rounded-full px-2 py-0.5 text-[10px] ${statusColors[r.status]}`}>{statusLabels[r.status]}</span></td>
                  <td className="p-3 text-muted-foreground num">{r.check_in ? new Date(r.check_in).toLocaleTimeString("ar-EG", { hour: "2-digit", minute: "2-digit" }) : "—"}</td>
                  <td className="p-3 text-muted-foreground num">{r.check_out ? new Date(r.check_out).toLocaleTimeString("ar-EG", { hour: "2-digit", minute: "2-digit" }) : "—"}</td>
                  <td className="p-3 num font-medium">{Number(r.hours_worked).toFixed(2)}</td>
                  <td className="p-3 num">{Number(r.late_minutes ?? 0)}</td>
                  <td className="p-3 num">{Number(r.early_leave_minutes ?? 0)}</td>
                  <td className="p-3 num">{Number(r.overtime_hours ?? 0).toFixed(2)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </CardContent></Card>
      )}
    </div>
  );
}

function AttendanceDialog({ defaultDate, employees, onSubmit, pending }: {
  defaultDate: string; employees: Employee[];
  onSubmit: (v: { employee_id: string; date: string; status: string; check_in: string; check_out: string; late_minutes: number; early_leave_minutes: number; overtime_hours: number; notes: string }) => void;
  pending: boolean;
}) {
  const [emp, setEmp] = useState("");
  const [date, setDate] = useState(defaultDate);
  const [status, setStatus] = useState("present");
  const [ci, setCi] = useState("09:00");
  const [co, setCo] = useState("17:00");
  const [lateMinutes, setLateMinutes] = useState("0");
  const [earlyLeaveMinutes, setEarlyLeaveMinutes] = useState("0");
  const [overtimeHours, setOvertimeHours] = useState("0");
  const [notes, setNotes] = useState("");
  return (
    <DialogContent>
      <DialogHeader><DialogTitle>تسجيل حضور</DialogTitle></DialogHeader>
      <form className="space-y-3" onSubmit={(e) => {
        e.preventDefault();
        if (!emp) { toast.error("اختر موظف"); return; }
        const late = Number(lateMinutes);
        const early = Number(earlyLeaveMinutes);
        const overtime = Number(overtimeHours);
        if (![late, early, overtime].every((value) => Number.isFinite(value) && value >= 0)) {
          toast.error("أدخل قيماً صحيحة غير سالبة للتأخير والانصراف المبكر والعمل الإضافي.");
          return;
        }
        onSubmit({
          employee_id: emp, date, status, check_in: ci, check_out: co,
          late_minutes: late, early_leave_minutes: early, overtime_hours: overtime, notes,
        });
      }}>
        <div className="space-y-2"><Label>الموظف *</Label>
          <Select value={emp} onValueChange={setEmp}>
            <SelectTrigger><SelectValue placeholder="اختر" /></SelectTrigger>
            <SelectContent>{employees.map((e) => <SelectItem key={e.id} value={e.id}>{e.full_name}</SelectItem>)}</SelectContent>
          </Select>
        </div>
        <div className="grid grid-cols-2 gap-3">
          <div className="space-y-2"><Label>التاريخ</Label><Input type="date" value={date} onChange={(e) => setDate(e.target.value)} /></div>
          <div className="space-y-2"><Label>الحالة</Label>
            <Select value={status} onValueChange={(nextStatus) => {
              const noWork = ["absent", "absent_excused", "absent_unexcused", "weekly_holiday", "official_holiday", "annual_leave", "sick_leave", "suspended", "leave", "holiday"];
              const previousWasNoWork = noWork.includes(status);
              setStatus(nextStatus);
              if (noWork.includes(nextStatus)) {
                setCi("");
                setCo("");
                setLateMinutes("0");
                setEarlyLeaveMinutes("0");
                setOvertimeHours("0");
              } else if (previousWasNoWork) {
                setCi("09:00");
                setCo(nextStatus === "half_day" ? "13:00" : "17:00");
              } else if (nextStatus === "half_day" && co === "17:00") {
                setCo("13:00");
              } else if (status === "half_day" && co === "13:00" && nextStatus === "present") {
                setCo("17:00");
              }
            }}>
              <SelectTrigger><SelectValue /></SelectTrigger>
              <SelectContent>
                <SelectItem value="present">حاضر</SelectItem>
                <SelectItem value="late">متأخر</SelectItem>
                <SelectItem value="early_leave">انصراف مبكر</SelectItem>
                <SelectItem value="overtime">ساعات إضافية</SelectItem>
                <SelectItem value="absent">غائب</SelectItem>
                <SelectItem value="absent_excused">غياب بعذر</SelectItem>
                <SelectItem value="absent_unexcused">غياب بدون عذر</SelectItem>
                <SelectItem value="weekly_holiday">عطلة أسبوعية</SelectItem>
                <SelectItem value="official_holiday">عطلة رسمية</SelectItem>
                <SelectItem value="annual_leave">إجازة سنوية</SelectItem>
                <SelectItem value="sick_leave">إجازة مرضية</SelectItem>
                <SelectItem value="mission">مأمورية</SelectItem>
                <SelectItem value="training">تدريب</SelectItem>
                <SelectItem value="suspended">موقوف</SelectItem>
                <SelectItem value="half_day">نصف يوم</SelectItem>
              </SelectContent>
            </Select>
          </div>
          <div className="space-y-2"><Label>الدخول</Label><Input type="time" value={ci} onChange={(e) => setCi(e.target.value)} /></div>
          <div className="space-y-2"><Label>الخروج</Label><Input type="time" value={co} onChange={(e) => setCo(e.target.value)} /></div>
          <div className="space-y-2"><Label>دقائق التأخير</Label><Input type="number" min="0" step="1" value={lateMinutes} onChange={(e) => setLateMinutes(e.target.value)} /></div>
          <div className="space-y-2"><Label>دقائق الانصراف المبكر</Label><Input type="number" min="0" step="1" value={earlyLeaveMinutes} onChange={(e) => setEarlyLeaveMinutes(e.target.value)} /></div>
          <div className="space-y-2"><Label>ساعات العمل الإضافي</Label><Input type="number" min="0" step="0.25" value={overtimeHours} onChange={(e) => setOvertimeHours(e.target.value)} /></div>
        </div>
        <DialogFooter>
          <Button type="submit" disabled={pending}>{pending && <Loader2 className="ml-2 h-4 w-4 animate-spin" />}حفظ</Button>
        </DialogFooter>
      </form>
    </DialogContent>
  );
}