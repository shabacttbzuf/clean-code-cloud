# التقرير الهندسي النهائي وضمان الجودة — إدارة الوتيري بلس

- **التاريخ**: 2026-12-04
- **الفرع المستهدف**: `main` (`shabacttbzuf/clean-code-cloud`)
- **المكدس التقني**: React 19 + TanStack Start / Router / Query + Nitro + TypeScript + PostgreSQL / Supabase + Tailwind CSS v4 + Capacitor

---

## 1. الخلاصة التنفيذية وتقييم الجاهزية الإنتاجية

تم فحص الشيفرة البرمجية، الترحيلات، الاختبارات الآلية، إعدادات النشر، ومخرجات البناء، وإصلاح الأعطال التي أعاقت خط أنابيب التكامل المستمر (CI) ومواءمة مركز صحة النظام:

- **الجاهزية داخل بيئة الكود والتحقق المحلية**: **ناجح بالكامل** — فحص الأنواع (`typecheck`) خالٍ من الأخطاء، جميع ملفات التعديل مطابقة لقواعد ESLint وPrettier، حزمة الاختبارات (`584 / 584`) ناجحة دون تخطٍ، وبناء الإنتاج (`.output/`) مكتمل وخالٍ من الأسرار المسربة.
- **الحكم النهائي للإطلاق التجاري الفعلي**: **جاهز برمجياً مع شروط إطلاق خارجية إلزامية** — نظراً لعدم توفر `.git` أو مثيل Docker/Supabase حي في بيئة التشغيل الحالية، يلزم قبل فتح الإنتاج الفعلي للمستخدمين:
  1. دفع التعديلات إلى `main` واجتياز دورة GitHub Actions الكاملة (بما في ذلك `Playwright E2E` و`supabase db reset --local` و`supabase test db` و`Android APK`).
  2. مواءمة ترحيلات قاعدة البيانات (`166` ترحيلاً) على بيئة **Staging** مستنسخة من نسخة احتياطية قبل أي تطبيق على قاعدة البيانات الإنتاجية.
  3. تفعيل حماية كلمات المرور المسربة في لوحة Supabase Auth وإتمام اختبار الاستعادة من النسخ الاحتياطي.

---

## 2. المشكلات المكتشفة والإصلاحات المنفذة

### أ) إصلاح فشل GitHub Actions (Run #4083 / Workflow Run `47237775599` على `86431074`)
- **المشكلة**: فشل اختبار `tests/migration-snapshot-consistency.test.mjs` بسبب تسجيل `165` ترحيلاً في `supabase/MIGRATION_MANIFEST.md` بينما يحتوي مجلد `supabase/migrations/` وملف اللقطة المجمعة `supabase/COMPLETE_DATABASE.sql` على `166` ترحيلاً (الناقص هو الترحيل الأخير `20261204040000_secure_payroll_rejection_actor_scope.sql`). وقد أدى هذا الإخفاق إلى تخطي مهام `Production build` و`Playwright` و`pgTAP` و`Android`.
- **الإصلاح**: تحديث `supabase/MIGRATION_MANIFEST.md` بإضافة الترحيل رقم `166` وضبط الإجمالي إلى **166 ترحيلاً**، وتم التحقق من تطابق المجلد والمانيفست واللقطة الكاملة نصياً وتنفيذياً.

### ب) إعادة توحيد وتحصين مركز صحة النظام والتدقيق الشامل (`/health`)
- **المشكلة**: تباين بين `src/routes/_authenticated/health.tsx` وبين الوحدات المساعدة `src/lib/system-health.ts` و`src/lib/health.functions.ts`، متضمناً محاولة كتابة مباشرة في `audit_logs` من المتصفح (وهو ما تم تقييده سابقاً لحماية سلامة سجلات التدقيق)، وأخطاء TypeScript/ESLint/Prettier، وتعبيرات غير دقيقة في بعض اختبارات `tests/system-health-center.test.mjs`.
- **الإصلاح**:
  - ربط `/health` بـ 3 دوال خادم مصادق عليها (`verifyHealthAuditScope`, `getHealthScanHistory`, `recordHealthScanResult`) عبر `@tanstack/react-start` بدلاً من أي إدراج مباشر في `audit_logs` من المتصفح.
  - اعتماد مصفوفة الفحوصات الموحدة (23 فحص متصفح حياً + 3 فحوصات خادم/CLI صريحة لا تُحتسب نجاحاً آلياً داخل المتصفح: `srv_pgtap_suite`, `srv_playwright_e2e`, `srv_bundle_secret_grep`).
  - تشغيل الفحوصات بتزامن مضبوط (`runWithBoundedConcurrency`) مع `AbortController` للإلغاء الفوري وإيقاف الفحص تلقائياً عند مغادرة الصفحة، وعدم احتساب الفحوصات الملغاة أو المعلقة كفحوصات ناجحة.
  - إضافة فحص `/auth/v1/health` بمهلة زمنية محددة، ومعالجة صريحة لأخطاء التحقق من المستخدم (`userError`)، ومقارنة نتائج الفحص الحالي بآخر فحص محفوظ، وتنقية المخرجات والتقارير من أي رموز JWT أو بيانات اعتماد (`redactSensitiveText`).
  - صياغة أوصاف أمنية دقيقة لا تدّعي إثبات عزل المؤسسات أو تفعيل RLS أو فحص شيفرة JavaScript المبنية من داخل المتصفح وحده.
  - تحديث `tests/system-health-center.test.mjs` وتطبيق تنسيق `Prettier` المعتمد في CI.

---

## 3. ملخص نتائج المراجعة الشاملة لقطاعات النظام

### 1) الأمان وعزل الصلاحيات والشركات والفروع
- **حماية المالك الرئيسي والتسجيل الأولي**: التحقق العالمي يمر عبر RPC `get_super_owner_status`، بينما تظل إدارة المالكين محصورة ضمن مسار `/admin` المحمي من الخادم والواجهة ودالة `bootstrap-first-super-owner` السحابية.
- **منع تصعيد الصلاحيات وتعيين الأدوار**: دوال `users.functions.ts` و`pos-access.functions.ts` و`enterprise.functions.ts` وترحيلات `20261130203911` و`20261201120000` تحصر تعديل الأدوار والاستثناءات داخل نطاق الشركة والفرع، وتمنع مساواة أو تعديل صلاحيات المالك الرئيسي أو تجاوز نطاق المدير الفرعي.
- **حماية الأسرار في الواجهة الأمامية**: البحث في `src/` و`public/` ومخرجات `.output/` أثبت خلوها التام من أي مفاتيح خدمة (`service_role`) أو متغيرات بيئية سرية بـ `VITE_`.

### 2) النزاهة المالية والمخزنية والرواتب (ERP / POS)
- **نقاط البيع والمرتجعات والإلغاء**: تنفيذ المبيعات والعروض (`create_pos_order_idempotent` / `create_pos_order_with_promotion_idempotent`)، الاسترداد (`create_sale_refund_idempotent`)، وإلغاء الفواتير (`void_sale_idempotent`) يتم ذرياً عبر دوال الخادم `private.* SECURITY DEFINER` المغلفة بدوال `public.* SECURITY INVOKER` مع مفاتيح عدم التكرار وأقفال الصفوف واستعادة المخزون.
- **الجلسات النقدية**: محمية بقيود قاعدة البيانات (`ux_cash_sessions_one_open_per_cashier` و`trg_cash_sessions_active_branch`) وسياسات تقييد الشركة ومعاينة الرصيد المتوقع عبر الخادم (`get_cash_session_expected`, `close_cash_session`).
- **المشتريات والموردون والمصروفات والرواتب**: جميعها تعمل عبر RPCs ذرية تحفظ السجل المالي وتمنع الحذف المباشر للسجلات المحاسبية (`20261130204102`, `20261201040000`, `20261201180000`) وتحافظ على أثر مسيرات الرواتب المرفوضة والمدفوعة (`20261204030000`, `20261204040000`).

### 3) قاعدة البيانات وتكامل الترحيلات
- **التطابق التام للقطات**: **166 / 166** ملف ترحيل في `supabase/migrations/` مطابقة بالكامل في `supabase/MIGRATION_MANIFEST.md` و`supabase/COMPLETE_DATABASE.sql`.
- **المواءمة المطلوبة قبل الإنتاج**:
  - مراجعة التفاوت التاريخي الموثق في `docs/PRODUCTION_MIGRATION_RECONCILIATION_2026-11-28.md`.
  - التحقق من تطبيق الترحيلات الـ 29 الأحدث (`20261128000100` إلى `20261204040000`) على بيئة Staging من نسخة احتياطية حديثة قبل التنفيذ على الإنتاج، ومراعاة أن `20261130194848` و`20261130203911` و`20261130204102` موثقة كإصلاحات طبقت منفرداً، وأن `supabase/manual/repair_supabase_admin_default_privileges.sql` يظل سكربت صيانة يدوياً يتطلب صلاحية `supabase_admin`.

### 4) إعدادات النشر والبناء والتطبيق الجوال
- **`package.json` و`vite.config.ts`**: متوافقة مع `TanStack Start` + `Nitro` (`vite build` ينتج `.output/public` و`.output/server/index.mjs`).
- **`vercel.json` و`netlify.toml`**: مضبوطتان بشكل صحيح لإعادة التحقق الفوري من `/sw.js` (`Cache-Control: public, max-age=0, must-revalidate`) ودعم النشر الكامل (`framework: "tanstack-start"` على Vercel و`.output/public` على Netlify).
- **`capacitor.config.ts`**: آمنة للإنتاج؛ تسمح بالـ HTTP غير المشفر حصراً لعناوين loopback المحلية (`127.0.0.1` / `localhost`) وترفض أي عنوان HTTP خارجي مع تعطيل المحتوى المختلط (`allowMixedContent: false`).

---

## 4. مصفوفة التحقق الفعلية بعد آخر تعديل

| الفحص | البيئة | النتيجة الفعلية |
|---|---|---|
| `npm run typecheck` (`tsc --noEmit`) | بيئة التحقق المحلية | ناجح (0 أخطاء) |
| `npx eslint` على الملفات المعدلة (مع Prettier) | بيئة التحقق المحلية | ناجح (0 أخطاء، 0 تحذيرات) |
| `npx eslint src` (باستثناء Prettier / `any`) | بيئة التحقق المحلية | ناجح (0 أخطاء؛ 10 تحذيرات `react-refresh` سابقة في مكونات UI عامة فقط) |
| `npm test` (`node --experimental-strip-types --test tests/*.test.mjs`) | بيئة التحقق المحلية | **584 / 584** نجاحاً (0 فشل، 0 متخطى) |
| `npm run build` (`vite build`) | بيئة التحقق المحلية | ناجح؛ تم توليد `.output/public` و`.output/server/index.mjs` |
| فحص خلو حزمة `.output/` من أسرار `service_role` أو `sb_secret_` | بيئة التحقق المحلية | ناجح (0 تطابقات) |
| Playwright E2E + `supabase test db` (pgTAP) + Android APK | GitHub Actions (`main`) | **مؤجل حتى الدفع** لعدم وجود `.git` أو Docker/Supabase محلي في بيئة التشغيل المعزولة |
| مواءمة الترحيلات واختبارات العزل الحي + استعادة النسخة الاحتياطية | بيئة Staging / Supabase | **إلزامي قبل الإطلاق التجاري** (دون تنفيذ أي ترحيل مباشر على الإنتاج) |
