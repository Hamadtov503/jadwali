# جدولي — قواعد العمل

تطبيق آيفون (SwiftUI، iOS 15+) بالعربية، ومعها الإنجليزية اختيارًا (انظر «اللغة»). يُبنى عبر GitHub Actions (`.github/workflows/build-ipa.yml`) ويُثبَّت عبر TrollStore من الرابط الثابت:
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
  - قائمة «قص / نسخ / لصق» فوق النص تظهر حروفها معكوسة كالمرآة في iOS 16 حين تكون لغة الجهاز إنجليزية (ثبت على الجهاز: iOS 16.5، النظام en-SA، والتطبيق ونافذة الويب RTL؛ تغيير اتجاه نافذة الويب بأي طريقة لا يغيّرها). الحل: `EditMenuFix` (يبدأ في `AppDelegate`) يلتقط القائمة عند ظهورها (أصناف `EditMenu`/`CalloutBar`) ويقلب كل نص أو أيقونة تظهر معكوسة على الشاشة، و«لصق» (زر لصق آمن يُرسم من خارج التطبيق: أصناف Paste/Slot/Remote) يُقلب كله إن ثبت انعكاس القائمة في الجهاز، وتبقى قائمة iOS نفسها (بلا بديل ولا منع). ما وجده يُسجل في «ردود مدرستي» (↔︎ = كان معكوسًا).
  - نافذة المشاركة (UIActivityViewController) تظهر حروفها معكوسة حتى بعد كل الإعدادات (تُرسم في عملية منفصلة). لا تستخدمها، ولا صفحة خيارات الطباعة (فيها زر المشاركة نفسه). حفظ الجدول: صورة في «الصور» (`TimetablePrinter.saveImage`) أو PDF في «الملفات» عبر `DocumentExporter` (`asCopy: true` ليظهر زر «حفظ» لا «نقل»).
- الأزرار بالأيقونات بدل الكتابة حيث يكفي ذلك (مع `accessibilityLabel`).
- `scripts/check-rtl.sh` يعمل في البناء ويوقفه عند أي من هذه. للسماح بسطر استثنائي ضع في نهايته التعليق `// RTL-OK: السبب`.

## اللغة (عربي / English)
- اللغة تُختار في أول صفحة ترحيب («اللغة:» ببطاقتي «العربية» و«English») وفي «الملف الشخصي». محفوظة في `UserDefaults` بالمفتاح `appLanguage` (`Lang` في `Model/Lang.swift`)، والعربية هي الأصل.
- كل نص يظهر للمستخدم يُكتب `tr("بالعربية", "In English")`؛ لا تكتب نصًا عربيًا وحده في الواجهة. ردود مدرستي الخام (`note`) وما يُقرأ من صفحات مدرستي (مثل «ص»/«م») يبقى بالعربية.
- `Lang.applySystemLanguage` يضبط `AppleLanguages`/`AppleLocale` حسب اللغة (العربية: `ar-SA` و`ar_SA@numbers=arab`؛ الإنجليزية: `en` و`en_SA`)، فيشغّل iOS التطبيق بها من التشغيل التالي. حتى ذلك يفرض `AppDirection` (في جذر `LaunchContainer`) اتجاه اللغة فقط إن خالف اتجاه iOS، و`RootView().id(langRaw)` يعيد بناء الشاشات.
- ما يتغير باللغة يُحسب عند الطلب لا يُخزَّن (`static var`): أسماء الأيام، الفصول والإجازات، الجدول التجريبي، منسقات التاريخ. `Fmt.ar`/`Fmt.n` لا تحوّل الأرقام في الإنجليزية، و`Fmt.range` يعزل الوقت باتجاه اللغة. أسهم الرجوع/التالي: `Lang.en ? "chevron.left" : "chevron.right"`.
- نسخة الويب بالعربية فقط.

## الواجهة
- كل النصوص بالعربية الفصحى (ومعها الإنجليزية عبر `tr`)، بلا نصوص شرح داخل الواجهة. الأرقام عربية في العربية (`Fmt.n` / `Fmt.ar`).
- الألوان في `Theme.swift`: خلفية كريمية، بطاقات أفتح، والمحدد بني غامق. ألوان الفصول في `SubjectColor`.
- النوافذ المنبثقة: البطاقة تظهر معتمة فورًا (`PopupShell`)، وتغيير الجدول يحدث بعد إغلاق النافذة بلا حركة، حتى لا يومض.

## العمل
- كل تعديل: commit ثم push إلى `main`، ثم تابع البناء حتى ينجح، وأخبر المستخدم أن الرابط نفسه فيه التحديث مع رقم الإصدار.
- قد تصل تحديثات من محادثات أخرى إلى `main`: اعمل `git fetch` و`rebase` قبل الدفع.

## التحضير في منصة مدرستي (`Services/Madrasati.swift`، `Views/AttendanceView.swift`)
- نافذة WKWebView واحدة (`Madrasati.shared.webView`) على https://schools.madrasati.sa، يدخل منها المعلم بنفسه. التطبيق لا يقرأ ولا يحفظ أي كلمة مرور؛ الجلسة في مخزن WebKit الافتراضي.
- بيانات مدرستي (حصص اليوم) في `Application Support/madrasati.json` فقط، مستثناة من النسخ الاحتياطي، ولا تدخل في ملف النسخة الاحتياطية ولا GitHub. لا تضف أي بيانات طلاب أو ردود حقيقية إلى المستودع.
- الجدول: صفحة `/Teacher/TimeTable/Index/{SchoolId}` ثم `fetch` إلى `/Teacher/TimeTable/GetCal` (الرابط في `#_hndlink`) من داخل الصفحة، بالحقول `Date` و`index` و`SchoolId` فقط (بلا رمز حماية). `Date` يحدد الأسبوع (الأحد–السبت) و`index` يوم الأسبوع فيه (٠ الأحد … ٦ السبت). `IsVacation` نص «Yes»/«No». الأوقات بنظام ١٢ ساعة مع ص/م.
- التحضير: تُفتح صفحة زر «الحضور والتحفيز» نفسها: `/SchoolSchedule/AttendStudents?Id={SchoolIdDec}&IdSchedule={Id}&dateAttend={DateTicks}&lectureClassId={LectureClassIdEnc}` (من GetCal). تُعبّأ أزرارها بـ JavaScript: حاضر `Attend=0` (AttendStatusId=0)، غائب `Attend=12` (AttendStatusId: ٢ بدون عذر، ١ بعذر)، متأخر `Attend=34` (AttendStatusId: ٣ بدون عذر، ٤ بعذر). شاشة التطبيق فيها «غائب» فقط (طلب المعلم حذف «متأخر»). ثم يُضغط زر «حفظ» الأصلي بعد تأكيد المعلم. لا نرسل طلب الحفظ بأنفسنا.
- صفحة الحضور: النموذج `form#SaveAttendStudents` لأول رصد، و`form#UpdateAttendStudents` إن رُصد الحضور من قبل (تعديل، ونافذة «تأكيد الرصد» فيها `#editReason` فيكتب المعلم السبب بنفسه). التحفيز: لكل صف `.ratings` بثلاث نجوم (`.star-1..3`) وحقل `List[i].Stars`؛ التطبيق يضغط النجمة الثالثة لكل حاضر (٣ نجمات). الغياب بدون عذر (٢) دائمًا.
- اسم المقرر: `SubjectName` في GetCal عنوان مسار الدرس («Integrated Learning: …»)، فـ«مزامنة الجدول» تأخذ الاسم من عنوان بطاقة الجدول الأسبوعي (h2، مثل «اللغة الإنجليزية») برقم المادة (`courseNames`).
- بعد «حفظ»: إن وُجد غائب جديد تفتح الصفحة نافذة «تأكيد الرصد» بأسماء الغائبين وزر «حفظ» ثانٍ يضغطه المعلم بنفسه في الصفحة المعروضة. الحفظ بـ ajax، وعند النجاح تنتقل الصفحة إلى صفحة الجدول؛ الأخطاء تظهر برسالة الصفحة (showMessage) لا بـ alert.
- زر شعار مدرستي في صفحة اليوم (`AttendanceSheet`): الدخول و«مزامنة الجدول» و«تحضير الأسبوع». التحضير من صفحة اليوم: الضغط على حصة اليوم يفتح `LessonAttendanceSheet`، تطابق حصة مدرستي برقم الحصة (`todaysLesson(for:)`) وتعرض شاشة الطلاب؛ «حفظ» بعد تأكيد المعلم يضغط «حفظ» في الصفحة ثم «حفظ» في نافذة «تأكيد الرصد» (إلا إن طلبت سببًا للتعديل)، والنجاح = انتقال الصفحة من AttendStudents.
- WE CAN (`Services/WeCan.swift`، https://hamad-eng.com، موقع المعلم): زر بعد آخر حصة اليوم يقرأ الغائبين من صفحات حصص اليوم في مدرستي (قراءة فقط)، ويطابق الفصل بالصف والشعبة (رابع أ ← ٤/أ) والطالب بالاسم داخل الفصل، ويُترك الصف الأول. يُرسل الغياب فقط: `POST /api/attendance {date, entries:[{student_id, status:"absent"}]}` مع `X-CSRF-Token` من `/api/me`. الدخول بيد المعلم في نافذة ويب. الأسماء غير المطابقة تظهر قبل الإرسال.
- السرعة: `getCalMany` يطلب أيام الأسبوع كلها معًا (Promise.all داخل الصفحة)، وأسماء المقررات محفوظة (`courseNameCache`) فلا يُفتح الجدول الأسبوعي إلا لمادة جديدة.
- «مزامنة الجدول» (نافذة مدرستي): GetCal لكل يوم من أيام الدراسة في الأسبوع الحالي (اليوم الذي يكون إجازة يؤخذ من الأسبوع القادم ثم السابق)، بلا حصص المعلم البديل، ثم بعد التأكيد `Store.importFromMadrasati` يستبدل الجدول: الحصة برقمها (`SlotNumber`) ووقتها من «توقيت الحصص»، والفصول والمواد الجديدة تُضاف للإعدادات.
- رقم المدرسة المشفر يُلتقط من أي صفحة للمعلم (`captureSchoolId`): الجدول اليومي `/Teacher/TimeTable/Index/{id}` أو الأسبوعي `TeacherSchedule?SchoolId={id}` أو `/SchoolManagment/Actions/Teacher/{id}` (الرقم نفسه). بعد دخول المعلم بنفسه في نافذة الدخول (`noteUserNavigation` يضع `loggedIn = true` فقط بدليل واضح من داخل الحساب: رابط تغيير الدور أو الخروج، لا الصفحة العامة `/` — `clearlyInside`). وكذلك `checkLogin`: الحالة «تم تسجيل الدخول» من `clearlyInside` بعد فتح صفحة المعلم، وصفحات `/Errors/` خارج الحساب؛ ونتيجة كل فحص في «ردود مدرستي» تعود النافذة للرئيسية وتتم «مزامنة الجدول» تلقائيًا بلا تأكيد (`autoSync`)، وكذلك أول فتح بجلسة قائمة لم تُزامن من قبل.
- حالة الدخول (`sessionActive`): من محتوى الصفحة لا من الرابط وحده (روابط ChangeUserType/Dashboards/Teacher = داخل الحساب؛ حقل كلمة مرور أو رابط login = خارجه). لا تفتح الصفحة الرئيسية `/` للدخول أو للبحث عن رابط الجدول: قد تكون الواجهة العامة بزر الدخول. استعمل `Madrasati.dashboard` (`/Dashboards/Schools`) ثم دور المعلم.
- رسائل الصفحة (alert/confirm) تظهر بنوافذ التطبيق (`WebDialogPopup`).
- شاشة «ردود مدرستي» (أيقونة المعلومات) تعرض آخر الردود الخام للتحقق من القيم غير المؤكدة.
- إعداد الدرس في مدرستي (تحقق منه على الموقع الحي، قراءة فقط دون حفظ):
  - الحساب قد يفتح بدور وليّ الأمر (`/Dashboards/Schools`)؛ الانتقال لدور المعلم من رابط `ChangeUserTypeToTeacherFromParent/{SchoolId}`. بدور وليّ الأمر تُفتح صفحة الجدول الأسبوعي عادية لكن GetTeacherSchedule يعيد «لايوجد جدول دراسي في هذه الفترة» بلا بطاقات؛ شعار الصفحة يدل على الدور (`ChangeUserTypeToParentFromTeacher` = معلم، `/Dashboards/Schools` = وليّ أمر)، و`planWeek` ينتقل لدور المعلم تلقائيًا (`isTeacherRole`/`switchToTeacher`). لا تفتح `TimeTable/Index` برقم مدرسة خاطئ (أنهى الجلسة مرة).
  - الجدول الأسبوعي للمعلم: `/SchoolSchedule/Schedule/TeacherSchedule?SchoolId={المشفر}`. خلاياه تُحمّل بـ `$.post(getTeacherScheduleUrl + '&week=0&ScheduleDate=yyyy/MM/dd')` (POST بلا حقول؛ `ScheduleDate` يحدد الأسبوع ولا أثر لـ `week`). يحتاج رمز `RequestVerificationToken` الذي تضيفه الصفحة لكل طلبات jQuery (`$.ajaxSettings.headers`)، فاستعمل jQuery الصفحة لا `fetch`.
  - بطاقة الحصة `.cs-lesson-card` فيها `data-day` (٠ الأحد) و`data-lecture-id` (رقم الحصة) و`data-class-id` و`data-data` (مشفر). الحالات: `no-lesson` + `schedule-card waiting` = حصة قادمة بانتظار الإعداد (معها `data-subject-id`)؛ `done` = مُعدّة، وفيها رابط `ManageLecture?SchoolId=&lectureId=&dateTicks=&subjectId=&classroomId=` (صفحة «إدارة الحصص» للعرض)؛ `incomplete` بلا رابط = مضى وقتها ولم تُعدّ، ولا تقبل الإعداد.
  - «إعداد الدرس»: الضغط على بطاقة `no-lesson` يظلّل حصص المادة نفسها التالية لكل فصل، ثم زر `#create-lesson` يرسل `#form-lesson` (POST إلى `/Teacher/Lessons/MultiLessonDetailsNew`، حقل `data` لكل بطاقة مظللة، بلا رمز حماية). الصفحة تحمّل النموذج بـ POST إلى `/Teacher/Lessons/MlutiLessonPlan` بالحقل `Data`.
  - النموذج `#LessonForm`: «المسار التعليمي للحصة» `#SelectedUnitId` (قيمته رقم المادة = `#SubjectId`)، ثم `DrawTrees(level, id)` يبني القوائم `#SelectedTrees_{n}` داخل `#trees` من GET `#hfDrawTree` (`/Teacher/Lessons/DrawTreeToClassLesson?schoolId=…&id=…`). الرد `{obj:[{Id, Id_Enc, CodeType, Title, …}], res, ClassLevel}`؛ `CodeType` = `UNIT` (قائمة `.UNITCURR`) أو `CHAP` (`.CHAPCURR`) ثم `LESSON` (آخر مستوى، قائمة متعددة `.LESSONCURR notTree` بـ select2). نوع الحصة `LessonTempleateType`: ١ درس، ٢ مراجعة، ٣ اختبار.
  - الحفظ: «حفظ كمسودة» (`.submit-form-draft`) ajax إلى `/Teacher/Lessons/SaveLastLessonPlan` بـ `IsDraft=true` ثم `showMessage('1', …)` وتبقى الصفحة. «حفظ و إنهاء» (`.submit-form-btn`) يتحقق (`validateForm`) ثم يرسل `#LessonForm` كاملًا إلى `SaveLastLessonPlan` مع `__RequestVerificationToken`؛ ويرفض بـ showMessage(2) إن لم يُضف إثراء أو واجب أو اختبار أو نشاط (إلا نوع «مراجعة»). ما يحدث بعد نجاح «حفظ و إنهاء» لم يُتحقق منه (لم نحفظ أثناء الفحص)؛ التطبيق يعدّ انتقال الصفحة من MultiLessonDetailsNew نجاحًا.
  - لا يوجد في مدرستي توزيع منهج أسبوعي: لا رقم أسبوع في شجرة الدروس ولا في صفحات الإعداد.
  - الإثراء: زر «إضافة إثراء» (`loadActivities`) يرسل POST إلى `/Teacher/LectureTools/AddActivity` (المسار والوحدة والدرس و`TimeTableId`) ويعرض «بنك الإثراءات» في `#secondPage`، وقائمته من `$.post('/Teacher/LectureTools/GetActivitiesList', {selectedUnitId, treeId, lessonsId, childOfSubject, schoolId, activityname, TimeTableId})` (رد `{success, html, totalPages}`). كل إثراء فيه زر «اختر الإثراء» `.selectActivity` بـ `addActivityToLesson('{ActivityId_Enc}')`، ويضيفه إلى `listOfActivities` في الصفحة (حقول `LectureClassLearningResources[i].ActivityType/ActivityPath/Name/ActivityId_Enc` تُرسل مع النموذج) ثم يرسل `AddActivityToLecture` في الخلفية. الإثراءات مرتبطة بالدرس المختار.
  - مسارات المواد «مقررات العام الدراسي» تضم دروس الفصلين معًا (مثلًا ٥١ درسًا في ٩ وحدات)، فالتوزيع على أسابيع العام كله لا الفصل.
- تحضير الدرس في التطبيق (`Madrasati.planWeek/openPrep/smartSelect/addEnrichment/savePrep/prepareCard`):
  - السرعة: `planWeek` لا يعيد تحميل صفحة الجدول الأسبوعي إن كانت مفتوحة، ويقرأ فروع شجرة الدروس معًا (`Promise.all`)، ويحفظ الأشجار (`lessonTrees` مع `treesDate` في `madrasati.json`) ويستعملها أسبوعًا دون قراءتها ثانية.
  - `planWeek(of:)` (قراءة فقط) يقرأ بطاقات الأسبوع من GetTeacherSchedule ويقترح لكل حصة `new` درسًا من شجرة مسارها: الفصل الذي له k حصص في الأسبوع تأخذ حصته رقم j الدرس `floor(((أسبوع-1)×k + j) × عدد الدروس / (أسابيع العام × k))`. رقم الأسبوع وعدد أسابيع العام من `Madrasati.studyWeek` (أسابيع `SchoolCalendar` للفصلين متتالية دون أسابيع الإجازة الكاملة؛ يطابق ترقيم تطبيقات التحضير الأخرى: الأسبوع ١٦ = ٤–٨ رجب ١٤٤٨).
  - `openForm` يرسل `data` بنموذج POST من داخل الصفحة (`navigate`) ثم ينتظر `#LessonForm #SelectedUnitId`. `applyChain` يختار المسار ثم كل مستوى بـ `DrawTrees` وينتظر ظهور القائمة التالية. `addEnrichment` يضغط «إضافة إثراء» ثم أول «اختر الإثراء». `savePrep` يضغط «حفظ و إنهاء» وينتظر انتقال الصفحة (ثم انتهاء تحميلها)، ورسالة showMessage غير ١ = رفض.
  - تبويب «الدرس» في نافذة الحصة (`LessonPrep`): `openPrep` يخطط أسبوع الحصة ويطابقها باليوم ورقم الحصة والفصل: `new` ← صفحة الإعداد، مُعدّة ← ManageLecture، غيرها ← رسالة. «الاختيار الذكي» يطبّق الدرس المقترح (`plannedPick`). بجانبه زر «اختيار الدرس» (`LessonPicker`): دروس المسار كلها من `lessonTrees` (تُحفظ من `planWeek`، مفتاحها `track` = رقم المادة) مجمّعة بالوحدات، ويطبّق المختار بـ `choose`. زر ✓ يسأل أولًا (مع «يُضاف إثراء تلقائيًا» إن لم يوجد تكليف وليس النوع مراجعة)، ثم إثراء ← «حفظ و إنهاء».
  - «تحضير الأسبوع» (`WeekPrepView`، من نافذة مدرستي): حصص الأسبوع (الحالي، أو القادم يوم الجمعة والسبت) مع الدرس المقترح وحالة كل حصة، والتنقل بين الأسابيع. سطر الدرس في كل حصة بانتظار الإعداد يفتح «اختيار الدرس» لتغييره. المحددة تُحضَّر بعد التأكيد واحدة واحدة بـ `prepareCard` (صفحة الإعداد ← الدرس ← إثراء ← «حفظ و إنهاء») مع شريط تقدّم، وتظهر نتيجة كل حصة.

## صفحات الترحيب ونوع المستخدم
- بعد شاشة البداية، أول مرة فقط: `OnboardingView` (اللغة، ثم «اسمك:» ثم «وظيفتك:» بخط Aref Ruqaa بحجم ٣٢ (`Resources/Fonts`، `UIAppFonts`) ولون عنوان مواعيدي `Theme.burgundy` #7B1E2E، وفيها «طالب» يمينًا و«معلم» يسارًا) في `LaunchContainer`. النوع في `UserDefaults` بالمفتاح `userRole` (`UserRole`). من كان عنده اسم أو جدول حقيقي قبل هذه الصفحات يُعدّ معلمًا ولا تظهر له (`UserRole.migrateExistingUser`).
- الطالب لا يرى شيئًا من مدرستي ولا WE CAN: لا زر الشعار في صفحة اليوم، ولا فتح الحصة للتحضير، ولا زر إرسال الغياب، ولا «أ.» قبل الاسم. يُغيَّر النوع من «الملف الشخصي».

## نسخة الويب (لمن لا يستطيع التثبيت)
- الرابط الثابت: https://hamadtov503.github.io/jadwali/ — الملفات في `web/` (صفحة واحدة `index.html` + `manifest.webmanifest` + `sw.js` للعمل بلا إنترنت + الأيقونات). تُنشر عبر GitHub Pages بـ `.github/workflows/web.yml` عند أي تغيير في `web/`، وتغييرات `web/` وحدها لا تبني IPA.
- تحاكي التطبيق: شاشة البداية، صفحات الترحيب (الاسم، معلم/طالب)، اليوم والأسبوع، تعبئة الحصة، الإعدادات، الملف الشخصي، بنفس الألوان والتقويم الدراسي. البيانات في `localStorage` بالمفتاح `jadwali.v1`. لا شيء من مدرستي ولا WE CAN في الويب.
- عند تغيير شكل أو منطق في التطبيق يخص الجدول، حدّث نسخة الويب أيضًا إن أمكن.

## الإشعارات
- قسم «التنبيهات» في الإعدادات: «قبل بدء الحصة بـ٥ دقائق» و«قبل انتهاء الحصة بـ٥ دقائق» و(للمعلم) «أخذ الغياب بعد بدء الحصة بدقيقة»، بلا إيقاف مؤقت: التنبيهات تتبع التقويم الدراسي فلا تصل في الإجازات. تنبيه قبل بدء الحصة وقبل انتهائها بـ٥ دقائق، وللمعلم فقط «حان وقت أخذ الغياب للطلاب» بعد بدء الحصة بدقيقة (`notifyAttendance`). كلها في `Notifier.reschedule`.

## التوقيت (صيفي / شتوي)
- قسم «التوقيت» في الإعدادات (بدل «اليوم الدراسي»): شريحتا «الصيفي» و«الشتوي»، وتحتهما بداية الدوام وعدد الحصص ومدة الحصة وما بين الحصص والفسحة، ثم قسم «توقيت الحصص» تحته مباشرة.
- `SchoolSettings.season` والقيم المعتادة (`dayStart`… `breakLength`) هي أوقات التوقيت المختار؛ الآخر محفوظ في `summer`/`winter` (`Timing`). `switchSeason` يبدّل بينهما؛ أول مرة يبدأ الصيفي ٧:٠٠ والشتوي ٧:١٥.
- مدرستي تعطي وقت كل حصة (StartTime/EndTime في GetCal)، فـ`Store.syncTimes` يضبط أوقات التوقيت المختار منها تلقائيًا عند قراءة حصص اليوم (`syncToday`) أو الأسبوع (`fetchWeek`): مدة الحصة الأكثر تكرارًا، وما بين الحصص (≤ ١٠ د)، والفسحة (أكبر فرق فوق ١٠ د)، وبداية الدوام من أول حصة معروفة.
