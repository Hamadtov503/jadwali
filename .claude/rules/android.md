---
paths:
  - "android/**"
  - ".github/workflows/android.yml"
---

## تطبيق أندرويد
- الرابط الثابت: https://github.com/Hamadtov503/jadwali/releases/download/android/Jadwali.apk — إصدار GitHub مستقل اسمه `android`، لأن بناء الآيفون يحذف إصدار `latest` ويعيده. يبنيه `.github/workflows/android.yml` عند أي تغيير في `web/` أو `android/` على `main`، ورقم الإصدار `1.<رقم بناء هذا الملف>`.
- شاشاته هي `web/index.html` نفسها داخل WebView (بلا مكتبات). ما يحتاج الجوال يمر عبر `window.Android` (`Bridge` في `MainActivity.java`)، وفي الصفحة عبر `NATIVE`.
- التنبيهات: `notices()` في الصفحة تحسب ستين يومًا بقواعد `Notifier` نفسها، و`Notices.java` يضبط منبّهًا واحدًا لأقربها ثم الذي يليه، ويعيده بعد تشغيل الجوال.
- الحفظ: `drawSheet` ترسم صفحة A4 مثل `PrintableTimetable`؛ الصورة تذهب إلى الصور، وPDF يسأل عن مكانه.
- لا تغيّر `HOST` ولا `applicationId` ولا مفتاح التوقيع: الأول يُفقد بيانات المستخدمين، والآخران يمنعان التحديث.
- التوقيع بالسر `ANDROID_KEY` في إعدادات المستودع (كلمة المرور:الملف base64). لا يُكتب في المستودع أبدًا؛ المستودع عام.
- قبل النشر يعمل `android/test/smoke.mjs` في محاكٍ داخل GitHub، والصور في `android-test`.
- لم يُنقل بعد: مدرستي، WE CAN، الإنجليزية، تنبيهات الغياب والتحضير. لمدرستي استعمل WebView منفصلًا بلا `Bridge`.
