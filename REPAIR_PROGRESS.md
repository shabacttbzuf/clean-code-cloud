# سجل تقدم الإصلاح — نظام إدارة الوتيري بلس

- **التاريخ**: 2026-12-02
- **مسار العمل**: `/app/applet`
- **حالة البداية**:
  - `npm run typecheck`: ناجح (0 أخطاء)
  - `npm test`: 551 نجاح / 4 فشل (`tests/migration-snapshot-consistency.test.mjs`، حالتان في `tests/security-phase-1-migration.test.mjs`، حالة في `tests/p1-security-regressions.test.mjs`)
  - `npx eslint .`: 9,614 مشكلة (9,596 خطأ، 18 تحذيراً)

## سجل المراحل
- [x] **المرحلة 1**: إنشاء ملفات التتبع والاستئناف وفحص خط الأساس الدقيق للمشروع.
- [x] **المرحلة 2 (P0)**: إصلاح أمان `get_cash_session_expected` و`close_cash_session` و`create_tenant_with_owner` (حصر `SECURITY DEFINER` في `private` مع مغلفات `SECURITY INVOKER` في `public` + دعم `is_super_owner`)، ومزامنة `COMPLETE_DATABASE.sql` و`MIGRATION_MANIFEST.md` (165 ترحيلاً)، وسد ثغرة XSS عبر `sanitizeSafeHttpUrl`، وإصلاح الاختبارات الأربعة الفاشلة، وإضافة `scripts/verify_required_rpcs.sql`.
- [x] **المرحلة 3 (POS)**: حفظ واستعادة كامل حقول المسودات في `pos.tsx` (`orderType`, `selectedTableId`, `selectedCustomerId`, `delivery*`, `selectedPromotionId`, `paidAmount`)، وتوحيد مفتاح `pos-workspace-v1` مع `workspace-tabs.tsx`، وتنظيف الحالة بالكامل عند الإلغاء/التعليق/البيع، وإضافة طباعة بديلة عبر `iframe` عند حظر `window.open`.
- [x] **المرحلة 4 (المخزون/المشتريات/المصروفات/التواريخ/الفواتير)**: إزالة حدود `200`/`300`/`1000` الصامتة عبر `fetchAllQueryRows`، إصلاح التوقيت المحلي (`formatLocalDateKey`, `startOfLocalMonthKey`, `startOfLocalDayISO`)، وإضافة `void_sale_idempotent` (`20261204020000_void_sale_idempotent.sql`) مع واجهة الإلغاء والتصفية في `sales.index.tsx` و`sales.$id.tsx`.
- [x] **المرحلة 5 (HR/الرواتب/الصلاحيات/المستخدمون)**: إصلاح Pro-rata وصافي الراتب السالب و`approve_payroll_run` (`20261204030000_payroll_prorata_safe_net_and_approve_rpc.sql`) وتوقيت الحضور، وبوابات الصلاحيات (`expense_categories.view`) ودور `kitchen` و`users-admin.tsx` و`auth.tsx` (استعادة كلمة المرور) وSuper Owner بدون عضويات.
- [x] **المرحلة 6 (PDF/React/Realtime/Cleanup)**: دعم العربية RTL في `invoice-pdf.ts` (`renderArabicReceiptImage` عبر Canvas 2D + Cairo + التحقق بـ `sanitizeSafeHttpUrl` + `printHtmlDocumentWithFallback`)، عزل قنوات Realtime بـ `useId()` وإلغاء حلقة `"CLOSED"` في `use-notification-sync.ts` و`kitchen.tsx`، إصلاح كافة أخطاء ESLint غير المتعلقة بـ Prettier (`no-control-regex`, `prefer-const`, `react-hooks/exhaustive-deps`)، استبدال `<a href>` بـ `<Link>` في الشريط الجانبي والفروع والشركات، استبدال جميع نداءات `window.confirm` بـ `useConfirmDialog()`، تنقية رسائل الأخطاء التقنية في `dashboard.tsx` لغير Super Owner، وإزالة `explicit-any` في عدة وحدات أساسية.
- [x] **المرحلة 7 (النشر والتحقق النهائي)**: تحديث `netlify.toml` (`publish = ".output/public"` + ترويسة `/sw.js`) وتحديث صور `og:image`/`twitter:image` في `src/routes/__root.tsx` إلى `/icon.svg`، وإضافة اختبارات `tests/invoice-pdf-rtl-and-realtime.test.mjs`، وتشغيل `typecheck` و`test` و`build` و`eslint` وفحوص PoC.
- [x] **المرحلة 8**: كتابة `walkthrough.md` و`FINAL_REPAIR_REPORT.md` وتحديث وثائق المتابعة النهائية.

## نتائج التحقق النهائية
- `npm run typecheck`: **ناجح (0 أخطاء)**
- `npm test`: **568 / 568 ناجح (0 فشل)**
- `npm run build`: **ناجح** (Vite + Nitro إلى `.output/public` خلال 1.56 ثانية)
- `npx eslint . --rule 'prettier/prettier: off' --rule '@typescript-eslint/no-explicit-any: off'`: **0 أخطاء** (10 تحذيرات `react-refresh/only-export-components` فقط، متطابق مع أمر CI)
- `npx eslint .`: 9,965 خطأ (منها 9,731 أخطاء تنسيق Prettier و234 `no-explicit-any` في الملفات غير المشمولة بالتعديل أو المتروكة في `.github/workflows/ci.yml`) + 10 تحذيرات.

## آخر نقطة توقف
- **الحالة**: مكتمل في مساحة العمل وجاهز لتطبيق الترحيلات الثلاثة الجديدة على Supabase الحي وتشغيل اختبارات المتصفح/pgTAP في بيئة CI.
