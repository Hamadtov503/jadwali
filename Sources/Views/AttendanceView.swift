import SwiftUI

/// نافذة مدرستي (زر الشعار في صفحة اليوم): الدخول ومزامنة الجدول وتحضير الأسبوع.
struct AttendanceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var m = Madrasati.shared
    @State private var screen: Screen = .home
    @State private var weekToImport: [Madrasati.WeekLesson]?
    @State private var message: String?
    /// من إشعار مساء الخميس: تحضير هذا الأسبوع، مباشرة إن ضغط المعلم «نعم» في الإشعار.
    private var week: NoticeAction.Week?

    init(week: NoticeAction.Week? = nil) {
        self.week = week
        if week != nil { _screen = State(initialValue: .weekPrep) }
    }

    enum Screen: Equatable { case home, login, diagnostics, weekPrep }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                SheetTopBar(title: title,
                            back: screen == .home ? nil : { screen = .home },
                            close: { dismiss() },
                            info: screen == .home ? { screen = .diagnostics } : nil)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                switch screen {
                case .home: home
                case .login: MadrasatiLoginView()
                case .diagnostics: MadrasatiDiagnostics()
                case .weekPrep: WeekPrepView(week: week)
                }
            }

            if let d = m.dialog {
                WebDialogPopup(dialog: d) { m.dialog = nil }
                    .zIndex(5)
            }

            if let w = weekToImport {
                ImportWeekPopup(lessons: w,
                                onYes: {
                                    Store.shared.importFromMadrasati(w)
                                    m.lastSync = Date()
                                    message = tr("تمت مزامنة الجدول", "Timetable synced")
                                },
                                onDismissed: { weekToImport = nil })
                    .zIndex(4)
            }

            if let t = message {
                MessagePopup(text: t) { message = nil }
                    .zIndex(4)
            }
        }
        // بعد الدخول (أو أول مرة بجلسة قائمة) تتم مزامنة الجدول تلقائيًا، دون فتح صفحة الجدول.
        .onChange(of: m.loggedIn) { now in
            guard now == true else { return }
            if screen == .login { screen = .home; autoSync() }
            else if screen == .home && m.lastSync == nil { autoSync() }
        }
    }

    /// مزامنة تلقائية: تستبدل الجدول بجدول مدرستي مباشرة.
    private func autoSync() {
        Task {
            guard !m.busy, let w = await m.fetchWeek(days: Store.shared.settings.schoolDays), !w.isEmpty else { return }
            Store.shared.importFromMadrasati(w)
            m.lastSync = Date()
            message = tr("تمت مزامنة الجدول: \(Fmt.n(w.count)) حصة", "Timetable synced: \(Fmt.n(w.count)) lessons")
        }
    }

    private var title: String {
        switch screen {
        case .home, .login: return tr("مدرستي", "Madrasati")
        case .diagnostics: return tr("ردود مدرستي", "Madrasati responses")
        case .weekPrep: return tr("تحضير الأسبوع", "Week preparation")
        }
    }

    private func syncWeek() {
        Task {
            guard let w = await m.fetchWeek(days: Store.shared.settings.schoolDays) else {
                // الجلسة منتهية: افتح صفحة الدخول مباشرة بدل رسالة فقط.
                if m.loggedIn == false { screen = .login }
                return
            }
            if w.isEmpty {
                message = tr("لم أجد حصصًا في جدول مدرستي", "No lessons found in the Madrasati timetable")
            } else {
                weekToImport = w
            }
        }
    }

    private var home: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    statusAction("person.badge.key.fill", tr("الدخول", "Sign in"),
                                 status: m.loggedIn == nil ? tr("جارٍ التحقق", "Checking") : (m.loggedIn == true ? tr("تم تسجيل الدخول", "Signed in") : tr("يلزم تسجيل الدخول", "Sign-in required")),
                                 ok: m.loggedIn) { screen = .login }
                    statusAction("arrow.triangle.2.circlepath", tr("مزامنة الجدول", "Sync timetable"),
                                 status: m.lastSync.map { tr("تمت المزامنة ", "Synced") + Self.syncDate($0) } ?? tr("لم تتم المزامنة", "Not synced"),
                                 ok: m.lastSync != nil) { syncWeek() }
                }
                Button { screen = .weekPrep } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 20, weight: .semibold))
                        Text(tr("تحضير الأسبوع", "Week preparation")).font(.system(.headline, design: .rounded))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.deepBrown))
                }
                .buttonStyle(.plain)
                .disabled(m.busy || m.loggedIn != true)
                .opacity(m.loggedIn == true ? 1 : 0.5)
                if m.busy {
                    ProgressView().padding(.vertical, 12)
                }
                if let e = m.lastError {
                    Text(e)
                        .font(.subheadline)
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .card()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .task { await m.checkLogin() }
    }

    static func syncDate(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Fmt.locale
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "d/M"
        return Fmt.ar(f.string(from: d))
    }

    /// زر بحالة: أخضر إن تمّ، أحمر إن لم يتم، ورمادي أثناء التحقق.
    private func statusAction(_ icon: String, _ label: String, status: String, ok: Bool?,
                              _ action: @escaping () -> Void) -> some View {
        let color: Color = ok == nil ? Theme.muted : (ok == true ? Theme.green : .red)
        return Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 22, weight: .semibold))
                    .foregroundColor(color)
                Text(label).font(.caption.weight(.semibold))
                    .foregroundColor(Theme.fg)
                HStack(spacing: 4) {
                    Image(systemName: ok == true ? "checkmark.circle.fill" : (ok == false ? "xmark.circle.fill" : "clock"))
                    Text(status)
                }
                .font(.caption2.weight(.semibold))
                .foregroundColor(color)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .card()
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(color.opacity(0.6), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .disabled(m.busy)
    }
}

/// تحضير حصة من صفحة اليوم: يجد حصة مدرستي المطابقة (اليوم نفسه ورقم الحصة) ويعرض طلابها.
struct LessonAttendanceSheet: View {
    let item: ClassItem
    /// ضغط المعلم «نعم، الجميع حاضر» في إشعار الحصة: يُحفظ مرة واحدة فور ظهور الطلاب.
    @State private var allPresent: Bool
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var m = Madrasati.shared
    @State private var lesson: MLesson?
    @State private var problem: String?
    @State private var needsLogin = false
    @State private var showLogin = false
    @State private var mode: Mode = .attendance

    enum Mode { case attendance, prep }

    init(item: ClassItem, allPresent: Bool = false) {
        self.item = item
        _allPresent = State(initialValue: allPresent)
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                SheetTopBar(title: title,
                            back: showLogin ? { showLogin = false; Task { await find() } } : nil,
                            close: { dismiss() },
                            info: nil)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                if !showLogin {
                    modeTabs
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                }
                if showLogin {
                    MadrasatiLoginView()
                } else if let l = lesson, mode == .prep {
                    LessonPrep(lesson: l)
                } else if let l = lesson, Weekdays.minutes(of: Date()) >= item.start {
                    LectureAttendance(lesson: l, allPresent: $allPresent, onLogin: { showLogin = true }, onSaved: { dismiss() })
                } else if lesson != nil {
                    VStack {
                        Spacer()
                        Text(tr("التحضير في مدرستي يبدأ مع بداية الحصة", "Attendance in Madrasati opens when the lesson starts"))
                            .font(.system(.headline, design: .rounded))
                            .foregroundColor(Theme.muted)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding(24)
                } else if let p = problem {
                    VStack(spacing: 16) {
                        Spacer()
                        Text(p)
                            .font(.system(.headline, design: .rounded))
                            .foregroundColor(Theme.muted)
                            .multilineTextAlignment(.center)
                        if needsLogin { LoginButton { showLogin = true } }
                        Spacer()
                    }
                    .padding(24)
                } else {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            }

            if let d = m.dialog {
                WebDialogPopup(dialog: d) { m.dialog = nil }
                    .zIndex(5)
            }
        }
        .task { await find() }
        // بعد الدخول تعود الحصة وحدها.
        .onChange(of: m.loggedIn) { now in
            guard now == true, showLogin else { return }
            showLogin = false
            Task { await find() }
        }
    }

    private var title: String {
        let name = item.title
        if let p = item.period { return tr("\(name) · الحصة \(Fmt.n(p))", "\(name) · Period \(Fmt.n(p))") }
        return name
    }

    /// تحضير الطلاب أو تحضير الدرس.
    private var modeTabs: some View {
        HStack(spacing: 4) {
            tab(.attendance, icon: "person.2.fill", label: tr("الحضور", "Attendance"))
            tab(.prep, icon: "text.book.closed.fill", label: tr("الدرس", "Lesson"))
        }
        .padding(4)
        .background(Capsule().fill(Theme.surface2))
    }

    private func tab(_ m: Mode, icon: String, label: String) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.2)) { mode = m } } label: {
            Label(label, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(mode == m ? .white : Theme.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Capsule().fill(mode == m ? Theme.deepBrown : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == m ? .isSelected : [])
    }

    private func find() async {
        problem = nil
        needsLogin = false
        await m.settle()
        // الجلسة منتهية: زر الدخول فورًا بدل انتظار صفحات سترفض.
        if m.loggedIn == false {
            problem = tr("سجّل الدخول إلى مدرستي أولًا", "Sign in to Madrasati first")
            needsLogin = true
            if allPresent { BackgroundWork.shared.tell(tr("لم يُحفظ الحضور بعد. افتح التطبيق لإكماله.", "Attendance isn't saved yet. Open the app to finish.")) }
            return
        }
        if let l = m.todaysLesson(for: item) { lesson = l; return }
        await m.syncToday()
        if let l = m.todaysLesson(for: item) { lesson = l; return }
        if !m.isOnSchoolSite || m.lastError == MadrasatiError.notLoggedIn.errorDescription {
            problem = tr("سجّل الدخول إلى مدرستي أولًا", "Sign in to Madrasati first")
            needsLogin = true
        } else if let e = m.lastError {
            problem = e
        } else {
            problem = tr("لم أجد هذه الحصة في جدول مدرستي اليوم", "This lesson isn't in today's Madrasati timetable")
        }
    }
}

private struct LoginButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(tr("الدخول إلى مدرستي", "Sign in to Madrasati"), systemImage: "person.badge.key.fill")
                .font(.system(.headline, design: .rounded))
                .foregroundColor(.white)
                .padding(.horizontal, 22)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.deepBrown))
        }
        .buttonStyle(.plain)
    }
}

/// شريط أعلى النوافذ: رجوع أو إغلاق، والعنوان، وزر معلومات اختياري.
struct SheetTopBar: View {
    let title: String
    var back: (() -> Void)?
    var close: () -> Void
    var info: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            if let b = back {
                round(Lang.en ? "chevron.left" : "chevron.right", tr("رجوع", "Back"), b)
            } else {
                round("xmark", tr("إغلاق", "Close"), close)
            }
            Spacer()
            Text(title)
                .font(.system(.headline, design: .rounded))
                .foregroundColor(Theme.onBg)
                .lineLimit(1)
            Spacer()
            if let i = info {
                round("info.circle", tr("ردود مدرستي", "Madrasati responses"), i)
            } else {
                Color.clear.frame(width: 40, height: 40)
            }
        }
    }

    private func round(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.onBg)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.onBg.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// صفحة الدخول إلى مدرستي داخل التطبيق.
struct MadrasatiLoginView: View {
    var body: some View {
        MadrasatiWebView()
            .onAppear {
                let m = Madrasati.shared
                m.noteDirection()
                // لوحة الحساب لا الصفحة الرئيسية (/): الرئيسية قد تُظهر زر الدخول مع أن الجلسة قائمة،
                // واللوحة تتحول لصفحة الدخول فقط إن انتهت الجلسة فعلًا.
                let path = m.webView.url?.path ?? ""
                if m.webView.url == nil || !m.isOnSchoolSite || path.isEmpty || path == "/" || path.lowercased().contains("/errors/") {
                    m.webView.load(URLRequest(url: Madrasati.dashboard))
                }
            }
    }
}

/// آخر ردود مدرستي الخام للتحقق.
struct MadrasatiDiagnostics: View {
    @ObservedObject private var m = Madrasati.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Button { Task { await m.inspectCurrentPage() } } label: {
                    Label(tr("فحص الصفحة المفتوحة", "Inspect the open page"), systemImage: "doc.text.magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.deepBrown))
                }
                .buttonStyle(.plain)
                if m.diagnostics.isEmpty {
                    Text(tr("لا توجد ردود بعد", "No responses yet")).foregroundColor(Theme.muted)
                }
                ForEach(Array(m.diagnostics.enumerated()), id: \.offset) { _, t in
                    Text(t)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(Theme.fg)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .card()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }
}

/// شاشة تحضير حصة: الكل حاضر، والضغط على «غائب» لكل طالب (بعذر). لا «متأخر»: المعلم لا يحتاجه.
struct LectureAttendance: View {
    let lesson: MLesson
    @Binding var allPresent: Bool
    var onLogin: () -> Void = {}
    var onSaved: () -> Void = {}
    @ObservedObject private var m = Madrasati.shared
    @State private var info: Madrasati.PageInfo?
    @State private var marks: [Int: MMark] = [:]
    @State private var loading = true
    @State private var error: String?
    @State private var showPage = false
    @State private var confirmSend = false
    /// الحفظ الجاري من «نعم» في الإشعار: السبب المعتاد يُكتب دون سؤال.
    @State private var fromNotice = false
    @State private var saving = false
    @State private var savedMessage: String?
    /// الحفظ لم يُسجَّل في مدرستي.
    @State private var failMessage: String?
    /// مدرستي تطلب «سبب التعديل» قبل الحفظ؛ يكتبه المعلم هنا (بالعربية لأنه يُحفظ في مدرستي).
    @State private var askReason = false
    @State private var reason = "رصد حضور الحصة"
    /// الحفظ تم (من زر التطبيق أو من الصفحة نفسها).
    @State private var finished = false
    /// آخر عدد قرأناه من صفحة التحضير (الطلاب، الغائبون): يُعرض بعد انتقال الصفحة عند الحفظ منها.
    @State private var lastCounts: (total: Int, absent: Int)?

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if loading {
                    Spacer()
                    ProgressView()
                    Spacer()
                } else if let e = error {
                    Spacer()
                    Text(e).foregroundColor(.red).multilineTextAlignment(.center).padding()
                    if m.loggedIn == false { LoginButton(action: onLogin) }
                    Spacer()
                } else if let info = info {
                    if m.isRecorded(lesson) {
                        recordedBanner
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }
                    counts(info)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(info.students) { s in
                                studentRow(s)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 110)
                    }
                }
            }

            if showPage {
                VStack(spacing: 0) {
                    MadrasatiWebView()
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                        .padding(.horizontal, 8)
                    Color.clear.frame(height: 90)
                }
                .background(Theme.bg)
                .transition(.opacity)
            }

            VStack {
                Spacer()
                bottomBar
            }

            if confirmSend {
                ConfirmPopup(title: tr("حفظ التحضير في مدرستي؟", "Save attendance in Madrasati?"), icon: "checkmark",
                             onYes: { send() },
                             onDismissed: { confirmSend = false })
                    .zIndex(3)
            }

            if askReason {
                ReasonPopup(reason: $reason,
                            onSave: { sendReason() },
                            onDismissed: { askReason = false })
                    .zIndex(3)
            }

            if saving {
                Color.black.opacity(0.2).ignoresSafeArea()
                ProgressView().scaleEffect(1.3)
            }

            if let t = savedMessage {
                MessagePopup(text: t) { savedMessage = nil; onSaved() }
                    .zIndex(4)
            }

            if let t = failMessage {
                MessagePopup(text: t) { failMessage = nil }
                    .zIndex(4)
            }
        }
        .task {
            await openPage()
            if allPresent {
                allPresent = false
                // غائبون من حصة سابقة اليوم: يراجعهم المعلم ويحفظ بنفسه.
                if error == nil, !m.isRecorded(lesson), m.absentEarlier(for: lesson).isEmpty {
                    fromNotice = true
                    send()
                } else if !m.isRecorded(lesson) {
                    BackgroundWork.shared.tell(tr("لم يُحفظ الحضور بعد. افتح التطبيق لإكماله.", "Attendance isn't saved yet. Open the app to finish."))
                }
            }
            await watchPage()
        }
    }

    private func openPage() async {
        loading = true
        error = nil
        do {
            let i = try await m.openLecture(lesson)
            info = i
            // الغائبون المسجلون من قبل يظهرون غائبين.
            marks = Dictionary(uniqueKeysWithValues: Set(i.absent).map { ($0, MMark.absent) })
            if !m.isRecorded(lesson) {
                let earlier = m.absentEarlier(for: lesson)
                for s in i.students where !s.studentId.isEmpty && earlier.contains(s.studentId) { marks[s.index] = .absent }
            }
            if !i.students.isEmpty { lastCounts = (i.students.count, i.absent.count) }
            if !i.hasForm || i.students.isEmpty {
                if i.outside {
                    error = tr("انتهت جلسة مدرستي. سجّل الدخول من زر مدرستي في صفحة اليوم ثم أعد فتح الحصة.", "The Madrasati session has ended. Sign in from the Madrasati button on the day page, then reopen the lesson.")
                } else if !i.message.isEmpty {
                    error = tr("لم تظهر قائمة الطلاب. رسالة مدرستي: «\(i.message)»", "The student list didn't appear. Madrasati says: “\(i.message)”")
                } else {
                    error = tr("لم أجد قائمة الطلاب في صفحة الحصة. اعرض الصفحة للتحقق.", "The student list wasn't found on the lesson page. Show the page to check.")
                }
            }
        } catch {
            if Task.isCancelled { return }
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }

    /// «تم التحضير» لحصة رُصد حضورها، مع العدد إن حُضّرت من التطبيق.
    private var recordedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 18, weight: .semibold))
            Text(tr("تم التحضير", "Attendance taken"))
                .font(.system(.headline, design: .rounded))
            Spacer(minLength: 0)
            if let c = m.counts(for: lesson) {
                Text(tr("حاضر \(Fmt.n(c.present)) · غائب \(Fmt.n(c.absent))", "\(c.present) present · \(c.absent) absent"))
                    .font(.subheadline.weight(.semibold))
            }
        }
        .foregroundColor(Theme.green)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.green.opacity(0.12)))
    }

    /// انتقلت الصفحة بعد الحفظ: نتأكد من جدول مدرستي (HasAttendance) أن الحضور سُجّل، ثم تُحفظ الأعداد
    /// (بلا أسماء) وتظهر «تم التحضير». إن لم يُسجَّل تُعاد صفحة الحصة ليعيد المعلم الحفظ.
    private func succeed(present p: Int, absent a: Int) async {
        guard !finished else { return }
        finished = true
        saving = true
        let recorded = await m.verifyRecorded(lesson)
        saving = false
        if recorded == false {
            finished = false
            await openPage()
            failMessage = tr("لم يُحفظ التحضير في مدرستي. اضغط «حفظ» مرة ثانية.",
                             "Attendance wasn't saved in Madrasati. Press “Save” again.")
            BackgroundWork.shared.tell(failMessage ?? "")
            return
        }
        let ids = (info?.students ?? []).filter { marks[$0.index] == .absent }.map(\.studentId)
        m.markRecorded(lesson, present: p, absent: a, absentIds: ids.count == a ? ids : [])
        withAnimation { showPage = false }
        savedMessage = tr("تم التحضير في مدرستي\nحاضر \(Fmt.n(p)) · غائب \(Fmt.n(a))",
                          "Attendance saved in Madrasati\n\(p) present · \(a) absent")
        BackgroundWork.shared.tell("\(lesson.className)\n\(savedMessage ?? "")")
        BackgroundWork.shared.release()
    }

    /// يتابع صفحة التحضير: إن حفظ المعلم من الصفحة نفسها (مثل كتابة سبب التعديل) فانتقلت
    /// الصفحة إلى صفحة الجدول، يظهر «تم التحضير» بآخر عدد قُرئ منها. قراءة فقط.
    private func watchPage() async {
        while !Task.isCancelled && !finished {
            try? await Task.sleep(nanoseconds: 800_000_000)
            if saving || finished || lastCounts == nil { continue }
            if let c = await m.pageCounts() { lastCounts = c; continue }
            guard let p = m.webView.url?.path.lowercased(), !p.contains("attendstudents"),
                  !p.contains("managelecture"), !p.contains("login"), !p.contains("errors"),
                  let c = lastCounts else { continue }
            await succeed(present: c.total - c.absent, absent: c.absent)
        }
    }

    private func counts(_ info: Madrasati.PageInfo) -> some View {
        let absent = marks.values.filter { $0 == .absent }.count
        let present = info.students.count - absent
        return HStack(spacing: 10) {
            stat(present, tr("حاضر", "Present"), Theme.green)
            stat(absent, tr("غائب", "Absent"), .red)
        }
    }

    private func stat(_ n: Int, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(Fmt.n(n)).font(.system(.title3, design: .rounded).weight(.bold)).foregroundColor(color)
            Text(label).font(.caption).foregroundColor(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .card()
    }

    private func studentRow(_ s: MStudent) -> some View {
        let mark = marks[s.index] ?? .present
        return HStack(spacing: 10) {
            Text(s.name)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .foregroundColor(Theme.fg)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            markButton(icon: "xmark", label: tr("غائب", "Absent"), color: .red, on: mark == .absent) {
                marks[s.index] = mark == .absent ? nil : .absent
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .fill(mark == .absent ? Color.red.opacity(0.12) : Theme.surface))
    }

    private func markButton(icon: String, label: String, color: Color, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 18, weight: .bold))
                Text(label).font(.caption2.weight(.semibold))
            }
            .foregroundColor(on ? .white : color)
            .frame(width: 60, height: 54)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? color : color.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { showPage.toggle() } } label: {
                Image(systemName: showPage ? "list.bullet" : "globe")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Theme.fg)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(Theme.surface))
                    .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showPage ? tr("قائمة الطلاب", "Student list") : tr("صفحة مدرستي", "Madrasati page"))

            Button { confirmSend = true } label: {
                Label(tr("حفظ", "Save"), systemImage: "checkmark")
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.deepBrown))
            }
            .buttonStyle(.plain)
            .disabled(info?.hasForm != true || loading || saving)
            .opacity(info?.hasForm == true && !loading ? 1 : 0.5)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    /// يعبّئ الصفحة الأصلية ثم يضغط زرّها «حفظ»، ثم «حفظ» في نافذة «تأكيد الرصد» إن ظهرت.
    /// إن لم يتأكد الحفظ تُعرض الصفحة ليرى المعلم النتيجة بنفسه.
    private func send() {
        BackgroundWork.shared.hold(120)
        Task {
            saving = true
            defer { saving = false }
            do {
                _ = try await m.fill(marks)
                await handle(try await m.pressSave())
            } catch {
                let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.error = text
                BackgroundWork.shared.tell(tr("لم يُحفظ الحضور: \(text)", "Attendance wasn't saved: \(text)"))
            }
        }
    }

    /// مدرستي طلبت «سبب التعديل»: يُرسل ما كتبه المعلم ويُضغط «حفظ» في نافذتها.
    private func sendReason() {
        BackgroundWork.shared.hold(120)
        Task {
            saving = true
            defer { saving = false }
            do {
                await handle(try await m.confirmReason(reason))
            } catch {
                let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.error = text
                BackgroundWork.shared.tell(tr("لم يُحفظ الحضور: \(text)", "Attendance wasn't saved: \(text)"))
            }
        }
    }

    private func handle(_ state: Madrasati.SaveState) async {
        if state != .saved, !(state == .needsReason && fromNotice) {
            BackgroundWork.shared.tell(tr("لم يُحفظ الحضور بعد. افتح التطبيق لإكماله.", "Attendance isn't saved yet. Open the app to finish."))
        }
        switch state {
        case .saved:
            let total = info?.students.count ?? 0
            let absent = marks.values.filter { $0 == .absent }.count
            await succeed(present: total - absent, absent: absent)
        case .noButton:
            error = tr("لم أجد زر «حفظ» في الصفحة.", "The “Save” button wasn't found on the page.")
        case .needsReason:
            if fromNotice { fromNotice = false; sendReason() } else { askReason = true }
        case .rejected(let msg):
            // رسالة مدرستي نفسها (بالعربية)، مثل «لا يوجد تعديلات للحفظ».
            failMessage = msg.isEmpty ? tr("رفضت مدرستي الحفظ.", "Madrasati refused the save.") : msg
        case .unknown:
            withAnimation { showPage = true }
        }
    }
}

/// «سبب التعديل» الذي تطلبه مدرستي قبل حفظ الحضور (حتى ١٦٠ حرفًا، وتعديل واحد في اليوم).
private struct ReasonPopup: View {
    @Binding var reason: String
    var onSave: () -> Void
    var onDismissed: () -> Void

    var body: some View {
        PopupShell(onDismissed: onDismissed) { close in
            VStack(spacing: 14) {
                Text(tr("سبب التعديل", "Reason for the change"))
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.fg)
                Text(tr("لن تتمكن من تعديل الحضور مرة أخرى اليوم", "You won't be able to change attendance again today"))
                    .font(.footnote)
                    .foregroundColor(Theme.muted)
                    .multilineTextAlignment(.center)
                TextField("", text: $reason)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
                    .onChange(of: reason) { v in if v.count > 160 { reason = String(v.prefix(160)) } }
                HStack(spacing: 10) {
                    Button { close { onSave() } } label: {
                        Text(tr("حفظ", "Save"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.deepBrown))
                    }
                    .buttonStyle(.plain)
                    .disabled(reason.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button { close(nil) } label: {
                        Text(tr("رجوع", "Back"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(Theme.fg)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: Color.black.opacity(0.18), radius: 24, x: 0, y: 10)
            )
            .padding(.horizontal, 32)
        }
    }
}

/// رسائل صفحة مدرستي (تنبيه أو تأكيد) بنوافذ التطبيق.
struct WebDialogPopup: View {
    let dialog: Madrasati.WebDialog
    var onDone: () -> Void
    @State private var answered = false

    var body: some View {
        PopupShell(onDismissed: {
            if !answered { dialog.answer(false) }
            onDone()
        }) { close in
            VStack(spacing: 16) {
                Text(dialog.message)
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.fg)
                    .multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    choice(dialog.isConfirm ? tr("نعم", "Yes") : tr("حسنًا", "OK")) {
                        answered = true
                        dialog.answer(true)
                        close(nil)
                    }
                    if dialog.isConfirm {
                        choice(tr("لا", "No")) { close(nil) }
                    }
                }
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: Color.black.opacity(0.18), radius: 24, x: 0, y: 10)
            )
            .padding(.horizontal, 36)
        }
    }

    private func choice(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.fg)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
        }
        .buttonStyle(.plain)
    }
}

/// تأكيد استيراد جدول مدرستي مع ملخص ما سيُستورد.
struct ImportWeekPopup: View {
    let lessons: [Madrasati.WeekLesson]
    var onYes: () -> Void
    var onDismissed: () -> Void

    var body: some View {
        PopupShell(onDismissed: onDismissed) { close in
            VStack(spacing: 16) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Theme.deepBrown))
                Text(tr("استبدال جدولك بجدول مدرستي؟", "Replace your timetable with the Madrasati one?"))
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.fg)
                    .multilineTextAlignment(.center)
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        stat(lessons.count, tr("حصة", "lessons"))
                        stat(Set(lessons.map(\.weekday)).count, tr("أيام", "days"))
                    }
                    HStack(spacing: 8) {
                        stat(Set(lessons.map(\.className).filter { !$0.isEmpty }).count, tr("فصول", "classes"))
                        stat(Set(lessons.map(\.subject).filter { !$0.isEmpty }).count, tr("مواد", "subjects"))
                    }
                }
                HStack(spacing: 28) {
                    choice("checkmark", tr("نعم", "Yes"), Theme.green) { close { onYes() } }
                    choice("xmark", tr("لا", "No"), .red) { close(nil) }
                }
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: Color.black.opacity(0.18), radius: 24, x: 0, y: 10)
            )
            .padding(.horizontal, 44)
        }
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(Fmt.n(n))
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundColor(Theme.fg)
            Text(label).font(.caption).foregroundColor(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
    }

    /// زر دائري بأيقونة فقط: ✓ أخضر أو ✗ أحمر.
    private func choice(_ icon: String, _ label: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 58, height: 58)
                .background(Circle().fill(color))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// تحضير الدرس: صفحة «إعداد الدرس» في مدرستي ظاهرة (من الجدول الأسبوعي للمعلم)، وزر «الاختيار الذكي»
/// يختار درس الأسبوع فيها، وزر الحفظ (بعد تأكيد المعلم) يضيف إثراءً إن لم يوجد تكليف ثم يضغط «حفظ و إنهاء».
struct LessonPrep: View {
    let lesson: MLesson
    @ObservedObject private var m = Madrasati.shared
    @State private var loading = true
    @State private var state: Madrasati.PrepState?
    @State private var error: String?
    @State private var message: String?
    @State private var picking = false
    @State private var saving = false
    @State private var confirm: Madrasati.PrepStatus?
    @State private var choosing = false

    private var weekInfo: (week: Int, total: Int)? {
        Madrasati.studyWeek(of: Madrasati.lessonDate(lesson) ?? Date())
    }

    private var isForm: Bool { state == .form }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                MadrasatiWebView()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    .padding(.horizontal, 8)
                Color.clear.frame(height: isForm ? 90 : 0)
            }
            if loading {
                ProgressView()
            } else if case .unavailable(let why)? = state {
                VStack {
                    Spacer()
                    Text(why)
                        .font(.system(.headline, design: .rounded))
                        .foregroundColor(Theme.muted)
                        .multilineTextAlignment(.center)
                        .padding(24)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .background(Theme.bg)
            }
            if isForm {
                VStack {
                    Spacer()
                    HStack(spacing: 12) {
                        Button { Task { await pick() } } label: {
                            HStack(spacing: 8) {
                                if picking { ProgressView().tint(.white) } else { Image(systemName: "wand.and.stars") }
                                Text(weekInfo.map { tr("الاختيار الذكي · الأسبوع \(Fmt.n($0.week))", "Smart pick · Week \(Fmt.n($0.week))") } ?? tr("الاختيار الذكي", "Smart pick"))
                            }
                            .font(.system(.headline, design: .rounded))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.deepBrown))
                        }
                        .buttonStyle(.plain)
                        .disabled(picking || saving || m.plannedPick?.chain == nil)
                        .opacity(m.plannedPick?.chain == nil ? 0.5 : 1)
                        .accessibilityLabel(tr("الاختيار الذكي", "Smart pick"))

                        Button { choosing = true } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 56, height: 56)
                                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.deepBrown))
                        }
                        .buttonStyle(.plain)
                        .disabled(picking || saving || m.lessons(for: m.plannedPick).isEmpty)
                        .opacity(m.lessons(for: m.plannedPick).isEmpty ? 0.5 : 1)
                        .accessibilityLabel(tr("اختيار الدرس", "Choose lesson"))

                        Button { Task { await askSave() } } label: {
                            Group {
                                if saving { ProgressView().tint(.white) } else { Image(systemName: "checkmark") }
                            }
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 56, height: 56)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.deepBrown))
                        }
                        .buttonStyle(.plain)
                        .disabled(picking || saving)
                        .accessibilityLabel(tr("حفظ إعداد الدرس", "Save lesson preparation"))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
            if let st = confirm {
                ConfirmPopup(title: (st.inPerson ? tr("الدرس: حضوري", "Lesson: in person") : tr("تنبيه: الدرس عن بعد", "Note: remote lesson")) + "\n" + (st.needsEnrichment ? tr("حفظ إعداد الدرس في مدرستي؟\nيُضاف إثراء تلقائيًا", "Save lesson preparation in Madrasati?\nAn enrichment is added automatically") : tr("حفظ إعداد الدرس في مدرستي؟", "Save lesson preparation in Madrasati?")),
                             icon: "checkmark",
                             onYes: { Task { await save(addEnrichment: st.needsEnrichment) } },
                             onDismissed: { confirm = nil })
                    .zIndex(3)
            }
            if let msg = message ?? error {
                MessagePopup(text: msg) { message = nil; error = nil }
                    .zIndex(4)
            }
        }
        .task { await open() }
        .sheet(isPresented: $choosing) {
            LessonPicker(lessons: m.lessons(for: m.plannedPick), current: m.plannedPick?.chain) { l in
                Task { await choose(l) }
            }
            .environment(\.locale, Fmt.locale)
        }
    }

    private func choose(_ l: Madrasati.TreeLesson) async {
        picking = true
        defer { picking = false }
        do { try await m.choose(l) } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func open() async {
        loading = true
        do { state = try await m.openPrep(lesson) } catch {
            if Task.isCancelled { return }
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }

    private func pick() async {
        picking = true
        defer { picking = false }
        do {
            let r = try await m.smartSelect()
            let path = r.path.isEmpty ? "" : r.path.joined(separator: " · ") + "\n"
            message = tr("\(path)\(r.lesson)\nالدرس \(Fmt.n(r.index + 1)) من \(Fmt.n(r.total))", "\(path)\(r.lesson)\nLesson \(Fmt.n(r.index + 1)) of \(Fmt.n(r.total))")
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func askSave() async {
        do {
            let st = try await m.prepStatus()
            if st.lessons == 0 { message = tr("اختر الدرس أولًا", "Choose the lesson first"); return }
            confirm = st
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func save(addEnrichment: Bool) async {
        saving = true
        defer { saving = false }
        do {
            if addEnrichment { _ = try await m.addEnrichment() }
            let r = try await m.savePrep()
            message = r.message
            if r.ok { state = try await m.openPrep(lesson) }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

