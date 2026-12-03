import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { useServerFn } from "@tanstack/react-start";
import { supabase } from "@/integrations/supabase/client";
import { useActiveTenant } from "@/hooks/use-active-tenant";
import { upsertJobTitle, deleteJobTitle } from "@/lib/enterprise.functions";
import { PageHeader } from "@/components/page-header";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Loader2, Plus, Trash2, ShieldAlert } from "lucide-react";
import { toast } from "sonner";
import { useConfirmDialog } from "@/hooks/use-confirm-dialog";

export const Route = createFileRoute("/_authenticated/job-titles")({ component: JobTitlesPage });

function JobTitlesPage() {
  const { tenantId, loading, isSuperOwner, hasPermission } = useActiveTenant();
  const qc = useQueryClient();
  const upsertFn = useServerFn(upsertJobTitle);
  const delFn = useServerFn(deleteJobTitle);
  const [name, setName] = useState("");
  const { confirm, dialog } = useConfirmDialog();
  const canView = isSuperOwner || hasPermission("job_titles.view") || hasPermission("job_titles.manage");
  const canCreate = isSuperOwner || hasPermission("job_titles.create") || hasPermission("job_titles.manage");
  const canDelete = isSuperOwner || hasPermission("job_titles.delete") || hasPermission("job_titles.manage");
  const canAccess = canView || canCreate || canDelete;

  const q = useQuery({
    queryKey: ["job-titles-list", tenantId],
    queryFn: async () => {
      const { data, error } = await supabase.from("job_titles").select("*").eq("tenant_id", tenantId!).order("name");
      if (error) throw error;
      return data ?? [];
    },
    enabled: !!tenantId && canAccess,
  });

  const add = useMutation({
    mutationFn: () => { if (!canCreate) throw new Error("لا تملك صلاحية إضافة المسميات الوظيفية."); return upsertFn({ data: { tenant_id: tenantId!, name: name.trim() } }); },
    onSuccess: () => {
      setName("");
      qc.invalidateQueries({ queryKey: ["job-titles-list", tenantId] });
      toast.success("تمت الإضافة");
    },
    onError: (e: Error) => toast.error(/abort|timeout/i.test(e.message) ? "انتهت مهلة الحفظ. تحقق من الاتصال ثم أعد المحاولة." : e.message),
  });

  const del = useMutation({
    mutationFn: (id: string) => { if (!canDelete) throw new Error("لا تملك صلاحية حذف المسميات الوظيفية."); return delFn({ data: { id, tenant_id: tenantId! } }); },
    onSuccess: () => qc.invalidateQueries({ queryKey: ["job-titles-list", tenantId] }),
    onError: (e: Error) => toast.error(e.message),
  });

  if (loading) return <Loader2 className="mx-auto my-12 h-6 w-6 animate-spin text-primary" />;
  if (!canAccess)
    return (
      <div className="space-y-6">
        <PageHeader title="المسميات الوظيفية" />
        <Card>
          <CardContent className="flex items-center gap-3 p-8 text-muted-foreground">
            <ShieldAlert className="h-5 w-5 text-destructive" /> غير مصرح.
          </CardContent>
        </Card>
      </div>
    );

  return (
    <div className="space-y-6">
      <PageHeader title="المسميات الوظيفية" subtitle="كتالوج المسميات الوظيفية." />
      <Card>
        <CardContent className="p-4">
          <div className="mb-4 flex gap-2">
            <Input placeholder="مسمى وظيفي جديد" value={name} onChange={(e) => setName(e.target.value)} disabled={add.isPending} />
            {canCreate && <Button disabled={!name.trim() || add.isPending} onClick={() => add.mutate()}>
              {add.isPending ? <Loader2 className="ml-2 h-4 w-4 animate-spin" /> : <Plus className="ml-2 h-4 w-4" />}
              <span aria-live="polite">{add.isPending ? "جارٍ الإضافة..." : "إضافة"}</span>
            </Button>}
          </div>
          {q.isError && <div role="alert" className="mb-3 flex flex-wrap items-center gap-2 text-sm text-destructive">
            تعذر تحميل المسميات الوظيفية.
            <Button size="sm" variant="outline" onClick={() => void q.refetch()}>إعادة المحاولة</Button>
          </div>}
          <div className="grid gap-2 md:grid-cols-2 lg:grid-cols-3">
            {(q.data ?? []).map((j: any) => (
              <div key={j.id} className="flex items-center justify-between rounded-md border p-2 text-sm">
                <span>{j.name}</span>
                {canDelete && <Button size="icon" variant="ghost" onClick={async () => {
                  if (await confirm({
                    title: "حذف المسمى الوظيفي",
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
