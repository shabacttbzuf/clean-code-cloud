# تعليمات استئناف العمل / التسليم النهائي — إدارة الوتيري بلس

- **اسم المشروع**: إدارة الوتيري بلس (Restaurant & Business ERP/POS SaaS)
- **موقع العمل الحالي**: `/app/applet`
- **الحالة**: تم إتمام جميع مراحل الإصلاح وتعديل الملفات الستة المستهدفة (`.env.example`, `bunfig.toml`, `package.json`, `client.server.ts`, `client.ts`, `vite.config.ts`) مع اجتياز كافة الاختبارات (`568/568`).

## الملفات الستة المستهدفة وتعديلاتها
1. `.env.example`: منظم بوضوح لبيان متغيرات المتصفح والخادم والأسرار.
2. `bunfig.toml`: مستعاد مع `minimumReleaseAge = 86400`.
3. `package.json`: السكريبتات متوافقة مع منفذ التطوير 5173 وبناء Nitro.
4. `src/integrations/supabase/client.server.ts`: يرجع أخطاء صريحة عند غياب إعدادات الخادم بدل النجاح الوهمي.
5. `src/integrations/supabase/client.ts`: يرجع أخطاء صريحة عند غياب إعدادات Supabase في بيئة التشغيل الفعلية بدل إرجاع `{ data: null, error: null }`.
6. `vite.config.ts`: المنفذ 5173 مع قائمة مضيفين مسموحين آمنة وخالية من الاستهانة (`allowedHosts: true`).

## أوامر التشغيل
- **التطوير المحلي (Termux / الويب)**:
  ```bash
  bun run dev --host 0.0.0.0 --port 5173
  ```
- **بناء الإنتاج**:
  ```bash
  bun run build
  ```
- **تشغيل خادم الإنتاج (VPS)**:
  ```bash
  node .output/server/index.mjs
  ```
  *(يمكنك تحديد المنفذ عبر متغير البيئة `PORT=3000` أو `NITRO_PORT=3000`)*
