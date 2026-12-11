# جدولي — قواعد العمل

تطبيق آيفون (SwiftUI، iOS 15+) بالعربية فقط. يُبنى عبر GitHub Actions (`.github/workflows/build-ipa.yml`) ويُثبَّت عبر TrollStore من الرابط الثابت:
https://github.com/Hamadtov503/jadwali/releases/download/latest/Jadwali.ipa
رقم الإصدار = `1.<رقم البناء في GitHub>`.

## الاتجاه العربي (مأخوذ من تطبيق مواعيدي — لا تخالفه)
- iOS يشغّل التطبيق بالعربية/السعودية: `AppleLanguages = ["ar-SA"]` و`AppleLocale = "ar_SA@numbers=arab"` في `JadwaliApp.init`. هذا ما يجعل كيبورد العربي يُظهر أرقامًا عربية ونوافذ النظام تتبع الاتجاه. لا تحذفهما.
- `CFBundleDevelopmentRegion: ar` (ليس ar_SA).
- لا تفرض `.environment(\.layoutDirection, ...)` أبدًا إلا عبر `AppDirection` (يفرضه فقط إذا كان iOS باتجاه آخر). فرض نفس اتجاه iOS يقلب ما يرسمه iOS مرة ثانية فتنعكس الحروف.
- لا تستخدم عناصر يرسمها iOS بنفسها؛ تظهر معكوسة:
  - alert / confirmationDialog / actionSheet → `ConfirmPopup` / `MessagePopup` (في `AssignPopup.swift`، فوق `PopupShell`).
  - DatePicker → `Stepper` بخطوات ٥ دقائق أو أيام.
  - Menu / Picker / contextMenu → `Chip` داخل `SimpleGrid`.
  - NavigationLink (الانتقال بالدفع) → sheet.
  - LazyVGrid داخل القوائم يستقبل اللمسة في المكان المعاكس → `SimpleGrid`.
  - نافذة المشاركة (UIActivityViewController) تظهر حروفها معكوسة حتى بعد كل الإعدادات (تُرسم في عملية منفصلة). لا تستخدمها، ولا صفحة خيارات الطباعة (فيها زر المشاركة نفسه). حفظ الجدول: صورة في «الصور» (`TimetablePrinter.saveImage`) أو PDF في «الملفات» عبر `DocumentExporter` (`asCopy: true` ليظهر زر «حفظ» لا «نقل»).
- الأزرار بالأيقونات بدل الكتابة حيث يكفي ذلك (مع `accessibilityLabel`).
- `scripts/check-rtl.sh` يعمل في البناء ويوقفه عند أي من هذه. للسماح بسطر استثنائي ضع في نهايته التعليق `// RTL-OK: السبب`.

## الواجهة
- كل النصوص بالعربية الفصحى، بلا نصوص شرح داخل الواجهة. الأرقام عربية (`Fmt.n` / `Fmt.ar`).
- الألوان في `Theme.swift`: خلفية كريمية، بطاقات أفتح، والمحدد بني غامق. ألوان الفصول في `SubjectColor`.
- النوافذ المنبثقة: البطاقة تظهر معتمة فورًا (`PopupShell`)، وتغيير الجدول يحدث بعد إغلاق النافذة بلا حركة، حتى لا يومض.

## العمل
- كل تعديل: commit ثم push إلى `main`، ثم تابع البناء حتى ينجح، وأخبر المستخدم أن الرابط نفسه فيه التحديث مع رقم الإصدار.
- قد تصل تحديثات من محادثات أخرى إلى `main`: اعمل `git fetch` و`rebase` قبل الدفع.

## التحضير في منصة مدرستي (`Services/Madrasati.swift`، `Views/AttendanceView.swift`)
- نافذة WKWebView واحدة (`Madrasati.shared.webView`) على https://schools.madrasati.sa، يدخل منها المعلم بنفسه. التطبيق لا يقرأ ولا يحفظ أي كلمة مرور؛ الجلسة في مخزن WebKit الافتراضي.
- بيانات مدرستي (حصص اليوم) في `Application Support/madrasati.json` فقط، مستثناة من النسخ الاحتياطي، ولا تدخل في ملف النسخة الاحتياطية ولا GitHub. لا تضف أي بيانات طلاب أو ردود حقيقية إلى المستودع.
- الجدول: صفحة `/Teacher/TimeTable/Index/{SchoolId}` ثم `fetch` إلى `/Teacher/TimeTable/GetCal` (الرابط في `#_hndlink`) من داخل الصفحة، بالحقول `Date` و`index` و`SchoolId` فقط (بلا رمز حماية). `Date` يحدد الأسبوع (الأحد–السبت) و`index` يوم الأسبوع فيه (٠ الأحد … ٦ السبت). `IsVacation` نص «Yes»/«No». الأوقات بنظام ١٢ ساعة مع ص/م.
- التحضير: تُفتح صفحة زر «الحضور والتحفيز» نفسها: `/SchoolSchedule/AttendStudents?Id={SchoolIdDec}&IdSchedule={Id}&dateAttend={DateTicks}&lectureClassId={LectureClassIdEnc}` (من GetCal). تُعبّأ أزرارها بـ JavaScript: حاضر `Attend=0` (AttendStatusId=0)، غائب `Attend=12` (AttendStatusId: ٢ بدون عذر، ١ بعذر)، متأخر `Attend=34` (AttendStatusId: ٣ بدون عذر، ٤ بعذر). زر «متأخر» تخفيه مدرستي أحيانًا (display:none)، فلا يظهر في التطبيق حينها. ثم يُضغط زر «حفظ» الأصلي بعد تأكيد المعلم. لا نرسل طلب الحفظ بأنفسنا.
- بعد «حفظ»: إن وُجد غائب جديد تفتح الصفحة نافذة «تأكيد الرصد» بأسماء الغائبين وزر «حفظ» ثانٍ يضغطه المعلم بنفسه في الصفحة المعروضة. الحفظ بـ ajax، وعند النجاح تنتقل الصفحة إلى صفحة الجدول؛ الأخطاء تظهر برسالة الصفحة (showMessage) لا بـ alert.
- زر شعار مدرستي في صفحة اليوم (`AttendanceSheet`): الدخول و«مزامنة الجدول» فقط. التحضير من صفحة اليوم: الضغط على حصة اليوم يفتح `LessonAttendanceSheet`، تطابق حصة مدرستي برقم الحصة (`todaysLesson(for:)`) وتعرض شاشة الطلاب؛ «حفظ» بعد تأكيد المعلم يضغط «حفظ» في الصفحة ثم «حفظ» في نافذة «تأكيد الرصد» (إلا إن طلبت سببًا للتعديل)، والنجاح = انتقال الصفحة من AttendStudents.
- WE CAN (`Services/WeCan.swift`، https://hamad-eng.com، موقع المعلم): زر بعد آخر حصة اليوم يقرأ الغائبين من صفحات حصص اليوم في مدرستي (قراءة فقط)، ويطابق الفصل بالصف والشعبة (رابع أ ← ٤/أ) والطالب بالاسم داخل الفصل، ويُترك الصف الأول. يُرسل الغياب فقط: `POST /api/attendance {date, entries:[{student_id, status:"absent"}]}` مع `X-CSRF-Token` من `/api/me`. الدخول بيد المعلم في نافذة ويب. الأسماء غير المطابقة تظهر قبل الإرسال.
- «مزامنة الجدول» (نافذة مدرستي): GetCal لكل يوم من أيام الدراسة في الأسبوع الحالي (اليوم الذي يكون إجازة يؤخذ من الأسبوع القادم ثم السابق)، بلا حصص المعلم البديل، ثم بعد التأكيد `Store.importFromMadrasati` يستبدل الجدول: الحصة برقمها (`SlotNumber`) ووقتها من «توقيت الحصص»، والفصول والمواد الجديدة تُضاف للإعدادات.
- رسائل الصفحة (alert/confirm) تظهر بنوافذ التطبيق (`WebDialogPopup`).
- شاشة «ردود مدرستي» (أيقونة المعلومات) تعرض آخر الردود الخام للتحقق من القيم غير المؤكدة.
