import SwiftUI

/// التحضير في منصة مدرستي: حصص اليوم، ثم شاشة لكل حصة، ثم تعبئة الصفحة الأصلية والضغط على «حفظ».
struct AttendanceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var m = Madrasati.shared
    @State private var screen: Screen = .home
    @State private var weekToImport: [Madrasati.WeekLesson]?
    @State private var message: String?

    enum Screen: Equatable {
        case home, login, diagnostics
        case lecture(MLesson)
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                switch screen {
                case .home: home
                case .login: login
                case .diagnostics: diagnostics
                case .lecture(let l): LectureAttendance(lesson: l)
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
                                    message = "تم استيراد الجدول"
                                },
                                onDismissed: { weekToImport = nil })
                    .zIndex(4)
            }

            if let t = message {
                MessagePopup(text: t) { message = nil }
                    .zIndex(4)
            }
        }
    }

    private func importWeek() {
        Task {
            guard let w = await m.fetchWeek(days: Store.shared.settings.schoolDays) else { return }
            if w.isEmpty {
                message = "لم أجد حصصًا في جدول مدرستي"
            } else {
                weekToImport = w
            }
        }
    }

    // MARK: - Top bar

    private var title: String {
        switch screen {
        case .home: return "التحضير"
        case .login: return "مدرستي"
        case .diagnostics: return "ردود مدرستي"
        case .lecture(let l): return "\(l.className) · الحصة \(Fmt.n(l.slot))"
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if screen == .home {
                roundButton("xmark", label: "إغلاق") { dismiss() }
            } else {
                roundButton("chevron.right", label: "رجوع") {
                    let wasLogin = screen == .login
                    screen = .home
                    if wasLogin { Task { await m.syncToday() } }
                }
            }
            Spacer()
            Text(title)
                .font(.system(.headline, design: .rounded))
                .foregroundColor(Theme.onBg)
                .lineLimit(1)
            Spacer()
            if screen == .home {
                roundButton("info.circle", label: "ردود مدرستي") { screen = .diagnostics }
            } else {
                Color.clear.frame(width: 40, height: 40)
            }
        }
    }

    private func roundButton(_ icon: String, label: String, _ action: @escaping () -> Void) -> some View {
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

    // MARK: - Home

    private var home: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    bigAction("person.badge.key.fill", "الدخول") { screen = .login }
                    bigAction("arrow.clockwise", "تحديث اليوم") { Task { await m.syncToday() } }
                    bigAction("square.and.arrow.down", "استيراد الجدول") { importWeek() }
                }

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

                let list = m.todaysLessons
                if list.isEmpty && !m.busy {
                    Text("لا توجد حصص لليوم")
                        .font(.system(.headline, design: .rounded))
                        .foregroundColor(Theme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .card()
                }
                ForEach(list) { l in
                    Button { screen = .lecture(l) } label: { lessonRow(l) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    private func bigAction(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 22, weight: .semibold))
                Text(label).font(.caption.weight(.semibold))
            }
            .foregroundColor(Theme.fg)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .card()
        }
        .buttonStyle(.plain)
        .disabled(m.busy)
    }

    private func isNow(_ l: MLesson) -> Bool {
        let now = Weekdays.minutes(of: Date())
        func mins(_ s: String) -> Int? {
            let p = s.split(separator: ":").compactMap { Int($0) }
            return p.count >= 2 ? p[0] * 60 + p[1] : nil
        }
        guard let a = mins(l.start), let b = mins(l.end) else { return false }
        return a <= now && now < b
    }

    private func lessonRow(_ l: MLesson) -> some View {
        let now = isNow(l)
        return HStack(spacing: 12) {
            Text(Fmt.n(l.slot))
                .font(.system(.headline, design: .rounded).monospacedDigit())
                .foregroundColor(now ? .white : Theme.fg)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(now ? Theme.deepBrown : Theme.surface2))
            VStack(alignment: .leading, spacing: 2) {
                Text(l.className)
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.fg)
                Text(Fmt.ar("\(l.start) - \(l.end)"))
                    .font(.caption)
                    .foregroundColor(Theme.muted)
            }
            Spacer()
            if l.hasAttendance {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(Theme.green)
                    .accessibilityLabel("محضّرة")
            }
            Image(systemName: "chevron.left")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.muted)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .fill(now ? SubjectColor.orange.soft : Theme.surface))
    }

    // MARK: - Login

    private var login: some View {
        MadrasatiWebView()
            .onAppear {
                if m.webView.url == nil || !m.isOnSchoolSite {
                    m.webView.load(URLRequest(url: Madrasati.base))
                }
            }
    }

    // MARK: - Diagnostics

    private var diagnostics: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if m.diagnostics.isEmpty {
                    Text("لا توجد ردود بعد").foregroundColor(Theme.muted)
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

/// شاشة تحضير حصة: الكل حاضر، والضغط على «غائب» أو «متأخر» لكل طالب.
struct LectureAttendance: View {
    let lesson: MLesson
    @ObservedObject private var m = Madrasati.shared
    @State private var info: Madrasati.PageInfo?
    @State private var marks: [Int: MMark] = [:]
    @State private var loading = true
    @State private var error: String?
    @State private var showPage = false
    @State private var confirmSend = false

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
                    Spacer()
                } else if let info = info {
                    counts(info)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(info.students) { s in
                                studentRow(s, hasLate: info.hasLate)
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
                ConfirmPopup(title: "إرسال التحضير إلى مدرستي؟", icon: "paperplane.fill",
                             onYes: { send() },
                             onDismissed: { confirmSend = false })
                    .zIndex(3)
            }
        }
        .task { await openPage() }
    }

    private func openPage() async {
        loading = true
        error = nil
        do {
            let i = try await m.openLecture(lesson)
            info = i
            marks = [:]
            if !i.hasForm || i.students.isEmpty {
                error = "لم أجد قائمة الطلاب في صفحة الحصة. اعرض الصفحة للتحقق."
            }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }

    private func counts(_ info: Madrasati.PageInfo) -> some View {
        let absent = marks.values.filter { $0 == .absent }.count
        let late = marks.values.filter { $0 == .late }.count
        let present = info.students.count - absent - late
        return HStack(spacing: 10) {
            stat(present, "حاضر", Theme.green)
            stat(absent, "غائب", .red)
            stat(late, "متأخر", Theme.orange)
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

    private func studentRow(_ s: MStudent, hasLate: Bool) -> some View {
        let mark = marks[s.index] ?? .present
        return HStack(spacing: 10) {
            Text(s.name)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .foregroundColor(Theme.fg)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            markButton(icon: "xmark", label: "غائب", color: .red, on: mark == .absent) {
                marks[s.index] = mark == .absent ? nil : .absent
            }
            if hasLate {
                markButton(icon: "clock.fill", label: "متأخر", color: Theme.orange, on: mark == .late) {
                    marks[s.index] = mark == .late ? nil : .late
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .fill(mark == .absent ? Color.red.opacity(0.12) : (mark == .late ? SubjectColor.orange.soft : Theme.surface)))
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
            .accessibilityLabel(showPage ? "قائمة الطلاب" : "صفحة مدرستي")

            Button { confirmSend = true } label: {
                Label("إرسال", systemImage: "paperplane.fill")
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.deepBrown))
            }
            .buttonStyle(.plain)
            .disabled(info?.hasForm != true || loading)
            .opacity(info?.hasForm == true && !loading ? 1 : 0.5)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    /// يعبّئ الصفحة الأصلية ثم يضغط زرّها «حفظ»، ويعرض الصفحة ليرى المعلم النتيجة.
    private func send() {
        Task {
            do {
                _ = try await m.fill(marks)
                // إن فتحت مدرستي نافذة «تأكيد الرصد» يراها المعلم في الصفحة ويضغط «حفظ» فيها بنفسه.
                let state = try await m.pressSave()
                withAnimation { showPage = true }
                if state == .noButton { error = "لم أجد زر «حفظ» في الصفحة." }
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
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
                    choice(dialog.isConfirm ? "نعم" : "حسنًا") {
                        answered = true
                        dialog.answer(true)
                        close(nil)
                    }
                    if dialog.isConfirm {
                        choice("لا") { close(nil) }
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
                Text("استبدال جدولك بجدول مدرستي؟")
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.fg)
                    .multilineTextAlignment(.center)
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        stat(lessons.count, "حصة")
                        stat(Set(lessons.map(\.weekday)).count, "أيام")
                    }
                    HStack(spacing: 8) {
                        stat(Set(lessons.map(\.className).filter { !$0.isEmpty }).count, "فصول")
                        stat(Set(lessons.map(\.subject).filter { !$0.isEmpty }).count, "مواد")
                    }
                }
                HStack(spacing: 10) {
                    choice("نعم") { close { onYes() } }
                    choice("لا") { close(nil) }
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
