# تشغيل المشروع على سيرفر الشركة (قاعدة بيانات محلية + ويب + موبايل)

هذا الملف مكمّل لـ `DOCKER_DEPLOYMENT_GUIDE.md` ويخص نسخة الفرع `feature/dept-engineer-roles`
(أدوار الأقسام، المهندس بقسمين، إعادة فتح البلاغ، تقرير الماكينة الشهري).

> استبدل `cmms.energya.local` باسم/عنوان السيرفر الفعلي في كل مكان.
> التطبيقان (ويب + موبايل) يتصلان بعنوان واحد: `https://<السيرفر>` ← قاعدة البيانات المحلية داخل Docker.

## 0) قبل البدء
- السيرفر: Linux + Docker 24+ + `openssl` + `python3` + `curl` (8GB RAM على الأقل).
- اسم DNS ثابت للسيرفر (أو hosts على الأجهزة) وIP ثابت.
- الكود لازم يكون على السيرفر من نفس الفرع (أو بعد الدمج في `main`).

## 1) تثبيت الـ Stack (أول مرة فقط)
```bash
cd /opt/cmms/deploy
git checkout feature/dept-engineer-roles          # أو main بعد الدمج
bash factory/setup-env.sh cmms.energya.local      # ينشئ .env بأسرار جديدة (لا تعيد تشغيله)
docker compose pull
mkdir -p web-dist && docker compose up -d
docker compose ps                                 # انتظر healthy لكل الخدمات
```

## 2) قاعدة البيانات
**تثبيت جديد:**
```bash
bash factory/apply-migrations.sh --seed
```
**لو في بيانات سابقة على السيرفر (تحديث):**
```bash
bash factory/backup.sh                            # نسخة احتياطية أولاً
bash factory/apply-migrations.sh                  # يطبّق فقط الجديد:
#   20261208000001..4  و  20261209000001..2
```
> لا تدفع (push) الـ migrations على أي قاعدة سحابية؛ تاريخ الـ migrations هناك مختلف.

## 3) دالة إدارة المستخدمين (Edge Function)
عند استخدام `docker-compose.factory.yml` (المُفعّل تلقائياً عبر `setup-env.sh`)، الدالة `supabase/functions/admin-users` تُربط تلقائياً داخل الحاوية؛ أما لو حدثت تعديلاً لاحقاً أو لم تستخدم ملف الـ factory فأعد تشغيل الحاوية فقط:
```bash
docker compose restart functions
```

## 4) أول أدمن + الحسابات
```bash
bash factory/create-admin.sh admin@energya.com "System Admin"
```
بعدها من الويب ← **المستخدمون والأدوار** أنشئ الحسابات الحقيقية:
- **مشرف إنتاج لكل قسم (7 أقسام) دفعة واحدة:**
  ```bash
  bash factory/seed-dept-supervisors.sh energya.com
  ```
  ينشئ `prod.sup.<القسم>@energya.com` بكلمة سر عشوائية تظهر مرة واحدة على الشاشة (لا تُحفظ في أي ملف) — سلّمها لكل مشرف.
- **الويب للمشرفين والمهندسين والإدارة فقط**؛ المشغّل والفني يدخلون من الموبايل فقط (`web_access=false`).
- مشرفو الصيانة الستة (3 ميكانيكا + 3 كهرباء) بدون قسم.
- مهندس إنتاج لكل قسم؛ المهندس بقسمين = حساب واحد مع «أقسام إضافية».
- **لا تنقل حسابات الاختبار (`@test.local` / `Demo#2026pass`) للإنتاج.**

## 5) الويب
```bash
bash factory/build-web.sh          # أو --host لو البناء على جهاز عليه Node
```
افتح `https://cmms.energya.local`.

## 6) شهادة HTTPS
- `TLS_MODE=internal`: `bash factory/export-ca.sh > factory-root-ca.crt` وثبّتها على أجهزة الكمبيوتر والموبايلات.
- أو `TLS_MODE=company` بشهادة الشركة في `deploy/volumes/proxy/certs/`.

## 7) تطبيق الموبايل (APK) يتصل بالقاعدة المحلية
على جهاز البناء (Flutter SDK):
```powershell
bash deploy/factory/export-ca.sh > mobile/assets/certs/factory_ca.pem   # لو TLS داخلي فقط
cd mobile
flutter build apk --release `
  --dart-define=SUPABASE_URL=https://cmms.energya.local `
  --dart-define=SUPABASE_ANON_KEY=<ANON_KEY من deploy/.env>
```
الملف الناتج: `mobile/build/app/outputs/flutter-apk/app-release.apk` — وزّعه على الموبايلات.
(الـ ANON key عام بطبيعته؛ **ممنوع** وضع service-role key في التطبيق.)

## 8) التحقق بعد التشغيل
```bash
bash factory/verify.sh
```
ثم جرّب: دخول أدمن على الويب، دخول مهندس/مشرف صيانة على الموبايل، فتح بلاغ → إغلاقه → إعادة فتحه،
وتقرير الماكينة الشهري.

## 9) ممنوع
- `docker compose down -v` (يحذف البيانات) — ولا تغيّر أسرار `.env` على نظام شغال.
- لا تفتح المنافذ 443/8443/5432 للإنترنت.
