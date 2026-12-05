# تعليمات التسليم واستئناف النشر — إدارة الوتيري بلس

- **المشروع**: إدارة الوتيري بلس (ERP / POS متعدد الشركات والفروع)
- **المستودع الرسمي**: `https://github.com/shabacttbzuf/clean-code-cloud`
- **الفرع المستهدف**: `main` (ممنوع إنشاء فروع جديدة أو تنفيذ Force Push أو تعديل سجل Git المنشور)
- **حالة بيئة التحقق الحالية**: جميع الفحوصات المتاحة محلياً بعد آخر تعديل اجتازت بنجاح (انظر `FINAL_REPAIR_REPORT.md`).

---

## 1. الملفات المعدلة والمُحدّثة في هذه المرحلة

| الملف | الغرض من التعديل |
|---|---|
| `supabase/MIGRATION_MANIFEST.md` | إضافة الترحيل رقم 166 (`20261204040000_secure_payroll_rejection_actor_scope.sql`) لمطابقة `supabase/migrations/` و`supabase/COMPLETE_DATABASE.sql` |
| `src/routes/_authenticated/health.tsx` | إعادة ربط مركز صحة النظام بدوال الخادم الآمنة، إزالة الإدراج المباشر في `audit_logs` من المتصفح، دعم `AbortController`، وإصلاح أخطاء TypeScript/Prettier/ESLint |
| `src/lib/system-health.ts` | تطبيق تنسيق Prettier المعتمد في CI مع الإبقاء على مصنفات الأخطاء وCI وتقارير الفحص |
| `src/lib/health.functions.ts` | تطبيق تنسيق Prettier المعتمد في CI مع حفظ وسرد سجل التدقيق عبر الخادم |
| `tests/system-health-center.test.mjs` | تحديث اختبارات الوحدة والتكامل لمركز صحة النظام لمطابقة السلوك الفعلي والتنسيق المعتمد |
| `REPAIR_PROGRESS.md` | توثيق مراحل الإصلاح الفعلية |
| `REPAIR_HANDOFF.md` | توثيق خطوات التسليم والنشر ومواءمة قاعدة البيانات |
| `FINAL_REPAIR_REPORT.md` | التقرير الهندسي النهائي المحدّث وتقييم الجاهزية الإنتاجية |

---

## 2. خطوات الرفع إلى GitHub من جهاز المطور (بسبب غياب `.git` في بيئة التشغيل المعزولة)

بيئة التشغيل الحالية (`/app/applet`) لا تحتوي على مجلد `.git`؛ لذلك يجب نسخ/مزامنة الملفات المعدلة المذكورة أعلاه إلى نسخة المستودع المحلية على جهاز العمل أو CI ثم تنفيذ الأوامر التالية على الفرع `main`:

```bash
git status
git diff --stat
git add supabase/MIGRATION_MANIFEST.md \
  src/routes/_authenticated/health.tsx \
  src/lib/system-health.ts \
  src/lib/health.functions.ts \
  tests/system-health-center.test.mjs \
  REPAIR_PROGRESS.md \
  REPAIR_HANDOFF.md \
  FINAL_REPAIR_REPORT.md
git commit -m "fix(ci,health): reconcile migration manifest 166 and harden system health center"
git push origin main
```

---

## 3. قائمة مواءمة قاعدة البيانات قبل النشر الإنتاجي (إلزامي — لا يُنفذ على الإنتاج مباشرة)

> **تنبيه حرج**: لا تنفذ `supabase db push` أو تعديلات schema مباشرة على مشروع Supabase الإنتاجي قبل إتمام المواءمة والنسخ الاحتياطي والتحقق على بيئة Staging معزولة.

1. **المرجع الأساسي للتفاوت التاريخي**:
   - راجع `docs/PRODUCTION_MIGRATION_RECONCILIATION_2026-11-28.md` (وثّق تفاوت 139 ترحيلاً في `main` مقابل 117 مسجلة سابقاً على الإنتاج، مع إجراءات `migration list` والفحص غير التدميري من نسخة احتياطية).
2. **الترحيلات الـ 29 الأحدث (من `20261128` حتى `20261204040000` — ليصل الإجمالي إلى 166 ترحيلاً)**:
   - `20261128000100_harden_expense_payroll_table_grants.sql`
   - `20261128000200_harden_public_api_role_grants.sql`
   - `20261130194848_optimize_notification_reads_rls_initplan.sql` *(مسجل ضمن الإصلاحات المطبقة منفرداً في سجل المانيفست)*
   - `20261130203911_permission_override_target_role_security_gates.sql` *(مسجل ضمن الإصلاحات المطبقة منفرداً في سجل المانيفست)*
   - `20261130204102_prevent_direct_expense_deletion.sql` *(مسجل ضمن الإصلاحات المطبقة منفرداً في سجل المانيفست)*
   - `20261201010000_harden_purchase_rpc_numeric_and_supplier_validation.sql`
   - `20261201020000_allow_payroll_rerun_after_rejection.sql`
   - `20261201030000_atomic_payroll_generation.sql`
   - `20261201040000_protect_financial_history_from_delete.sql`
   - `20261201050000_enforce_pos_sale_create_permission.sql`
   - `20261201060000_pos_purchase_idempotency.sql`
   - `20261201070000_allow_tenant_owner_branch_creation.sql`
   - `20261201080000_preserve_rejected_payroll_history.sql`
   - `20261201090000_idempotent_refunds_and_purchase_returns.sql`
   - `20261201100000_idempotent_expense_creation.sql`
   - `20261201110000_customer_payment_idempotency_fingerprint.sql`
   - `20261201120000_harden_branch_access_tenant_scope.sql`
   - `20261201130000_idempotent_supplier_payments.sql`
   - `20261201140000_private_idempotency_implementations.sql`
   - `20261201150000_validate_inventory_quantity_nonnegative.sql`
   - `20261201160000_validate_leave_request_constraints.sql`
   - `20261201170000_record_payroll_disbursements.sql`
   - `20261201180000_immutable_payroll_financial_history.sql`
   - `20261203010000_create_default_company_during_onboarding.sql`
   - `20261203020000_cash_session_expected_preview.sql`
   - `20261204010000_fix_cash_session_preview_and_private_definers.sql`
   - `20261204020000_void_sale_idempotent.sql`
   - `20261204030000_payroll_prorata_safe_net_and_approve_rpc.sql`
   - `20261204040000_secure_payroll_rejection_actor_scope.sql`
3. **السكربت اليدوي لصلاحيات الدور الإداري**:
   - `supabase/manual/repair_supabase_admin_default_privileges.sql` يتطلب عضوية `supabase_admin` (والتي قد لا تتوفر في الصلاحيات العادية)، ويُنفذ فقط في بيئة تملك هذه العضوية عند الضرورة بعد مراجعة تحذيرات `20261128000200`.

---

## 4. المتطلبات المتبقية خارج بيئة التشغيل المعزولة قبل الإطلاق التجاري

1. **إعادة تشغيل GitHub Actions بالكامل على `main`** بعد الدفع والتحقق من نجاح جميع المهام:
   - `ESLint`, `Typecheck`, `Tests`, `Production build`, `Playwright E2E (offline & responsive)`, `supabase db reset --local`, `supabase test db` (pgTAP), وبناء حزمة Android APK.
2. **التحقق الحي على بيئة Staging مستنسخة من نسخة احتياطية للإنتاج**:
   - تطبيق ومواءمة جدول `supabase_migrations.schema_migrations` والتحقق من عدم وجود تعارض أو فشل قيود على البيانات الفعلية.
   - تنفيذ اختبارات عزل JWT متعددة المستأجرين والشركات والفروع عبر Supabase Auth الفعلي.
   - إجراء تمرين استعادة نسخة احتياطية (Backup & Restore Drill) على مشروع تجريبي منفصل.
3. **إعدادات الأمان التشغيلية على لوحة Supabase Auth**:
   - تفعيل ميزة الحماية ضد كلمات المرور المسربة (Leaked Password Protection) كما ورد في تقرير التدقيق `docs/SECURITY_AUDIT_TASK_16.md`.
