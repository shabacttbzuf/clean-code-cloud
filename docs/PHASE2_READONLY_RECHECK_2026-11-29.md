# إعادة فحص المرحلة الثانية — 29 نوفمبر 2026

## النطاق وخط الأساس

- المستودع: `shabacttbzuf/clean-code-cloud`
- الفرع المرجعي: `main`
- رأس main وقت الفحص: `dc0cfecc71a02864242345a3dbeff50c1c5913f2`
- قاعدة Supabase: `elflszuqcznexrepblsz` — الحالة `ACTIVE_HEALTHY`، PostgreSQL 17.11.
- الفحص على قاعدة الإنتاج قراءة فقط؛ لم ينفذ أي DDL أو DML أو db push أو migration repair.
- آخر CI معروف على رأس main: Run `46195751934`، النتيجة SUCCESS، وجميع وظائفه مكتملة بنجاح.

## 1. مصالحة ترحيلات الإنتاج

| المؤشر | العدد |
|---|---:|
| ملفات SQL المحلية في `supabase/migrations` | 141 |
| سجلات Supabase البعيدة | 117 |
| أسماء محلية مطابقة بعد تطبيع الإصدار وفواصل UUID | 112 |
| أسماء محلية لا يقابلها اسم بعيد مطابق | 29 |
| أسماء بعيدة لا يقابلها ملف محلي مطابق | 5 |
| فرق العدد الصافي | 24 |

الأسماء المحلية غير المطابقة:

```
20261111000034_allow_super_owners_tenant_admin_rls
20261115000005_company_branch_creator_isolation
20261115000006_enforce_company_branch_rls
20261115000007_scope_cash_sessions_to_company
20261118000001_allow_company_members_to_read_assigned_company
20261120010000_secure_leave_decisions_and_deletion
20261125000100_offline_sync_kitchen_idempotency
20261125010000_granular_section_action_permissions
20261125020000_granular_marketing_rls_alignment
20261125030000_section_crud_permissions
20261125060000_audit_history_permission_reads
20261125070000_private_purchase_rpc_wrappers
20261125080000_permission_override_write_gates
20261125090000_sensitive_action_audit_triggers
20261125100000_prevent_direct_expense_deletion
20261125110000_prevent_product_history_deletion
20261126220000_inventory_adjustment_permission_and_branch_guard
20261127010000_fix_promotion_gift_eligibility_and_same_sku
20261127020000_ads_multi_branch_targeting_and_placements
20261127030000_notification_realtime_publication
20261127040000_low_stock_event_notifications
20261127040100_hr_leave_event_notifications
20261127040200_overdue_kitchen_order_notifications
20261127040300_customer_invoice_event_notifications
20261127040400_notification_scope_archive_and_missing_sources
20261127040500_notification_kitchen_ready_actor_safety
20261127050000_redact_customer_notification_payloads
20261128000100_harden_expense_payroll_table_grants
20261128000200_harden_public_api_role_grants
```

السجلات البعيدة التي لا يقابلها اسم ملف محلي مطابق:

```
seed_restaurant_catalog_and_departments
allow_branch_scoped_staff_to_view_assigned_branch
secure_leave_decisions_and_deletion_live_repair
ads_placements_branch_targeting
ads_placements_company_fk_index
```

هذه مطابقة أسماء وليست حكماً على أن SQL لم ينفذ أو أن المخطط غير صحيح. يلزم ربط كل عنصر بالمخطط الفعلي، القيود، السياسات، الدوال والفهارس، ثم اختبار إعادة البناء والاستعادة على Staging. يحظر تنفيذ `db push` أو `migration repair` اعتماداً على الأعداد وحدها.

## 2. إعادة فحص صلاحيات PostgreSQL الحية

نتائج استعلامات الكتالوج للقراءة فقط:

| الفحص | النتيجة |
|---|---:|
| علاقات schema public (جداول/عروض) | 58 |
| جداول عامة مع RLS مفعّل | 56 |
| سياسات RLS في public | 564 |
| سياسات موجهة إلى anon | 0 |
| سياسات permissive موجهة إلى authenticated | 256 |
| دوال SECURITY DEFINER في public | 12 |
| دوال SECURITY DEFINER قابلة للتنفيذ من anon | 0 |
| دوال SECURITY DEFINER قابلة للتنفيذ من authenticated | 0 |
| علاقات public التي يملك anon عليها امتيازاً مباشراً واحداً أو أكثر | 39 |
| علاقات public التي يملك authenticated عليها TRUNCATE أو REFERENCES أو TRIGGER | 39 |

النتيجة المهمة: غياب سياسات anon لا يلغي مشكلة المنح المباشرة. كذلك امتيازات TRUNCATE وREFERENCES وTRIGGER لا تضبطها RLS. وتعدد السياسات permissive لا يثبت وحده وجود تجاوز؛ يجب تقييمها مع السياسات restrictive وشروط الصلاحيات الفعلية.

### PR #118 والإنتاج

تم دمج PR #118 في main، وأدخل ترحيلين لمعالجة منح anon، والامتيازات غير اللازمة لـauthenticated، والحذف المباشر للسجلات المالية، وسياسات الرواتب، وامتيازات الإنشاء الافتراضية لدور `supabase_admin`.

لكن فحص الإنتاج الحالي ما زال يظهر الامتيازات الزائدة على 39 علاقة لكل فئة. كما أن سجل الإنتاج ما زال عند 117 ترحيلاً وآخر إصدار مسجل `20261126021137`. لذلك لا يجوز اعتبار دمج PR #118 في GitHub دليلاً على تطبيق ترحيلاته في قاعدة الإنتاج. لم تُطبق الترحيلات هنا.

## 3. مراجعة الفروع العشرين

تمت مقارنة كل فرع فعلي باسم المهمة مع `main` الحالي. الفروع العشرون جميعها متباعدة (diverged)، ولا يوجد أساس آمن لدمجها دفعة واحدة:

| المهمة | الفرع | commits أمام main | commits خلف main | الملفات المختلفة |
|---:|---|---:|---:|---:|
| 01 | work/uiux-01-design | 15 | 229 | 8 |
| 02 | work/uiux-02-header | 23 | 229 | 5 |
| 03 | work/uiux-03-tabs | 123 | 229 | 30 |
| 04 | work/uiux-04-app-launcher | 14 | 229 | 4 |
| 05 | work/uiux-05-home | 36 | 229 | 7 |
| 06 | work/uiux-06-statistics | 13 | 229 | 4 |
| 07 | work/uiux-07-orders-kitchen | 12 | 229 | 4 |
| 08 | work/uiux-08-ads | 17 | 229 | 13 |
| 09 | work/uiux-09-promotions | 9 | 439 | 4 |
| 10 | work/uiux-10-notifications | 66 | 439 | 24 |
| 11 | work/uiux-11-reports | 40 | 229 | 1 |
| 12 | work/uiux-12-support-health | 15 | 439 | 4 |
| 13 | work/uiux-13-settings | 14 | 439 | 6 |
| 14 | work/uiux-14-profile | 2 | 439 | 1 |
| 15 | work/uiux-15-permissions | 180 | 439 | 67 |
| 16 | work/uiux-16-database-security | 23 | 439 | 2 |
| 17 | work/uiux-17-offline-foundation | 52 | 443 | 19 |
| 18 | work/uiux-18-offline-sync | 88 | 439 | 13 |
| 19 | work/uiux-19-responsive | 34 | 439 | 15 |
| 20 | work/uiux-20-performance | 44 | 439 | 29 |

قرار النقل: لا merge كامل لأي فرع متباعد. تتم مراجعة الملفات الفريدة والـpatches فقط، ثم نقل التحسينات التي لا تتعارض مع main إلى فروع قصيرة مبنية على رأس main واختبارها قبل فتح PR.

ملاحظات محددة:
- المهمة 17 في PR #64 ما زالت تصف غلاف PWA وموارد ثابتة، ولا تقدم صفحات أعمال محمية كاملة دون اتصال أو مزامنة معاملات. PR مبني على رأس أقدم بكثير؛ لا يدمج كما هو.
- المهمة 18 في main لديها طابور IndexedDB ومزامنة حالة المطبخ فقط مع مفتاح idempotency وفحص المستخدم/المؤسسة/الفرع والصلاحية عند إعادة الإرسال. تبقى العمليات المالية والمخزنية والدفع والفواتير والإرجاعات محظورة دون اتصال حتى تدعم معاملات الخادم idempotency ذرية.
- المهمة 15 و16 تحملان فروقاً كبيرة ومتداخلة؛ لا تستبدل صلاحيات main أو ترحيلاتهما بفرع قديم.
- المهمة 20 تتضمن تحسينات أداء محتملة، لكن يجب استخراجها انتقائياً واختبارها على رأس main، لا دمج تاريخ الفرع.

## 4. ضوابط المرحلة التالية

1. معالجة migration drift دلالياً على نسخة Staging منفصلة مع اختبار الاستعادة قبل أي تغيير إنتاجي.
2. اختبار ترحيلات #118 على Staging، والتحقق من بقاء عمليات القراءة/الإضافة/التحديث المصرح بها وعدم كسر مسارات الخدمة والـRPC.
3. معالجة default privileges لدور إنشاء الكائنات الفعلي، والتحقق من الأثر على الجداول والعروض والتسلسلات والدوال المستقبلية.
4. استكمال اختبارات عزل tenant/company/branch عبر الأدوار، بما فيها نقل السجلات وتغيير branch_id وtenant_id ومفاتيح العلاقات المركبة.
5. اختبار عمليات البيع والشراء والمرتجعات والإلغاء والتكلفة والربحية والتسويات المالية كمعاملات ذرية، مع المحافظة على السجلات التاريخية.
6. استكمال اختبارات المزامنة عبر تعدد التبويبات، وانقطاع/عودة الاتصال، وتبدل الحساب والفرع، وتكرار المفتاح، والتعارض، وفشل RPC.
7. نقل أي فروق فريدة من فروع المهام 01–20 عبر PRs صغيرة مبنية على main، وإعادة CI كاملاً بعد كل مجموعة.

## قرار الجاهزية

المشروع غير معتمد للنشر الإنتاجي النهائي حالياً. السبب ليس فشل CI؛ آخر CI على main ناجح. الموانع الأساسية هي عدم تطابق سجل migrations مع ملفات المصدر، وبقاء منح PostgreSQL الزائدة في قاعدة الإنتاج رغم دمج ترحيلات المعالجة في المستودع، والحاجة إلى إثبات سلوك Staging والاستعادة. لا يوجد في هذا الفحص أي تغيير على بيانات أو مخطط الإنتاج.


## 5. ملحق إعادة التحقق الدلالي من المخطط — بعد دمج اختبار الصلاحيات

رأس `main` بعد دمج اختبار انحدار الصلاحيات PR #126 أصبح:
`6f4d0a89a903f5e6ee5168692953d7095a3645a0`.
الدمج أضاف اختبار pgTAP فقط، ولم يغير قاعدة البيانات أو ترحيلاتها. تشغيل PR #126 على SHA `f90beaf` اكتمل بنجاح، أما تشغيل CI بعد الدمج على main فكان جارياً وقت هذا الملحق.

### تفصيل المطابقة الاسمية

بعد مطابقة أسماء ملفات migrations مع سجل Supabase:
- 39 تطابقاً حرفياً بعد إزالة فواصل التسمية.
- 73 تطابقاً دلالياً بعد إزالة بادئة timestamp من اسم الملف ومقارنة اسم الترحيل.
- 5 سجلات بعيدة بلا اسم ملف محلي مطابق.
- 29 ملفاً محلياً بلا سجل بعيد مطابق.

المطابقة الدلالية لا تثبت تكافؤ SQL. يجب فحص محتوى كل ترحيل غير متطابق وربطه بالكائنات والقيود والفهارس والسياسات الفعلية قبل أي repair.

### فحوص كتالوج إضافية على الإنتاج — قراءة فقط

- حالة المشروع بقيت `ACTIVE_HEALTHY` على PostgreSQL 17.11.
- RLS مفعّل على الجداول التشغيلية الحرجة التي شملها الفحص، ومنها المصروفات والرواتب والمبيعات والمدفوعات والمنتجات والمشتريات والمرتجعات.
- ظهر 150 policy باسم `permission_gate_*` في public. كما أظهر فحص السياسات أن بوابات الصلاحيات وحدود الشركة/الفرع على الجداول الحرجة من نوع RESTRICTIVE؛ لذلك لا يصح اعتبار تعدد السياسات permissive وحده دليلاً على تجاوز الصلاحيات.
- ظهر 17 trigger يستدعي `log_audit_change()` في public.
- دالتا `private.create_purchase_with_items` و`private.create_purchase_return` موجودتان، مع أغلفة عامة مقابلة؛ وهذا دليل على وجود أجزاء من حماية RPC في المخطط الحي حتى عندما لا يتطابق اسم ملف migration مع سجل الترحيلات.
- جدول وRPC idempotency الخاصين بمزامنة حالة المطبخ (`private.kitchen_order_sync_requests` و`private.set_kitchen_order_status_idempotent`) غير موجودين في قاعدة الإنتاج وقت الفحص. لذلك لا يجوز افتراض أن دعم مزامنة المطبخ دون اتصال أصبح مفعلاً إنتاجياً.
- جداول الإشعارات الحية هي `public.notifications` و`public.notification_reads`؛ لا يظهر جدول باسم `notification_deliveries` أو `notification_receipts` في هذا المخطط.

### تأكيد فجوة منح الصلاحيات

أظهر فحص الامتيازات المباشر أن دور `anon` ما زال يحمل منحاً واسعة على جداول منها `expenses` و`payroll_runs` و`payroll_items` و`products`، كما بقيت امتيازات غير لازمة لـ`authenticated` على بعض هذه الجداول. هذا يتفق مع عدم ظهور ترحيلي `20261128000100` و`20261128000200` في سجل الإنتاج.

تم دمج PR #126 لإضافة اختبار pgTAP يمنع رجوع هذه المنح في قواعد البيانات التي تطبق كامل سلسلة migrations. الاختبار لا يصلح قاعدة الإنتاج بنفسه ولا يثبت أن ترحيلاته طُبقت هناك.

**القرار لم يتغير:** لا db push، ولا migration repair، ولا DDL/DML على الإنتاج. تظل المصالحة الدلالية وStaging والنسخ الاحتياطي واختبار الاستعادة شروطاً قبل أي تطبيق إنتاجي.


### نتيجة مباشرة لسلامة دفتر المخزون والسجلات المالية

تم التحقق من منح الأدوار وسياسات الجداول والمشغلات في قاعدة الإنتاج، وكانت النتائج التالية مؤكدة:

- `authenticated` ما زال يملك `INSERT/UPDATE/DELETE` مباشرة على `public.inventory`. توجد دالة `private.adjust_inventory_balance` وغلاف `public.adjust_inventory_balance`، لكن جدول `inventory` لا يحتوي على trigger يسجل حركات المخزون عند الكتابة المباشرة. واجهة المخزون الحالية تستخدم RPC `adjust_inventory_balance`، لكن منح الجدول ما زال يسمح لعميل authenticated يملك `inventory.adjust` ونطاق الفرع بتنفيذ DML مباشر عبر Data API دون المرور بمسار RPC الذي يستدعي `apply_stock_change` ويضيف صفاً إلى `inventory_transactions`. لا يوجد trigger على جدول `inventory` ينشئ حركة مقابلة لهذه الكتابات المباشرة؛ وهذا يعرّض تطابق الرصيد مع دفتر الحركات للخطر.
- ترحيل `20261126220000_inventory_adjustment_permission_and_branch_guard.sql` يعالج ذلك صراحةً بإلغاء DML المباشر ومنح الكتابة لدور الخدمة فقط، مع الإبقاء على RPC المصرح به. اسم الترحيل غير موجود في سجل الإنتاج، والامتيازات المباشرة ما زالت قائمة.
- `authenticated` ما زال يملك DELETE على `expenses` و`products`. توجد قيود RLS restrictive تحدد من يستطيع تنفيذ العملية، لكنها لا تمنع الحذف المادي للمستخدم المصرح له. ترحيلا `20261125100000_prevent_direct_expense_deletion.sql` و`20261125110000_prevent_product_history_deletion.sql` غير مسجلين في الإنتاج، كما أن ترحيل `20261128000100_harden_expense_payroll_table_grants.sql` غير مسجل أيضاً.
- امتياز DELETE على المصروفات مع وجود trigger تدقيق يعني أن عملية الحذف قد تُسجل في سجل التدقيق، لكنها لا تحفظ سجل المصروف الأصلي نفسه. أما حذف المنتج فقد ينجح عندما لا تمنعه مراجع FK، لذا لا ينبغي اعتبار وجود audit trigger بديلاً عن منع الحذف.

اختبار `supabase/tests/inventory_adjustment_permission_scope.test.sql` الموجود في main يتحقق بالفعل من سحب INSERT/UPDATE/DELETE/TRUNCATE المباشر على `inventory`، واختبار `supabase/tests/api_role_grant_hardening.test.sql` المضاف في PR #126 يحمي امتيازات المصروفات والرواتب وامتيازات API العامة. هذه الاختبارات نجحت على قاعدة CI محلية أعيد بناؤها من جميع migrations، لكنها لا تعني أن الإنتاج الحالي يحقق هذه الشروط.

**مستوى الخطر:** مرتفع لسلامة دفتر المخزون، ومرتفع لحفظ السجلات المالية والتاريخية. لا يُنصح بفتح النشر الإنتاجي أو تفعيل اعتماد العمليات المالية والمخزنية قبل مصالحة الترحيلات، واختبارها على Staging، ثم تطبيق خطة إصلاح معتمدة مع نسخة احتياطية واختبار استعادة. لم يُنفذ أي تعديل على الإنتاج.


### تأكيد خطر الحذف المتسلسل لتاريخ المنتج والمخزون

فُحصت علاقات FK الحية مباشرة، وكانت النتيجة:
- `inventory.product_id -> products.id`: `ON DELETE CASCADE`.
- `inventory_transactions.product_id -> products.id`: `ON DELETE CASCADE`.
- `sale_items.product_id -> products.id`: `ON DELETE SET NULL`.

وبالتزامن، ما زال دور `authenticated` يملك امتياز DELETE على `public.products`. توجد سياسات RLS restrictive تحدد المستخدم والنطاق والصلاحية، لكنها لا تمنع المستخدم المصرح له بمفتاح حذف المنتج من تنفيذ الحذف المادي. لذلك فإن حذف منتج واحد عبر Data API قد يؤدي إلى حذف صف المخزون وحركاته المرتبطة به بالتتابع، وليس مجرد أرشفة المنتج.

ملف المصدر `20261125110000_prevent_product_history_deletion.sql` يعالج الخطر بسحب DELETE من API roles وتغيير علاقتي inventory وinventory_transactions إلى `ON DELETE RESTRICT`، لكن اسم هذا الترحيل غير موجود في سجل الإنتاج، والكتالوج الحي ما زال يعرض `CASCADE` والمنح المباشر.

**مستوى الخطر: حرج لحفظ تاريخ المخزون.** يجب اعتبار حذف المنتجات المادي محظوراً إنتاجياً حتى تتم المصالحة وتطبيق الحماية عبر Staging وخطة نشر موثقة. لا توجد أي عملية حذف أو كتابة نفذت أثناء الفحص.
