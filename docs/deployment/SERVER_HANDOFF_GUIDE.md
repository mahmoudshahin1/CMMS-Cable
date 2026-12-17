# دليل تسليم وتشغيل مشروع CMMS-Cable على السيرفر الداخلي للمصنع

هذا الدليل يشرح للمهندس المسؤول كل ما يحتاجه لتشغيل النظام بالكامل (قاعدة البيانات + الويب + تطبيق الأندرويد) على سيرفر الشركة الداخلي بدون الاعتماد على الإنترنت.

---

## 1. المستخدمون الذين سيتم إنشاؤهم على قاعدة البيانات (`deploy/factory/launch-users.json`)

عند تشغيل سكريبت التأسيس `deploy/factory/seed-launch-users.sh`، يتم إنشاء **40 حسابًا** بالصلاحيات التالية (مع تفعيل `must_change_password = true` لإجبار كل مستخدم على تغيير كلمة السر المؤقتة عند أول دخول):

| الدور (`role`) | العدد | الأسماء / الإيميلات (`@energya.local`) | القسم / التخصص |
|---|---:|---|---|
| **ADMIN** | 4 | `abdel.aal`, `karem`, `ehab.maher`, `mahmoud.shahin` | إدارة النظام بالكامل |
| **MAINTENANCE_ENGINEER** | 2 | `anwar` (Anwar), `ramy` (Ramy) | صيانة عامة (`specialty = both`: ميكانيكا + كهرباء) |
| **MAINTENANCE_SUPERVISOR** | 6 | `maint.sup.mech.s1..s3` (3 ميكانيكا) + `maint.sup.elec.s1..s3` (3 كهرباء) | مشرفو الصيانة بالورديات الثلاث |
| **PRODUCTION_SUPERVISOR** | 21 | `prod.sup.<dept>.s1..s3` (3 ورديات × 7 أقسام) | مقيد بقسمه (أو الأقسام المفوضة) |
| **OPERATOR** | 7 | `op.<dept>.01` (مشغّل لكل قسم × 7 أقسام) | مقيد بقسمه فقط |

**الأقسام السبعة (`factory_departments`)**:
`drawing` (السحب)، `stranding` (الجدل)، `ccv` (العزل والتكسية)، `extrusion` (الغلاف الخارجي)، `screening` (التجهيز)، `assembly` (إعادة لف)، `tapeArmour` (التسليح).

> **أين تُحفظ كلمات السر المؤقتة؟**
> يولّد السكريبت كلمات سر عشوائية قوية وقت التشغيل ويكتبها **فقط** في ملفين محليين على السيرفر (`chmod 600`):
> - `deploy/factory/out/initial-passwords.csv`
> - `deploy/factory/out/initial-passwords.html` (جدول HTML جاهز للطباعة والتسليم فيه الاسم والدور والقسم والإيميل وكلمة السر)
> وزّعها على المستخدمين ثم احذف الملفين من السيرفر.

---

## 2. خطوات تجهيز وتشغيل السيرفر الداخلي (Docker + Supabase + Caddy)

نفّذ الأوامر التالية داخل مجلد `deploy/` على السيرفر:

1. **تجهيز ملف البيئة والأسرار**:
   ```bash
   cp .env.example .env
   # أو استخدم:
   bash factory/setup-env.sh
   ```
   تأكد من توليد قيم جديدة قوية لـ: `POSTGRES_PASSWORD`, `JWT_SECRET`, `ANON_KEY`, `SERVICE_ROLE_KEY`.

2. **تشغيل الحاويات (بما فيها Caddy للـ HTTPS)**:
   ```bash
   docker compose -f docker-compose.yml -f docker-compose.factory.yml -f docker-compose.caddy.yml -f docker-compose.logs.yml up -d
   ```

3. **تطبيق كل الـ Migrations بالترتيب**:
   ```bash
   bash factory/apply-migrations.sh
   ```

4. **(اختياري عند وجود بيانات تجريبية سابقة فقط) تصفير بيانات التشغيل مع الإبقاء على الماكينات والأقسام والأكواد**:
   ```bash
   bash factory/reset-for-launch.sh
   ```

5. **إنشاء حسابات التشغيل الـ 40**:
   ```bash
   bash factory/seed-launch-users.sh
   ```

---

## 3. ضبط العنوان أثناء بناء الـ APK ووضعه داخل ملف الويب (مهم جدًا)

في الكود الحالي (`mobile/lib/core/config/supabase_config.dart`)، تم إزالة أي عنوان افتراضي للسحابة، وبالتالي **لن يتصل التطبيق بأي سيرفر إلا إذا مرّرت العنوان والمفتاح أثناء البناء**.

### الخطوة أ: بناء APK الموبايل بعنوان السيرفر الداخلي
استبدل `<SERVER_URL>` بعنوان السيرفر الداخلي (يفضل HTTPS مثل `https://cmms.factory.local` أو `https://192.168.x.x`) و`<ANON_KEY>` بالمفتاح من `deploy/.env`:

```bash
cd mobile
flutter build apk --release --split-per-abi \
  --dart-define=SUPABASE_URL=<SERVER_URL> \
  --dart-define=SUPABASE_ANON_KEY=<ANON_KEY>
```

سيتم إنتاج ملف حجمه حوالي **35 MB** في:
`mobile/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`

### الخطوة ب: وضع الـ APK داخل ملفات الويب ليتمكن الموظفون من تحميله
انسخ ملف الـ `arm64-v8a` فقط إلى مسار التحميلات في الويب **قبل** بناء الويب:

```bash
cp mobile/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk web/public/downloads/cmms-mobile.apk
```

### الخطوة ج: بناء الويب (`web/dist`)
تأكد من ضبط `web/.env.production` (أو متغيرات البيئة):
```env
VITE_SUPABASE_URL=<SERVER_URL>
VITE_SUPABASE_ANON_KEY=<ANON_KEY>
```
ثم نفّذ:
```bash
bash deploy/factory/build-web.sh
```
سيقوم `vite build` بنسخ `web/public/downloads/cmms-mobile.apk` تلقائيًا إلى `web/dist/downloads/cmms-mobile.apk`، ويصبح متاحًا للتحميل من صفحة التحميل داخل الويب (`/download`).

---

## 4. مشاكل متوقعة على الشبكة الداخلية وحلولها

1. **تسجيل الملاحظات الصوتية (Voice Notes) وشهادة HTTPS**:
   - المتصفح يمنع الوصول للميكروفون على `http://` (ما عدا `localhost`). يجب فتح الويب عبر `https://` باستخدام `docker-compose.caddy.yml`.
   - إذا كانت الشهادة داخلية (Self-signed CA)، صدّر شهادة Caddy عبر:
     ```bash
     bash deploy/factory/export-ca.sh
     ```
     وثبّتها كـ Trusted Root CA على أجهزة التابلت والأندرويد والكمبيوتر لتجنب تحذيرات الشهادة ورفض الاتصال في Flutter.

2. **جدار الحماية (Firewall) وبورت قاعدة البيانات**:
   - افتح بورت **`443`** (و`80` للتحويل) على شبكة المصنع الداخلية (`LAN / Wi-Fi`) فقط.
   - **لا تفتح بورت PostgreSQL (`5432`) أبدًا** على الشبكة العامة أو LAN — كل الاتصال يمر عبر Kong/Caddy فقط.

3. **العمل بدون إنترنت على الموبايلات (Push Notifications vs Realtime)**:
   - بدون إنترنت، إشعارات الخلفية عبر **Firebase (FCM)** لن تصل، ولكن التحديث الفوري داخل التطبيق (**Supabase Realtime**) يعمل بشكل طبيعي على شبكة المصنع الداخلية.
   - لو ضعفت إشارة الـ Wi-Fi في صالة الإنتاج، يحفظ التطبيق العمليات في **Hive Outbox** ويرسلها تلقائيًا عند عودة الاتصال بدون تكرار (`command_id` idempotency).

4. **أول تسجيل دخول (`must_change_password`)**:
   - جميع الـ 40 حسابًا تبدأ بـ `must_change_password = true`. أي محاولة لفتح شاشات التشغيل أو استدعاء APIs قبل تغيير كلمة السر سترجع `403` من قاعدة البيانات وتوجّه المستخدم تلقائيًا لشاشة تغيير كلمة السر.

5. **الوصول من خارج المصنع مستقبلاً (إن احتجتم)**:
   - يتم عبر **VPN الشركة** (WireGuard / OpenVPN) فقط للوصول إلى نفس عنوان السيرفر الداخلي دون فتح أي بورتات مباشرة على الإنترنت.

6. **النسخ الاحتياطي والتحقق الدوري**:
   - التحقق بعد التركيب: `bash deploy/factory/verify.sh`
   - النسخ الاحتياطي اليومي (Cron): `bash deploy/factory/backup.sh`
   - الاسترجاع عند الطوارئ: `bash deploy/factory/restore.sh <backup-file>`

---

## 5. دورة التحديثات السريعة (من Local إلى السيرفر + تحديث الموبايل)

عند عمل أي تعديل جديد على جهاز التطوير والانتقال به إلى السيرفر (`192.168.5.50:3400`):

1. **تحديث الكود والويب وقاعدة البيانات**:
   - على جهاز التطوير: `git commit` ثم `git push origin feature/dept-engineer-roles`.
   - على السيرفر (بدون المساس بـ `deploy/.env` أو `deploy/volumes/`):
     ```bash
     git pull origin feature/dept-engineer-roles
     bash deploy/factory/apply-migrations.sh   # عند وجود ملفات جديدة في supabase/migrations/
     bash deploy/factory/build-web.sh          # عند وجود تعديلات في web/
     ```
2. **تحديث تطبيق الموبايل (APK)**:
   - ارفع رقم الإصدار في `mobile/pubspec.yaml` (مثلاً `1.0.1+2` ← `1.0.2+3`).
   - ابني نسخة `arm64-v8a` باستخدام `--dart-define=SUPABASE_URL=http://192.168.5.50:3400` و`--dart-define=SUPABASE_ANON_KEY=<ANON_KEY>` **بنفس مفتاح التوقيع (Keystore)** لتحديث التطبيق فوق النسخة القديمة بدون حذفها.
   - انسخ الـ APK إلى `web/public/downloads/cmms-mobile.apk` ثم شغّل `bash deploy/factory/build-web.sh` ليتاح للتحميل من `/download`.
   - *(مقترح مستقبلي)*: إضافة `latest_apk_version` في `app_settings` لتنبيه الموظفين تلقائيًا داخل التطبيق عند توفر إصدار جديد.

