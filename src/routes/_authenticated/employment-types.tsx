import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { useServerFn } from "@tanstack/react-start";
import { supabase } from "@/integrations/supabase/client";
import { useActiveTenant } from "@/hooks/use-active-tenant";
import { upsertEmploymentType, deleteEmploymentType } from "@/lib/enterprise.functions";
import { PageHeader } from "@/components/page-header";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Loader2, Plus, Trash2, ShieldAlert } from "lucide-react";
import { toast } from "sonner";
import { useConfirmDialog } from "@/hooks/use-confirm-dialog";

export const Route = createFileRoute("/_authenticated/employment-types")({ component: EmploymentTypesPage });

function EmploymentTypesPage() {
  const { tenantId, loading, isSuperOwner, hasPermission } = useActiveTenant();
  const qc = useQueryClient();
  const upsertFn = useServerFn(upsertEmploymentType);
  const delFn = useServerFn(deleteEmploymentType);
  const [name, setName] = useState("");
  const { confirm, dialog } = useConfirmDialog();
  const canView = isSuperOwner || hasPermission("employment_types.view") || hasPermission("employment_types.manage");
  const canCreate = isSuperOwner || hasPermission("employment_types.create") || hasPermission("employment_types.manage");
  const canDelete = isSuperOwner || hasPermission("employment_types.delete") || hasPermission("employment_types.manage");
  const canAccess = canView || canCreate || canDelete;

  const q = useQuery({
    queryKey: ["employment-types-list", tenantId],
    queryFn: async () =>
      (await supabase.from("employment_types").select("*").eq("tenant_id", tenantId!).order("name")).data ?? [],
    enabled: !!tenantId && canAccess,
  });

  const add = useMutation({
    mutationFn: () => { if (!canCreate) throw new Error("لا تملك صلاحية إضافة أنواع التوظيف."); return upsertFn({ data: { tenant_id: tenantId!, name: name.trim() } }); },
    onSuccess: () => {
      setName("");
      qc.invalidateQueries({ queryKey: ["employment-types-list", tenantId] });
      toast.success("تمت الإضافة");
    },
    onError: (e: Error) => toast.error(e.message),
  });

  const del = useMutation({
    mutationFn: (id: string) => { if (!canDelete) throw new Error("لا تملك صلاحية حذف أنواع التوظيف."); return delFn({ data: { id, tenant_id: tenantId! } }); },
    onSuccess: () => qc.invalidateQueries({ queryKey: ["employment-types-list", tenantId] }),
    onError: (e: Error) => toast.error(e.message),
  });

  if (loading) return <Loader2 className="mx-auto my-12 h-6 w-6 animate-spin text-primary" />;
  if (!canAccess)
    return (
      <div className="space-y-6">
        <PageHeader title="أنواع التوظيف" />
        <Card>
          <CardContent className="flex items-center gap-3 p-8 text-muted-foreground">
            <ShieldAlert className="h-5 w-5 text-destructive" /> غير مصرح.
          </CardContent>
        </Card>
      </div>
    );

  return (
    <div className="space-y-6">
      <PageHeader title="أنواع التوظيف" subtitle="كتالوج أنواع التوظيف (دوام كامل، جزئي، مؤقت...)." />
      <Card>
        <CardContent className="p-4">
          <div className="mb-4 flex gap-2">
            <Input placeholder="نوع توظيف جديد" value={name} onChange={(e) => setName(e.target.value)} />
            {canCreate && <Button disabled={!name.trim() || add.isPending} onClick={() => add.mutate()}>
              <Plus className="ml-2 h-4 w-4" /> إضافة
            </Button>}
          </div>
          <div className="grid gap-2 md:grid-cols-2 lg:grid-cols-3">
            {(q.data ?? []).map((j: any) => (
              <div key={j.id} className="flex items-center justify-between rounded-md border p-2 text-sm">
                <span>{j.name}</span>
                {canDelete && <Button size="icon" variant="ghost" onClick={async () => {
                  if (await confirm({
                    title: "حذف نوع التوظيف",
                    description: `هل تريد حذف "${j.name}"؟`,
                    confirmLabel: "حذف",
                    destructive: true,
                  })) {
                    del.mutate(j.id);
                  }
                }}>
                  <Trash2 className="h-3 w-3" />
                </Button>}
              </div>
            ))}
          </div>
        </CardContent>
      </Card>
      {dialog}
    </div>
  );
}
