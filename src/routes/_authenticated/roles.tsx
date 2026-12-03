import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { useServerFn } from "@tanstack/react-start";
import { supabase } from "@/integrations/supabase/client";
import { useActiveTenant } from "@/hooks/use-active-tenant";
import { createCustomRole, deleteCustomRole, setCustomRolePermission, updateCustomRole } from "@/lib/enterprise.functions";
import { PageHeader } from "@/components/page-header";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import { Checkbox } from "@/components/ui/checkbox";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from "@/components/ui/dialog";
import { Loader2, Plus, Trash2, ShieldAlert, Copy, Pencil, Search } from "lucide-react";
import { toast } from "sonner";
import { useSuperOwner } from "@/hooks/use-super-owner";
import { useConfirmDialog } from "@/hooks/use-confirm-dialog";

export const Route = createFileRoute("/_authenticated/roles")({ component: RolesPage });

const BUILTIN = ["owner", "manager", "accountant", "cashier", "warehouse", "waiter", "kitchen"];
const BUILTIN_LABELS: Record<string, string> = {
  owner: "مالك الشركة",
  manager: "مدير الفرع",
  accountant: "المحاسب",
  cashier: "أمين الصندوق",
  warehouse: "أمين المخزن",
  waiter: "النادل",
  kitchen: "مشرف المطبخ",
};

function RolesPage() {
  const { tenantId, loading, hasPermission, permissionsError, membershipError, tenantError, retryAccess } = useActiveTenant();
  const { isSuperOwner } = useSuperOwner();
  const qc = useQueryClient();
  const createFn = useServerFn(createCustomRole);
  const delFn = useServerFn(deleteCustomRole);
  const setPermFn = useServerFn(setCustomRolePermission);
  const updateFn = useServerFn(updateCustomRole);
  const [open, setOpen] = useState(false);
  const [editingRole, setEditingRole] = useState<string | null>(null);
  const [form, setForm] = useState({ name: "", description: "", copy_from_builtin: "" as string, copy_from_custom: "" });
  const [selected, setSelected] = useState<string | null>(null);
  const [roleSearch, setRoleSearch] = useState("");
  const [permissionSearch, setPermissionSearch] = useState("");
  const { confirm, dialog } = useConfirmDialog();
  const canAccess = isSuperOwner || hasPermission("roles.view");
  const canManage = isSuperOwner || hasPermission("roles.manage");

  const customRolesQ = useQuery({
    queryKey: ["custom-roles", tenantId],
    queryFn: async () => {
      const { data, error } = await supabase.from("custom_roles").select("*").eq("tenant_id", tenantId!).order("created_at");
      if (error) throw error;
      return data ?? [];
    },
    enabled: !!tenantId && canAccess,
  });

  const permsQ = useQuery({
    queryKey: ["perm-catalog"],
    queryFn: async () => {
      const { data, error } = await supabase.from("permissions").select("key, label_ar, category").order("category").order("key");
      if (error) throw error;
      return data ?? [];
    },
    enabled: canAccess,
  });

  const rolePermsQ = useQuery({
    queryKey: ["role-perms", selected],
    queryFn: async () => {
      if (!selected) return [] as string[];
      const { data, error } = await supabase
        .from("role_permissions")
        .select("permission_key")
        .eq("custom_role_id", selected)
        .eq("role_kind", "custom");
      if (error) throw error;
      return (data ?? []).map((r) => r.permission_key);
    },
    enabled: !!selected,
  });

  const create = useMutation({
    mutationFn: () =>
      createFn({
        data: {
          tenant_id: tenantId!,
          name: form.name.trim(),
          description: form.description || null,
          copy_from_builtin: (form.copy_from_builtin || null) as any,
          copy_from_custom: form.copy_from_custom || null,
        },
      }),
    onSuccess: () => {
      setOpen(false);
      setForm({ name: "", description: "", copy_from_builtin: "", copy_from_custom: "" });
      qc.invalidateQueries({ queryKey: ["custom-roles", tenantId] });
      toast.success("تم إنشاء الدور");
    },
    onError: (e: Error) => toast.error(e.message),
  });

  const update = useMutation({
    mutationFn: () => updateFn({
      data: {
        id: editingRole!,
        tenant_id: tenantId!,
        name: form.name.trim(),
        description: form.description || null,
      },
    }),
    onSuccess: () => {
      setOpen(false);
      setEditingRole(null);
      setForm({ name: "", description: "", copy_from_builtin: "", copy_from_custom: "" });
      qc.invalidateQueries({ queryKey: ["custom-roles", tenantId] });
      toast.success("تم تحديث الدور");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const del = useMutation({
    mutationFn: (id: string) => delFn({ data: { id, tenant_id: tenantId! } }),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ["custom-roles", tenantId] });
      if (selected) setSelected(null);
      toast.success("تم الحذف");
    },
    onError: (e: Error) => toast.error(e.message),
  });

  const togglePerm = useMutation({
    mutationFn: (v: { key: string; granted: boolean }) =>
      setPermFn({
        data: {
          tenant_id: tenantId!,
          custom_role_id: selected!,
          permission_key: v.key,
          granted: v.granted,
        },
      }),
    onSuccess: () => qc.invalidateQueries({ queryKey: ["role-perms", selected] }),
    onError: (e: Error) => toast.error(e.message),
  });

  if (loading) return <Loader2 className="mx-auto my-12 h-6 w-6 animate-spin text-primary" />;
  if (permissionsError || membershipError || tenantError) {
    return (
      <div className="space-y-6">
        <PageHeader title="إدارة الأدوار" subtitle="تعذر التحقق من صلاحيات وعضوية الحساب." />
        <Card><CardContent className="flex flex-col items-center gap-3 p-6 text-center">
          <p role="alert" className="text-sm text-destructive">تعذر تحميل بيانات الوصول. لم نعرض أو نعدّل أي صلاحيات حتى يكتمل التحقق.</p>
          <Button variant="outline" onClick={() => void retryAccess()}>إعادة المحاولة</Button>
        </CardContent></Card>
      </div>
    );
  }
  if (!canAccess)
    return (
      <div className="space-y-6">
        <PageHeader title="إدارة الأدوار" />
        <Card>
          <CardContent className="flex items-center gap-3 p-8 text-muted-foreground">
            <ShieldAlert className="h-5 w-5 text-destructive" /> لا تملك صلاحية عرض الأدوار أو إدارتها.
          </CardContent>
        </Card>
      </div>
    );

  const permsSet = new Set(rolePermsQ.data ?? []);
  const filteredRoles = (customRolesQ.data ?? []).filter((role: any) =>
    String(role.name ?? "").toLowerCase().includes(roleSearch.trim().toLowerCase())
  );
  const filteredPermissions = (permsQ.data ?? []).filter((permission) =>
    !permissionSearch.trim() ||
    permission.label_ar.toLowerCase().includes(permissionSearch.trim().toLowerCase()) ||
    permission.key.toLowerCase().includes(permissionSearch.trim().toLowerCase())
  );
  const grouped = new Map<string, { key: string; label_ar: string }[]>();
  for (const p of filteredPermissions) {
    const arr = grouped.get(p.category) ?? [];
    arr.push(p);
    grouped.set(p.category, arr);
  }

  return (
    <div className="space-y-6">
      <PageHeader
        title="إدارة الأدوار"
        subtitle="أدوار مبنية مسبقًا + أدوار مخصصة غير محدودة. يمكنك نسخ الصلاحيات من دور آخر."
        action={
          canManage ? (
            <Button onClick={() => setOpen(true)}>
              <Plus className="ml-2 h-4 w-4" /> دور مخصص جديد
            </Button>
          ) : undefined
        }
      />

      <div className="grid gap-4 md:grid-cols-[280px_1fr]">
        <div className="space-y-3">
          <Card>
            <CardContent className="p-3">
              <div className="mb-2 text-xs font-semibold text-muted-foreground">الأدوار الأساسية</div>
              <div className="flex flex-wrap gap-1">
                {BUILTIN.map((r) => (
                  <Badge key={r} variant="outline">{BUILTIN_LABELS[r] ?? r}</Badge>
                ))}
              </div>
            </CardContent>
          </Card>
          <Card>
            <CardContent className="p-3">
              <div className="mb-2 text-xs font-semibold text-muted-foreground">الأدوار المخصصة ({filteredRoles.length})</div>
              <div className="mb-2 relative"><Search className="absolute right-3 top-2.5 h-4 w-4 text-muted-foreground" /><Input className="pr-9" placeholder="ابحث عن دور..." value={roleSearch} onChange={(e) => setRoleSearch(e.target.value)} /></div>
              <div className="space-y-1">
                {filteredRoles.map((r: any) => (
                  <div
                    key={r.id}
                    className={`flex cursor-pointer items-center justify-between rounded-md border p-2 text-sm ${
                      selected === r.id ? "border-primary bg-primary/5" : ""
                    }`}
                    onClick={() => setSelected(r.id)}
                  >
                    <div>
                      <div>{r.name}</div>
                      {r.copied_from_builtin && (
                        <div className="text-[10px] text-muted-foreground">
                          <Copy className="mr-1 inline h-3 w-3" />
                          من: {BUILTIN_LABELS[r.copied_from_builtin] ?? r.copied_from_builtin}
                        </div>
                      )}
                    </div>
                    {canManage && (
                      <div className="flex items-center">
                        <Button size="icon" variant="ghost" aria-label="تعديل الدور" onClick={(e) => {
                          e.stopPropagation();
                          setEditingRole(r.id);
                          setForm({ name: r.name, description: r.description ?? "", copy_from_builtin: "", copy_from_custom: "" });
                          setOpen(true);
                        }}><Pencil className="h-3 w-3" /></Button>
                        <Button size="icon" variant="ghost" aria-label="حذف الدور" onClick={async (e) => {
                          e.stopPropagation();
                          if (await confirm({
                            title: "حذف الدور المخصص",
                            description: `هل تريد حذف الدور "${r.name}"؟`,
                            confirmLabel: "حذف",
                            destructive: true,
                          })) {
                            del.mutate(r.id);
                          }
                        }}><Trash2 className="h-3 w-3" /></Button>
                      </div>
                    )}
                  </div>
                ))}
                {customRolesQ.isError ? (
                  <div role="alert" className="space-y-2 text-xs text-destructive">
                    تعذر تحميل الأدوار المخصصة.
                    <Button size="sm" variant="outline" onClick={() => void customRolesQ.refetch()}>إعادة المحاولة</Button>
                  </div>
                ) : (customRolesQ.data ?? []).length === 0 && (
                  <div className="text-xs text-muted-foreground">لا توجد أدوار مخصصة بعد.</div>
                )}
              </div>
            </CardContent>
          </Card>
        </div>

        <Card>
          <CardContent className="p-4">
            {!selected ? (
              <div className="grid h-40 place-items-center text-sm text-muted-foreground">
                {canManage ? "اختر دورًا مخصصًا لتعديل صلاحياته." : "اختر دورًا مخصصًا لمراجعة صلاحياته."}
              </div>
            ) : permsQ.isError || rolePermsQ.isError ? (
              <div role="alert" className="flex flex-col items-center gap-3 p-6 text-center text-sm text-destructive">
                تعذر تحميل صلاحيات الدور.
                <Button variant="outline" onClick={() => {
                  if (permsQ.isError) void permsQ.refetch();
                  if (rolePermsQ.isError) void rolePermsQ.refetch();
                }}>إعادة المحاولة</Button>
              </div>
            ) : permsQ.isLoading || rolePermsQ.isLoading ? (
              <Loader2 className="mx-auto my-8 h-5 w-5 animate-spin" />
            ) : (
              <div className="space-y-4">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="text-xs text-muted-foreground">الصلاحيات الممنوحة: {permsSet.size} من {permsQ.data?.length ?? 0}</div>
                  <div className="relative w-full max-w-sm"><Search className="absolute right-3 top-2.5 h-4 w-4 text-muted-foreground" /><Input className="pr-9" placeholder="ابحث باسم الصلاحية أو مفتاحها..." value={permissionSearch} onChange={(e) => setPermissionSearch(e.target.value)} /></div>
                </div>
                {Array.from(grouped.entries()).map(([cat, perms]) => (
                  <div key={cat}>
                    <div className="mb-2 text-xs font-semibold text-muted-foreground">{cat}</div>
                    <div className="grid gap-2 sm:grid-cols-2">
                      {perms.map((p) => {
                        const on = permsSet.has(p.key);
                        return (
                          <label key={p.key} className="flex items-center justify-between gap-2 rounded-md border p-2 text-sm">
                            <div className="flex-1">
                              <div>{p.label_ar}</div>
                              <div dir="ltr" className="text-[10px] text-muted-foreground">{p.key}</div>
                            </div>
                            <Checkbox
                              checked={on}
                              disabled={!canManage || togglePerm.isPending}
                              onCheckedChange={(v) => togglePerm.mutate({ key: p.key, granted: !!v })}
                            />
                          </label>
                        );
                      })}
                    </div>
                  </div>
                ))}
              </div>
            )}
          </CardContent>
        </Card>
      </div>

      {canManage && <Dialog open={open} onOpenChange={(value) => { setOpen(value); if (!value) { setEditingRole(null); setForm({ name: "", description: "", copy_from_builtin: "", copy_from_custom: "" }); } }}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>{editingRole ? "تعديل الدور المخصص" : "دور مخصص جديد"}</DialogTitle>
          </DialogHeader>
          <div className="space-y-3">
            <div>
              <Label>الاسم</Label>
              <Input value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
            </div>
            <div>
              <Label>الوصف</Label>
              <Input value={form.description} onChange={(e) => setForm({ ...form, description: e.target.value })} />
            </div>
            {!editingRole && <>
              <div>
              <Label>نسخ الصلاحيات من دور أساسي (اختياري)</Label>
              <Select
                value={form.copy_from_builtin || "__none__"}
                onValueChange={(v) => setForm({ ...form, copy_from_builtin: v === "__none__" ? "" : v, copy_from_custom: "" })}
              >
                <SelectTrigger><SelectValue /></SelectTrigger>
                <SelectContent>
                  <SelectItem value="__none__">—</SelectItem>
                  {BUILTIN.map((r) => (
                    <SelectItem key={r} value={r}>{BUILTIN_LABELS[r] ?? r}</SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div>
              <Label>نسخ الصلاحيات من دور مخصص (اختياري)</Label>
              <Select value={form.copy_from_custom || "__none__"} onValueChange={(value) => setForm({ ...form, copy_from_custom: value === "__none__" ? "" : value, copy_from_builtin: "" })}>
                <SelectTrigger><SelectValue placeholder="اختر دوراً مخصصاً" /></SelectTrigger>
                <SelectContent>
                  <SelectItem value="__none__">—</SelectItem>
                  {(customRolesQ.data ?? []).map((role: any) => <SelectItem key={role.id} value={role.id}>{role.name}</SelectItem>)}
                </SelectContent>
              </Select>
            </div>
            </>}
          </div>
          <DialogFooter>
            <Button variant="ghost" onClick={() => {
              setOpen(false);
              setEditingRole(null);
              setForm({ name: "", description: "", copy_from_builtin: "", copy_from_custom: "" });
            }}>إلغاء</Button>
            <Button disabled={!form.name.trim() || create.isPending || update.isPending} onClick={() => editingRole ? update.mutate() : create.mutate()}>
              {(create.isPending || update.isPending) && <Loader2 className="ml-2 h-4 w-4 animate-spin" />}
              {editingRole ? "حفظ التعديلات" : "إنشاء"}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>}
      {dialog}
    </div>
  );
}
