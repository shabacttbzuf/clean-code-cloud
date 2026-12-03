# تعليمات استئناف العمل / التسليم النهائي — إدارة الوتيري بلس

- **اسم المشروع**: إدارة الوتيري بلس (Restaurant & Business ERP/POS SaaS)
- **موقع العمل الحالي**: `/app/applet` (بيئة Node.js 22 + npm؛ لا يتوفر `supabase` CLI أو `psql` أو `pg_prove` أو Playwright داخل الحاوية)
- **الحالة**: تم إتمام جميع مراحل الإصلاح (المرحلة 1 حتى المرحلة 8) واجتياز كافة اختبارات وحدة Node (`568/568`) و`tsc --noEmit` و`vite build` وESLint الخاص بـ CI (`0` أخطاء).

## الملفات المضافة والمعدلة الرئيسية
- **وثائق المتابعة والتقارير**:
  - `REPAIR_PROGRESS.md`
  - `REPAIR_HANDOFF.md`
  - `walkthrough.md`
  - `FINAL_REPAIR_REPORT.md`
- **ترحيلات وقاعدة بيانات**:
  - `supabase/migrations/20261204010000_fix_cash_session_preview_and_private_definers.sql`
  - `supabase/migrations/20261204020000_void_sale_idempotent.sql`
  - `supabase/migrations/20261204030000_payroll_prorata_safe_net_and_approve_rpc.sql`
  - `supabase/COMPLETE_DATABASE.sql`, `supabase/MIGRATION_MANIFEST.md` (165 ترحيلاً), `scripts/verify_required_rpcs.sql`, `src/integrations/supabase/types.ts`
- **منطق العمل والأمان والطباعة**:
  - `src/lib/safe-url.ts`, `src/lib/format.ts`, `src/lib/report-analytics.ts`, `src/lib/invoice-pdf.ts`, `src/lib/pos-workspace-storage.ts`, `src/lib/hr.functions.ts`, `src/lib/users.functions.ts`, `src/lib/pos-access.functions.ts`, `src/lib/demo-data.functions.ts`, `src/lib/offline-handlers.ts`, `src/lib/notification-links.ts`
- **المكونات والخطافات والمسارات**:
  - `src/components/ads/ad-placement.tsx`, `src/components/workspace-tabs.tsx`, `src/components/app-sidebar.tsx`
  - `src/hooks/use-active-tenant.ts`, `src/hooks/use-auth-session.ts`, `src/hooks/use-tenant.ts`, `src/hooks/use-notification-sync.ts`
  - `src/routes/__root.tsx`, `src/routes/auth.tsx`, وجميع مسارات `src/routes/_authenticated/*` المعنية (POS، المبيعات، المطبخ، الخزينة، الفروع، الشركات، المصروفات، المخزون، المشتريات، الرواتب والحضور والموظفين، المستخدمين، الإعلانات، الدعم، اللوحة الرئيسية، وبوابات التأكيد)
- **النشر والاختبارات**:
  - `netlify.toml` (`publish = ".output/public"` + `/sw.js` headers)
  - `tests/void-sale-and-pagination.test.mjs`, `tests/payroll-prorata-and-rbac.test.mjs`, `tests/invoice-pdf-rtl-and-realtime.test.mjs`، وتحديثات الاختبارات المرتبطة.

## الخطوات التالية المطلوبة في بيئة الإنتاج / CI
1. تطبيق الترحيلات الثلاثة الجديدة (`20261204010000`، `20261204020000`، `20261204030000`) على قاعدة Supabase المستهدفة بعد أخذ نسخة احتياطية (`supabase db push` أو أداة الترحيل المعتمدة).
2. تشغيل `scripts/verify_required_rpcs.sql` للتأكد من تسجيل كافة دوال RPC والصلاحيات على القاعدة الحية.
3. تشغيل اختبارات `pg_prove` و`playwright` في خط أنابيب CI الفعلي (`.github/workflows/ci.yml`).
4. التحقق من متغيرات البيئة في منصة الاستضافة (Netlify/Vercel) وعدم وجود أي مفاتيح خدمة داخل متغيرات `VITE_*`.
