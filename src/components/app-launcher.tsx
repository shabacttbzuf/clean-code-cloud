import { useEffect, useMemo, useRef, useState } from "react";
import { Link } from "@tanstack/react-router";
import {
  Search, LayoutGrid, Crown, Building, Briefcase, BadgeCheck,
  KeyRound, History, UsersRound, ShieldCheck, ScrollText, Palette, Bookmark, X, UserRound, Activity,
} from "lucide-react";
import { useActiveTenant } from "@/hooks/use-active-tenant";
import { normalizeCustomShortcuts } from "@/lib/navigation-shortcuts";
import { useSuperOwner } from "@/hooks/use-super-owner";
import { appNavigationGroups, navigationIconTone, type AppNavigationGroup } from "@/components/app-sidebar";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

type CustomShortcut = { title: string; url: string };
type NavOverride = { title?: string; hidden?: boolean };

// Base routes verified against src/routeTree.gen.ts. Parameterized detail routes
// intentionally remain reachable from their parent application, not as launcher tiles.
const APP_LAUNCHER_ROUTE_PATHS = new Set([
  "/admin", "/audit-logs", "/branches", "/cash-sessions", "/categories",
  "/companies", "/customers", "/dashboard", "/departments", "/employment-types",
  "/expense-categories", "/expenses", "/job-titles", "/tables", "/kitchen",
  "/login-history", "/notifications", "/support", "/owner-center", "/pos",
  "/products", "/profile", "/purchases", "/reports", "/roles", "/settings",
  "/ads", "/promotions", "/suppliers", "/team-permissions", "/users",
  "/users-admin", "/hr/attendance", "/hr/compensation", "/hr/employees",
  "/hr/leaves", "/hr/payroll", "/inventory", "/inventory/movements", "/sales", "/health",
]);

export function AppLauncher() {
  const [open, setOpen] = useState(false);
  const [search, setSearch] = useState("");
  const launcherRef = useRef<HTMLDivElement>(null);
  const [customItems, setCustomItems] = useState<CustomShortcut[]>([]);
  const [navOverrides, setNavOverrides] = useState<Record<string, NavOverride>>({});
  const { tenantId, userId, permissions, permissionsError, permissionsLoading, isSuperOwner } = useActiveTenant();
  const { totalCount } = useSuperOwner();

  useEffect(() => {
    if (!open) return;
    const onPointerDown = (event: PointerEvent) => {
      if (event.target instanceof Node && !launcherRef.current?.contains(event.target)) setOpen(false);
    };
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") { setOpen(false); setSearch(""); }
    };
    document.addEventListener("pointerdown", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("pointerdown", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [open]);

  useEffect(() => {
    const read = () => {
      try {
        const raw = window.localStorage.getItem("ras-custom-sidebar-items-v1");
        const parsed = raw ? JSON.parse(raw) : [];
        setCustomItems(normalizeCustomShortcuts(parsed));
      } catch { setCustomItems([]); }
      try {
        const raw = window.localStorage.getItem("ras-sidebar-overrides-v1");
        const parsed = raw ? JSON.parse(raw) : {};
        setNavOverrides(parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {});
      } catch { setNavOverrides({}); }
    };
    read();
    window.addEventListener("ras-custom-tabs-updated", read);
    window.addEventListener("ras-sidebar-overrides-updated", read);
    window.addEventListener("storage", read);
    return () => {
      window.removeEventListener("ras-custom-tabs-updated", read);
      window.removeEventListener("ras-sidebar-overrides-updated", read);
      window.removeEventListener("storage", read);
    };
  }, []);

  const groups = useMemo(() => {
    const allowed = (item: { permission?: string }) =>
      !item.permission || isSuperOwner || (!permissionsError && permissions.has(item.permission));
    const enterpriseGroup: AppNavigationGroup = {
      label: "المؤسسة",
      items: [
        { title: "إدارة المستخدمين", url: "/users-admin", icon: UsersRound, permission: "users.manage" },
        { title: "الشركات", url: "/companies", icon: Building, permission: "companies.view" },
        { title: "الأقسام الإدارية", url: "/departments", icon: Briefcase, permission: "departments.view" },
        { title: "المسميات الوظيفية", url: "/job-titles", icon: BadgeCheck, permission: "job_titles.view" },
        { title: "أنواع التوظيف", url: "/employment-types", icon: BadgeCheck, permission: "employment_types.view" },
        { title: "إدارة الأدوار", url: "/roles", icon: KeyRound, permission: "roles.view" },
        { title: "سجل الدخول", url: "/login-history", icon: History, permission: "login_history.view" },
      ],
    };
    const systemItems = [];
    if (isSuperOwner) systemItems.push({ title: "مركز تحكم المالك", url: "/owner-center", icon: Crown });
    if (isSuperOwner) systemItems.push({ title: "استوديو تطوير النظام", url: "/settings#developer-studio", icon: Palette });
    if (isSuperOwner || totalCount === 0) systemItems.push({ title: "إدارة النظام", url: "/admin", icon: ShieldCheck });
    systemItems.push({ title: "سجل التدقيق", url: "/audit-logs", icon: ScrollText, permission: "audit.view" });
    systemItems.push({ title: "صحة النظام والتدقيق", url: "/health", icon: Activity, permission: "audit.view" });

    const sourceGroups: AppNavigationGroup[] = [
      ...appNavigationGroups,
      enterpriseGroup,
      { label: "النظام", items: systemItems },
      { label: "الحساب", items: [{ title: "ملفي الشخصي", url: "/profile", icon: UserRound }] },
      ...(isSuperOwner && customItems.length ? [{
        label: "اختصارات مخصصة",
        items: customItems.map((item) => ({ title: item.title, url: item.url, icon: Bookmark })),
      }] : []),
    ];

    const needle = search.trim().toLocaleLowerCase("ar");
    return sourceGroups.map((group) => ({
      ...group,
      items: group.items
        .filter((item) => {
          const basePath = item.url.split("#")[0];
          const effectiveTitle = navOverrides[basePath]?.title?.trim() || item.title;
          const searchableNames = [item.title, effectiveTitle].map((title) => title.toLocaleLowerCase("ar"));
          return APP_LAUNCHER_ROUTE_PATHS.has(basePath) &&
            !navOverrides[basePath]?.hidden && allowed(item) &&
            searchableNames.some((title) => title.includes(needle));
        })
        .map((item) => ({
          ...item,
          title: navOverrides[item.url.split("#")[0]]?.title?.trim() || item.title,
        })),
    })).filter((group) => group.items.length);
  }, [isSuperOwner, totalCount, permissions, permissionsError, customItems, navOverrides, search]);

  // Flatten permission-filtered navigation into one simple app grid.
  const items = useMemo(() => groups.flatMap((group) => group.items), [groups]);

  const tileTone = (url: string) => {
    if (url.startsWith("/hr/") || url === "/users" || url === "/users-admin") return "bg-gradient-to-br from-fuchsia-500 to-purple-600";
    if (url === "/inventory" || url.startsWith("/inventory/") || url === "/products" || url === "/categories") return "bg-gradient-to-br from-emerald-500 to-green-600";
    if (url === "/purchases" || url === "/suppliers") return "bg-gradient-to-br from-violet-500 to-purple-600";
    if (url === "/kitchen" || url === "/tables") return "bg-gradient-to-br from-orange-400 to-amber-500";
    if (url === "/reports" || url === "/audit-logs" || url === "/health") return "bg-gradient-to-br from-cyan-500 to-blue-600";
    if (url === "/ads" || url === "/promotions") return "bg-gradient-to-br from-rose-500 to-pink-600";
    if (url === "/settings" || url === "/admin" || url === "/owner-center") return "bg-gradient-to-br from-blue-600 to-indigo-700";
    if (url === "/expenses" || url === "/cash-sessions" || url === "/sales" || url === "/pos") return "bg-gradient-to-br from-sky-500 to-blue-600";
    if (url === "/companies" || url === "/branches" || url === "/departments") return "bg-gradient-to-br from-teal-500 to-emerald-600";
    return "bg-gradient-to-br from-indigo-500 to-blue-700";
  };

  return (
    <div className="app-launcher-root relative" ref={launcherRef}>
      <Button type="button" variant="outline" size="icon" title="التطبيقات" aria-label="فتح التطبيقات" className="app-launcher-trigger h-10 w-10 shrink-0 rounded-xl border-[#dce5f3] bg-white text-[#174b91] shadow-sm transition hover:border-[#174b91] hover:bg-blue-50" aria-expanded={open} onClick={() => setOpen((value) => !value)}>
        <LayoutGrid className="h-[18px] w-[18px]" />
      </Button>
      {open && (
        <div className="app-launcher-panel absolute right-0 top-full z-50 mt-2 max-h-[min(78dvh,680px)] w-[min(94vw,560px)] max-w-[calc(100vw-1rem)] overflow-y-auto overscroll-contain rounded-2xl border border-slate-200 bg-popover p-3 text-popover-foreground shadow-2xl ring-1 ring-black/5 sm:p-4" dir="rtl">
          <div className="mb-3 flex items-center justify-between">
            <div>
              <h2 className="text-base font-bold text-[#173b67]">التطبيقات</h2>
              <p className="text-[11px] text-muted-foreground">اختر التطبيق الذي تريد فتحه</p>
            </div>
            <Button type="button" variant="ghost" size="icon" className="h-8 w-8 rounded-full" aria-label="إغلاق لوحة التطبيقات" onClick={() => { setOpen(false); setSearch(""); }}>
              <X className="h-4 w-4" />
            </Button>
          </div>
          <div className="mb-4 flex items-center gap-2">
            <Search className="h-4 w-4 text-muted-foreground" />
            <Input autoFocus value={search} onChange={(event) => setSearch(event.target.value)} placeholder="ابحث عن تطبيق..." aria-label="البحث عن تطبيق" />
          </div>
          {permissionsError ? <p role="alert" className="p-3 text-sm text-destructive">تعذر تحميل صلاحيات التطبيقات.</p> :
            permissionsLoading && !isSuperOwner ? <p className="p-3 text-sm text-muted-foreground">جارٍ التحقق من الصلاحيات...</p> :
            items.length ? (
              <div className="grid grid-cols-3 gap-3 sm:grid-cols-4 sm:gap-4">
                {items.map((item) => (
                  <Link key={item.url} to={item.url as any} onClick={() => { setOpen(false); setSearch(""); }} className="flex min-h-[108px] flex-col items-center justify-center gap-2 rounded-2xl border border-slate-200/80 bg-white px-2 py-3 text-center shadow-sm transition hover:-translate-y-0.5 hover:border-[#d6ad55]/70 hover:shadow-md focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
                    <span className={`grid h-12 w-12 place-items-center rounded-2xl text-white shadow-md ring-1 ring-black/5 ${tileTone(item.url)}`}>
                      <item.icon className="h-6 w-6" strokeWidth={2.2} />
                    </span>
                    <span className="line-clamp-2 text-xs font-bold leading-5 text-[#173b67]">{item.title}</span>
                  </Link>
                ))}
              </div>
            ) : <p className="p-4 text-center text-sm text-muted-foreground">{search.trim() ? "لا توجد نتائج مطابقة لبحثك." : "لا توجد تطبيقات متاحة لحسابك حالياً."}</p>}
        </div>
        </div>
      )}
    </div>
  );
}
