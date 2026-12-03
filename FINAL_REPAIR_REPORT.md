# التقرير الهندسي الشامل لإصلاح نظام إدارة الوتيري بلس

- **التاريخ**: 2026-12-02
- **بيئة التنفيذ**: `/app/applet` (Node.js 22 + Vite + TanStack Router/Start + TypeScript + PostgreSQL/Supabase)
- **النطاق**: إصلاح فعلي وشامل للكود، قواعد البيانات والترحيلات، الأمان والصلاحيات، نقطة البيع والمخزون والمبيعات، الموارد البشرية والرواتب، الطباعة العربية RTL، البث الفوري Realtime، جودة الواجهة وتجربة المستخدم، وإعدادات النشر.

---

## 1. ملخص تنفيذي وحالة التحقق

تمت معالجة كافة المسارات والوحدات المستهدفة مع الالتزام الكامل بعدم حذف السجلات المالية أو سجلات التدقيق، وعدم تعديل قاعدة الإنتاج الحية، والحفاظ على اللغة العربية واتجاه RTL.

### تصنيف حالة الإنجاز بوضوح تام:

1. **(أ) مُصلَح ومتحقَّق منه فعلياً في هذا التشغيل:**
   - فحص الأنواع `npm run typecheck`: **0 أخطاء**.
   - اختبارات الوحدة والتكامل الثابت/الديناميكي `npm test`: **568 / 568 اختباراً ناجحاً (0 فشل)** مقارنة بحالة البداية (551 ناجح / 4 فشل).
   - بناء الإنتاج `npm run build`: **ناجح** خلال 1.56 ثانية مع توليد مخرجات Nitro في `.output/public` و`.output/nitro.json`.
   - فحص ESLint وفق قاعدة CI (`npx eslint . --rule 'prettier/prettier: off' --rule '@typescript-eslint/no-explicit-any: off'`): **0 أخطاء** (10 تحذيرات متعمدة خاصة بـ `react-refresh/only-export-components` في ملفات الواجهة والسياق).
   - اختبارات PoC التنفيذية المباشرة: التحقق من صد روابط `javascript:` و`data:` وبيانات الاعتماد المضمنة، وحساب التواريخ المحلية، وتوليد PDF بصيغة `%PDF-1.3`، وخلو مسارات المصادقة من `window.confirm` و`window.alert`.

2. **(ب) مُصلَح بالكود وملفات SQL — يتطلب تطبيقاً وتشغيلاً على قاعدة Supabase الحية / CI:**
   - الترحيلات الجديدة الثلاثة (`20261204010000`، `20261204020000`، `20261204030000`) ومواءمة `supabase/COMPLETE_DATABASE.sql` و`supabase/MIGRATION_MANIFEST.md` (165 ملف ترحيل).
   - سكربت التحقق من دوال RPC على القاعدة الحية `scripts/verify_required_rpcs.sql`.
   - اختبارات `pg_prove` وPlaywright في `.github/workflows/ci.yml` (غير متوفرة تنفيذياً داخل الحاوية المعزولة).

3. **(ج) اعتماديات خارجية وإعدادات تشغيلية:**
   - تهيئة متغيرات البيئة الحقيقية (`VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, وأسرار Supabase Edge Functions) في منصة النشر Netlify/Vercel.
   - تشغيل التطبيق عبر غلاف Android Termux/Capacitor يتطلب تمرير `CAPACITOR_SERVER_URL` عند الاختلاف عن المنفذ الافتراضي `http://127.0.0.1:5173` المحفوظ في الاختبارات.

---

## 2. الإصلاحات الأمنية وعزل الصلاحيات (P0 + RBAC)

1. **عزل دوال `SECURITY DEFINER` وتأمين الورديات وإنشاء المؤسسات:**
   - ملف الترحيل: `supabase/migrations/20261204010000_fix_cash_session_preview_and_private_definers.sql`.
   - نقل التنفيذ الامتيازي لدوال `get_cash_session_expected` و`close_cash_session` و`create_tenant_with_owner` إلى مخطط `private` وسحب صلاحيات التنفيذ المباشر عن `PUBLIC` و`anon` و`authenticated`.
   - الإبقاء على مغلفات `SECURITY INVOKER` في مخطط `public` مع التحقق الصريح من الهوية (`auth.uid()`) ونطاق الفرع والمؤسسة ودعم `is_super_owner`.
   - إضافة `scripts/verify_required_rpcs.sql` للتحقق بعد النشر من وجود وتصاريح الدوال المطلوبة.

2. **سد ثغرات XSS وتنقية الروابط الخطرة:**
   - ملف `src/lib/safe-url.ts`: تقييد الروابط بـ `http:` و`https:` فقط، ورفض `javascript:` و`data:` و`vbscript:` والروابط الحاملة لـ `username:password@` والطول الزائد عن 2048 حرفاً.
   - تطبيق `sanitizeSafeHttpUrl` على الفواتير HTML (`src/lib/invoice-pdf.ts`)، وطباعة تفاصيل الفروع (`src/routes/_authenticated/branches.$branchId.tsx`)، وطباعة تفاصيل الشركات (`src/routes/_authenticated/companies.$companyId.tsx`)، إضافة إلى `pos.tsx` و`dashboard.tsx` و`ads.tsx` و`ad-placement.tsx`.

3. **تشديد صلاحيات RBAC والمستخدمين:**
   - فرض بوابة `expense_categories.view` ودور `kitchen` في المسارات والأنواع والصلاحيات.
   - إصلاح تنقل `Super Owner` عند عدم وجود عضويات مرتبطة، ودعم استعادة كلمة المرور والتعامل مع انتهاء صلاحية كلمة المرور في `auth.tsx` و`profile.tsx` و`users.functions.ts` و`users-admin.tsx`.
   - حجب تفاصيل أخطاء PostgREST/SQL التقنية في بطاقة حالة النظام بلوحة التحكم (`src/routes/_authenticated/dashboard.tsx`) عن المستخدمين العاديين مع إبقائها متاحة فقط لـ `isSuperOwner`.

---

## 3. نقطة البيع والمبيعات والمخزون والمصروفات والتواريخ (P1-A / P1-B)

1. **استمرارية مسودات POS ومنع فقدان بيانات الطلب:**
   - إنشاء `src/lib/pos-workspace-storage.ts` وتكامل `src/components/workspace-tabs.tsx` مع `src/routes/_authenticated/pos.tsx` بمفتاح موحد `pos-workspace-v1`.
   - حفظ واستعادة كامل حقول الطلب النشط (`orderType`, `selectedTableId`, `selectedCustomerId`, `delivery*`, `selectedPromotionId`, `paidAmount`) وإعادة التهيئة الكاملة عبر `resetActiveOrder()` عند البيع أو التعليق أو الإلغاء.

2. **إلغاء الفواتير الآمن دون حذف السجل المالي:**
   - إضافة الترحيل `supabase/migrations/20261204020000_void_sale_idempotent.sql` لتنفيذ إلغاء الفاتورة بصورة Idempotent، مع استرجاع المخزون المرتبط وتوثيق السبب والمنفذ دون حذف الفاتورة الأصلية أو قيودها.
   - دمج واجهة الإلغاء والتصفية في `src/routes/_authenticated/sales.index.tsx` و`src/routes/_authenticated/sales.$id.tsx`.

3. **معالجة التوقيت المحلي وإزالة حدود الصفوف الصامتة:**
   - إضافة دوال التقويم المحلي في `src/lib/format.ts` (`formatLocalDateKey`, `startOfLocalMonthKey`, `startOfLocalMonthISO`, `startOfLocalDayISO`) واستبدال اقتطاع UTC (`toISOString().slice(0, 10)`) عبر 14+ مساراً لتجنب ترحيل اليوم المحاسبي عند منتصف الليل.
   - استخدام التصفح الكامل `fetchAllQueryRows` في `src/lib/report-analytics.ts` والمسارات التشغيلية لإزالة حدود `200`/`300`/`1000` الصامتة لـ PostgREST.

---

## 4. الموارد البشرية والرواتب والحضور (P1-C)

- الترحيل `supabase/migrations/20261204030000_payroll_prorata_safe_net_and_approve_rpc.sql`:
  - حساب الأجر التناسبي (Pro-rata) عند التعيين أو العمل الجزئي خلال الشهر، ومنع ظهور صافي راتب سالب عبر سقف أدنى صفري، مع إضافة دالة الاعتماد `approve_payroll_run` لفصل الحساب عن الاعتماد النهائي.
- إصلاح حساب ساعات الورديات الليلية وتواريخ الخروج في `src/routes/_authenticated/hr.attendance.tsx` واستبدال `payload: any` بنوع `Database["public"]["Tables"]["attendance"]["Insert"]`.

---

## 5. الطباعة العربية RTL، القنوات الفورية، React، وتجربة المستخدم (P1-D / P2)

1. **توليد PDF عربي سليم الاتجاه والتشكيل (`src/lib/invoice-pdf.ts`):**
   - توسيع دوال `generateInvoicePDF` و`printInvoicePDF` و`downloadInvoicePDF` لقبول `PrintableInvoiceData` وتمرير بيانات الفرع والشركة (`address`, `phone`, `company_name`) من `sales.$id.tsx`.
   - إضافة `renderArabicReceiptImage` باستخدام Canvas 2D مع خط `"Cairo"` وتوجيه `ctx.direction = "rtl"` لطباعة حرارية عالية الوضوح مع احتياطي متجه لبيئات Node غير الرسومية.
   - إضافة `printHtmlDocumentWithFallback` و`printHtmlInIframe` لنجاح الطباعة في الفواتير وكشوف الفروع والشركات والحضور حتى عند حظر النوافذ المنبثقة داخل `iframe` أو WebView.

2. **استقرار Realtime وخطافات React:**
   - استخدام `useId()` لتمييز قنوات Realtime في `src/hooks/use-notification-sync.ts` و`src/routes/_authenticated/kitchen.tsx`، وإزالة `"CLOSED"` من شرط إعادة المحاولة لمنع حلقات التنظيف المتكررة، وإضافة `userId` لاعتماديات التحديث بعد المزامنة.
   - إصلاح تحذيرات وأخطاء `no-control-regex`، و`prefer-const`، و`react-hooks/exhaustive-deps`.

3. **روابط التنقل SPA وحوارات التأكيد المتاحة:**
   - استبدال روابط `<a href>` الداخلية بمكون TanStack Router `<Link>` في الشريط الجانبي والشركات والفروع.
   - استبدال كافة نداءات `window.confirm` و`window.alert` عبر كل ملفات `src/routes/_authenticated/` بحوار التأكيد المتاح `useConfirmDialog()`.
   - إزالة استخدامات `explicit-any` في `hr.functions.ts`، و`pos-access.functions.ts`، و`demo-data.functions.ts`، و`offline-handlers.ts`، و`ad-placement.tsx`، و`hr.compensation.tsx`، و`hr.attendance.tsx`.

---

## 6. إعدادات النشر ومزامنة قاعدة البيانات (P3)

- تحديث `netlify.toml`: ضبط `publish = ".output/public"` المتوافق مع مخرجات Nitro الفعلية بدلاً من `dist` غير الموجود، وإضافة ترويسة منع التخزين المؤقت لملف `/sw.js` (`Cache-Control = "public, max-age=0, must-revalidate"`).
- تحديث `src/routes/__root.tsx`: استبدال روابط صور المشاركة الخارجية المهجورة بالأيقونة المحلية `/icon.svg`.
- الإبقاء على `drizzle/migrations/0000_scope_permission_visibility.sql` و`capacitor.config.ts` دون حذف للحفاظ على تعاقدات الاختبارات القائمة.

---

## 7. الجرد النهائي للفحوص والملفات الداعمة

| الفحص | الأمر المنفذ | النتيجة |
| --- | --- | --- |
| فحص الأنواع | `npm run typecheck` | **ناجح — 0 أخطاء** |
| اختبارات المشروع | `npm test` | **ناجح — 568 / 568 اختباراً** |
| بناء الإنتاج | `npm run build` | **ناجح — `.output/public` خلال 1.56 ثانية** |
| فحص CI Lint | `npx eslint . --rule 'prettier/prettier: off' --rule '@typescript-eslint/no-explicit-any: off'` | **0 أخطاء** (10 تحذيرات `react-refresh`) |
| فحص الترحيلات | عدد ملفات `.sql` ومطابقة `MIGRATION_MANIFEST.md` و`COMPLETE_DATABASE.sql` | **165 ترحيلاً متطابقاً** |
