import Foundation
import SwiftUI
import UIKit
import WebKit

/// حصة من جدول منصة مدرستي لليوم.
struct MLesson: Codable, Identifiable, Equatable {
    var id: String { "\(slot)-\(classRoomId)-\(dateTicks)" }
    let slot: Int
    let className: String
    let classRoomId: String
    let subjectId: String
    let start: String
    let end: String
    let dateTicks: String
    var hasAttendance: Bool
    /// رقم المدرسة المشفر (مدرستي تسمّيه SchoolIdDec رغم أنه المشفر).
    let schoolIdDec: String
    /// `Id` في GetCal: رقم الحصة في الجدول (IdSchedule في رابط التحضير).
    var scheduleId: String? = nil
    /// `LectureClassIdEnc` في GetCal (lectureClassId في رابط التحضير).
    var lectureClassIdEnc: String? = nil
}

/// طالب في صفحة التحضير. `index` هو رقمه في نموذج مدرستي (List[index] و Attend[index]).
struct MStudent: Identifiable, Equatable {
    var id: Int { index }
    let index: Int
    let name: String
    let studentId: String
}

enum MMark: Equatable { case present, absent, late }

enum MadrasatiError: LocalizedError {
    case notLoggedIn, noSchool, timeout, failed(String)
    var errorDescription: String? {
        switch self {
        case .notLoggedIn: return tr("سجّل الدخول إلى مدرستي أولًا.", "Sign in to Madrasati first.")
        case .noSchool: return tr("لم أجد جدولك في حساب مدرستي. تأكد أن الحساب بدور المعلم ثم أعد المزامنة.", "Your timetable wasn't found in Madrasati. Make sure the account is in the teacher role, then sync again.")
        case .timeout: return tr("تأخرت مدرستي في الاستجابة.", "Madrasati took too long to respond.")
        case .failed(let m): return m
        }
    }
}

/// نافذة الويب الوحيدة لمنصة مدرستي. الدخول يتم بيد المعلم داخلها (نفاذ أو البريد الوزاري)،
/// والتطبيق لا يرى ولا يحفظ أي كلمة مرور. الكوكيز تبقى في مخزن WebKit داخل التطبيق.
/// جدول اليوم والطلاب تُحفظ في الجوال فقط (Application Support، ومستثناة من النسخ الاحتياطي).
@MainActor
final class Madrasati: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let shared = Madrasati()
    static let base = URL(string: "https://schools.madrasati.sa")!
    /// لوحة الحساب: تتحول إلى صفحة الدخول إن انتهت الجلسة، بخلاف الصفحة الرئيسية (/).
    static let dashboard = URL(string: "https://schools.madrasati.sa/Dashboards/Schools")!

    @Published private(set) var lessons: [MLesson] = []
    @Published private(set) var lessonsDate: Date?
    /// حاضر/غائب لحصص اليوم التي حُضّرت (أرقام فقط).
    @Published private(set) var attendance: [String: [Int]] = [:]
    @Published private(set) var schoolIdEnc: String?
    @Published var busy = false
    @Published var lastError: String?
    /// حالة الدخول آخر مرة تُحقّق منها (nil: لم يُتحقق بعد).
    @Published private(set) var loggedIn: Bool?
    /// وقت آخر مزامنة للجدول من مدرستي.
    @Published var lastSync: Date? = UserDefaults.standard.object(forKey: "madrasatiSyncDate") as? Date {
        didSet { UserDefaults.standard.set(lastSync, forKey: "madrasatiSyncDate") }
    }
    /// آخر ردود خام (للتحقق من قيم مدرستي)؛ تُعرض للمعلم فقط ولا تُرفع لأي مكان.
    @Published private(set) var diagnostics: [String] = []
    /// نافذة تنبيه/تأكيد طلبتها صفحة مدرستي، تُعرض بنوافذ التطبيق.
    @Published var dialog: WebDialog?

    struct WebDialog: Identifiable {
        let id = UUID()
        let message: String
        let isConfirm: Bool
        let answer: (Bool) -> Void
    }

    let webView: QuietWebView
    /// صفحات مدرستي تُستعمل فور اكتمال محتواها؛ صفحات الدخول (خارجها) بعد اكتمال تحميلها.
    private lazy var loader = PageLoader(webView) { $0?.host == Madrasati.base.host }
    private let fileURL: URL

    private struct Saved: Codable {
        var lessons: [MLesson]
        var lessonsDate: Date?
        var schoolIdEnc: String?
        var lessonTrees: [String: [TreeLesson]]? = nil
        var treesDate: Date? = nil
        /// عدد الحاضرين والغائبين في كل حصة حُضّرت من التطبيق (رقم الحصة ← [حاضر، غائب])، أرقام فقط.
        var attendance: [String: [Int]]? = nil
        var courseNames: [String: String]? = nil
        /// غائبو اليوم في كل فصل (رقم الفصل ← أرقام الطلاب، بلا أسماء)، لبقية حصص الفصل اليوم فقط.
        var absentToday: [String: [String]]? = nil
        var prepared: [String: Bool]? = nil
        var recorded: [String]? = nil
    }

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()   // الجلسة محفوظة بين مرات التشغيل
        webView = QuietWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800), configuration: config)
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("madrasati.json")
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        if let data = try? Data(contentsOf: fileURL),
           let s = try? JSONDecoder().decode(Saved.self, from: data) {
            lessons = s.lessons
            lessonsDate = s.lessonsDate
            schoolIdEnc = s.schoolIdEnc
            lessonTrees = s.lessonTrees ?? [:]
            treesDate = s.treesDate
            courseNameCache = s.courseNames ?? [:]
            attendance = s.attendance ?? [:]
            absentToday = s.absentToday ?? [:]
            prepared = s.prepared ?? [:]
            recorded = Set(s.recorded ?? [])
        }
    }

    private func save() {
        let s = Saved(lessons: lessons, lessonsDate: lessonsDate, schoolIdEnc: schoolIdEnc,
                      lessonTrees: lessonTrees, treesDate: treesDate,
                      attendance: attendance, courseNames: courseNameCache, absentToday: absentToday,
                      prepared: prepared, recorded: Array(recorded))
        guard let data = try? JSONEncoder().encode(s) else { return }
        try? data.write(to: fileURL, options: .atomic)
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    /// حصص اليوم المحفوظة (إن كانت مزامنتها اليوم).
    var todaysLessons: [MLesson] {
        guard let d = lessonsDate, Calendar.current.isDateInToday(d) else { return [] }
        return lessons.sorted { $0.slot < $1.slot }
    }

    /// حُضّرت هذه الحصة في مدرستي (من GetCal، أو من حفظ التطبيق اليوم).
    func isRecorded(_ l: MLesson) -> Bool {
        l.hasAttendance || attendance[l.id] != nil
    }

    /// [حاضر، غائب] لحصة حُضّرت من التطبيق اليوم.
    func counts(for l: MLesson) -> (present: Int, absent: Int)? {
        guard let c = attendance[l.id], c.count == 2 else { return nil }
        return (c[0], c[1])
    }

    /// حالة الدرس لكل حصة (`slotKey`): مُعدّة أو لا، من آخر قراءة لأسبوعها (`planWeek`). بلا قيمة = لم يُقرأ أسبوعها.
    @Published private(set) var prepared: [String: Bool] = [:]
    /// الحصص المرصود حضورها (`slotKey`)، من «تحديث الحالة» أو من حفظ التطبيق.
    @Published private(set) var recorded: Set<String> = []

    /// «٢٠٢٦-١٢-٢٨-٣» بأرقام إنجليزية: تاريخ الحصة ورقمها.
    static func slotKey(_ date: Date, _ slot: Int) -> String {
        let c = Weekdays.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d-%d", c.year ?? 0, c.month ?? 0, c.day ?? 0, slot)
    }

    func isPrepared(_ date: Date, _ slot: Int?) -> Bool? {
        slot.flatMap { prepared[Self.slotKey(date, $0)] }
    }

    func isRecorded(_ date: Date, _ slot: Int) -> Bool {
        recorded.contains(Self.slotKey(date, slot))
            || (Calendar.current.isDateInToday(date) && todaysLessons.contains { $0.slot == slot && isRecorded($0) })
    }

    /// أسبوع مقروء من مدرستي يحل محل المحفوظ له، وما مضى عليه شهران يُحذف.
    private func notePrepared(_ cards: [PrepCard], week: Date) {
        guard !cards.isEmpty else { return }
        let sun = Self.sunday(of: week)
        func date(_ n: Int) -> Date { Weekdays.calendar.date(byAdding: .day, value: n, to: sun) ?? sun }
        let old = Self.slotKey(Date().addingTimeInterval(-60 * 86400), 0)
        let days = Set((0..<7).map { Self.slotKey(date($0), 0).dropLast(2) })
        var all = prepared.filter { $0.key > old && !days.contains($0.key.prefix(10)) }
        for c in cards { all[Self.slotKey(date(c.day), c.slot)] = c.state == "prepared" }
        prepared = all
        recorded = recorded.filter { $0 > old }
    }

    /// بعد «حفظ و إنهاء» من «تحضير الأسبوع».
    func markPrepared(_ c: PrepCard, week: Date) {
        guard let d = Weekdays.calendar.date(byAdding: .day, value: c.day, to: Self.sunday(of: week)) else { return }
        prepared[Self.slotKey(d, c.slot)] = true
        save()
    }

    /// «تحديث الحالة» في صفحة الأسبوع: المُعدّ من الدروس، والمرصود حضوره حتى اليوم. قراءة فقط.
    func refreshWeek(of date: Date) async throws {
        await settle()
        busy = true
        defer { busy = false }
        if try await planWeek(of: date).isEmpty {
            throw MadrasatiError.failed(tr("لا توجد حصص في هذا الأسبوع", "No lessons this week"))
        }
        let sun = Self.sunday(of: date)
        let past = (0..<5).compactMap { Weekdays.calendar.date(byAdding: .day, value: $0, to: sun) }.filter { $0 <= Date() }
        guard !past.isEmpty else { return }
        try await openTimetable()
        for (d, r) in zip(past, try await getCalMany(past)) {
            for l in r.rows.compactMap(Self.lesson) where l.hasAttendance { recorded.insert(Self.slotKey(d, l.slot)) }
        }
        save()
    }

    private var absentToday: [String: [String]] = [:]

    /// أرقام الطلاب الذين حددهم المعلم غائبين في حصة سابقة اليوم للفصل نفسه.
    func absentEarlier(for l: MLesson) -> Set<String> {
        guard let d = lessonsDate, Calendar.current.isDateInToday(d) else { return [] }
        return Set(absentToday[l.classRoomId] ?? [])
    }

    /// بعد نجاح الحفظ: الحصة مُحضّرة، مع عدد الحاضرين والغائبين (أرقام فقط، بلا أسماء).
    func markRecorded(_ l: MLesson, present: Int, absent: Int, absentIds: [String]) {
        attendance[l.id] = [present, absent]
        if let d = Self.lessonDate(l) { recorded.insert(Self.slotKey(d, l.slot)) }
        absentToday[l.classRoomId] = absentIds
        if let i = lessons.firstIndex(where: { $0.id == l.id }) { lessons[i].hasAttendance = true }
        save()
        stopReminders()
    }

    /// الحصص المرصودة اليوم لا يتكرر سؤالها.
    private func stopReminders() {
        let today = Weekdays.weekday(of: Date())
        for l in todaysLessons where isRecorded(l) {
            if let item = Store.shared.item(day: today, period: l.slot) { Notifier.shared.attendanceDone(item) }
        }
    }

    /// حصة مدرستي اليوم المطابقة لحصة من جدول المعلم: برقم الحصة، وإلا باسم الفصل.
    func todaysLesson(for item: ClassItem) -> MLesson? {
        let list = todaysLessons
        if let p = item.period, let l = list.first(where: { $0.slot == p }) { return l }
        let name = Fmt.ar(item.className ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let same = list.filter { Fmt.ar($0.className).trimmingCharacters(in: .whitespaces) == name }
        return same.count == 1 ? same[0] : nil
    }

    /// اتجاه التطبيق ونافذة الويب في «ردود مدرستي» (للتحقق من سبب انعكاس قائمة النسخ).
    func noteDirection() {
        note(webView.directionReport)
        EditMenuFix.onReport = { [weak self] s in self?.note(s) }
    }

    private func note(_ s: String) {
        diagnostics.append(s.count > 3000 ? String(s.prefix(3000)) + "…" : s)
        if diagnostics.count > 30 { diagnostics.removeFirst(diagnostics.count - 30) }
    }

    // MARK: - WebView placement

    /// WKWebView تعمل بشكل أوثق وهي داخل نافذة، فتبقى مخفية خارج الشاشة حين لا تُعرض.
    func parkOffscreen() {
        if webView.superview is ParkingView { return }
        if webView.window != nil { return }   // معروضة الآن في شاشة
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return }
        let park = ParkingView(frame: CGRect(x: -2000, y: 0, width: 390, height: 800))
        park.isUserInteractionEnabled = false
        window.addSubview(park)
        webView.removeFromSuperview()
        webView.frame = park.bounds
        park.addSubview(webView)
    }

    final class ParkingView: UIView {}

    // MARK: - Navigation

    /// «خارج الحساب» قد تكون غلطًا والجلسة قائمة (مدرستي أعادت الصفحة إلى واجهتها العامة، أو الحساب بدور وليّ الأمر):
    /// نتأكد من لوحة الحساب بدور المعلم ثم نفتح الصفحة مرة واحدة أخرى. إن كانت الجلسة منتهية فعلًا فاللوحة نفسها ترفض.
    func load(_ url: URL) async throws {
        do {
            try await load(URLRequest(url: url))
        } catch MadrasatiError.notLoggedIn where url == Self.dashboard {
            // اللوحة نفسها «مدرستك غير مفعلة»: الجلسة منتهية وكوكيها يمنع ظهور صفحة الدخول.
            if SessionKeeper.isBroken(webView.url) {
                note("جلسة منتهية: مُسحت كوكيز مدرستي ويلزم الدخول")
                await SessionKeeper.drop(webView.configuration.websiteDataStore.httpCookieStore, host: Self.base.host ?? "")
            }
            throw MadrasatiError.notLoggedIn
        } catch MadrasatiError.notLoggedIn where !confirming {
            confirming = true
            defer { confirming = false }
            try await load(Self.dashboard)
            if let sid = schoolIdEnc, try await isTeacherRole() == false { try await switchToTeacher(schoolId: sid) }
            try await load(URLRequest(url: url))
        }
    }

    private var confirming = false

    func load(_ request: URLRequest) async throws {
        try await navigate { _ = $0.load(request) }
    }

    /// يبدأ انتقالًا (تحميل رابط أو إرسال نموذج من داخل الصفحة) وينتظر اكتماله.
    func navigate(_ start: @escaping (WKWebView) -> Void) async throws {
        // شاشة أُغلقت أو بُدّل تبويبها لا تبدأ انتقالًا يلغي تحميل الشاشة الجديدة.
        try Task.checkCancellation()
        parkIfNeeded()
        let began = Date()
        try await loader.load(start)
        let active = await sessionActive()
        let ok = active && !SessionKeeper.isBroken(webView.url)
        loggedIn = ok
        note("⏱ \(webView.url?.path.split(separator: "/").prefix(3).joined(separator: "/") ?? "؟"): \(String(format: "%.1f", Date().timeIntervalSince(began))) ث")
        if !ok {
            note("خارج الحساب: \(webView.url?.host ?? "؟")\(webView.url?.path ?? "")")
            throw MadrasatiError.notLoggedIn
        }
        await keepSession()
    }

    private var lastKeep = ""

    /// الجلسة تبقى أسبوعًا بعد إغلاق التطبيق (`SessionKeeper`).
    private func keepSession() async {
        let r = await SessionKeeper.keep(webView.configuration.websiteDataStore.httpCookieStore, host: Self.base.host ?? "")
        if r != lastKeep { lastKeep = r; note(r) }
    }

    /// الجلسة قائمة فعلًا: الرابط من مدرستي، والصفحة ليست صفحة الدخول.
    /// الرابط وحده لا يكفي: عند انتهاء الجلسة قد تعرض مدرستي صفحتها الرئيسية (/) بزر الدخول
    /// دون تحويل إلى رابط فيه «login»، فكان التطبيق يعدّها دخولًا.
    func sessionActive() async -> Bool {
        guard isOnSchoolSite else { return false }
        let state = (try? await js("""
        const has = s => { try { return !!document.querySelector(s); } catch (e) { return false; } };
        const inside = () => has('a[href*="ChangeUserType"]') || has('a[href*="/Dashboards/"]')
          || has('a[href*="/TimeTable/"]') || has('a[href*="/Teacher/"]') || has('a[href*="/SchoolSchedule/"]')
          || has('a[href*="logoff" i]') || has('a[href*="logout" i]') || has('a[href*="signout" i]');
        for (let k = 0; k < 150; k++) {
          if (inside()) return 'in';
          if (document.readyState === 'complete') break;
          await new Promise(r => setTimeout(r, 100));
        }
        const login = has('input[type=password]') || has('a[href*="login" i]') || has('a[href*="/auth" i]')
          || has('a[href*="nafath" i]') || has('form[action*="login" i]');
        if (login) return 'out';
        return (location.pathname === '/' || location.pathname === '') ? 'out' : 'in';
        """)) ?? "in"
        return state != "out"
    }

    /// يتحقق من الدخول بفتح صفحة جدول المعلم: إن تحوّلت إلى صفحة الدخول فالجلسة منتهية.
    /// فحص واحد في كل مرة، ولا فحص أثناء مزامنة أو تحضير (يلغي تحميلهما: «أُلغي التحميل»).
    private var checking = false

    func checkLogin() async {
        guard !checking, !busy else { return }
        if loggedIn == true, isOnSchoolSite, let t = loader.readyAt, Date().timeIntervalSince(t) < 300 { return }
        checking = true
        defer { checking = false }
        // صفحة الجدول نفسها التي تحتاجها المزامنة بعد الفحص، فلا تُحمَّل صفحتان.
        let url = schoolIdEnc.map(timetableURL) ?? Self.dashboard
        do {
            try await load(url)
            // الصفحة فُتحت، لكن الدخول لا يُعدّ إلا بدليل واضح من داخل الحساب (لا صفحة خطأ ولا الواجهة العامة).
            let ok = await clearlyInside()
            loggedIn = ok
            note("فحص الدخول: \(webView.url?.path ?? "؟") — \(ok ? "داخل الحساب" : "خارج الحساب")")
            guard ok else { return }
            if lastError == MadrasatiError.notLoggedIn.errorDescription
                || lastError == MadrasatiError.noSchool.errorDescription { lastError = nil }
        } catch MadrasatiError.notLoggedIn {
            loggedIn = false
        } catch {}
    }

    private func parkIfNeeded() {
        if webView.window == nil { parkOffscreen() }
    }

    /// الصفحة الحالية من مدرستي نفسها، وليست صفحة الدخول.
    var isOnSchoolSite: Bool {
        guard let u = webView.url, u.host == Self.base.host else { return false }
        let p = u.path.lowercased()
        if p == "/auth" || p.hasPrefix("/auth/") { return false }
        return !(p.contains("login") || p.contains("account/signin") || p.contains("account/logon"))
    }

    nonisolated func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        Task { @MainActor in self.loader.started(navigation) }
    }

    nonisolated func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        Task { @MainActor in
            self.captureSchoolId(from: webView.url)
            self.loader.committed(navigation)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.captureSchoolId(from: webView.url)
            if !self.loader.appDriven { self.noteUserNavigation() }
            self.loader.finished(navigation)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.loader.failed(navigation, error) }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.loader.failed(navigation, error) }
    }

    /// الصفحة مفتوحة وجاهزة منذ أقل من ٥ دقائق: لا يُعاد تحميلها، فالبيانات نفسها تُطلب من جديد كل مرة.
    private func isOpen(_ url: URL) -> Bool {
        guard let t = loader.readyAt, Date().timeIntervalSince(t) < 300, let u = webView.url else { return false }
        return u.path.lowercased() == url.path.lowercased() && u.query?.lowercased() == url.query?.lowercased()
    }

    /// رقم المدرسة المشفر من أي صفحة يفتحها المعلم: الجدول اليومي (/Teacher/TimeTable/Index/{id})، أو الأسبوعي
    /// (TeacherSchedule?SchoolId={id})، أو صفحة المعلم الرئيسية (/SchoolManagment/Actions/Teacher/{id}). كلها الرقم نفسه.
    private func captureSchoolId(from url: URL?) {
        guard let u = url, u.host == Self.base.host else { return }
        let isId = { (s: String) -> Bool in s.count >= 16 && s.allSatisfy { $0.isHexDigit } }
        let parts = u.path.split(separator: "/").map(String.init)
        let lower = parts.map { $0.lowercased() }
        var found: String?
        if let i = lower.firstIndex(of: "index"), lower.contains("timetable"), parts.count > i + 1, isId(parts[i + 1]) {
            found = parts[i + 1]
        } else if lower.contains("teacherschedule"),
                  let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?
                    .first(where: { $0.name.lowercased() == "schoolid" })?.value, isId(q) {
            found = q
        } else if let i = lower.firstIndex(of: "actions"), lower.dropFirst(i + 1).first == "teacher",
                  parts.count > i + 2, isId(parts[i + 2]) {
            found = parts[i + 2]
        }
        guard let id = found, id != schoolIdEnc else { return }
        schoolIdEnc = id
        save()
    }

    /// دخل المعلم بنفسه في نافذة الدخول (تنقّل ليس من التطبيق): نتحقق من الجلسة، فإن صارت قائمة
    /// تصبح loggedIn = true، وتبدأ نافذة مدرستي مزامنة الجدول تلقائيًا.
    /// لا يُعدّ دخولًا إلا بدليل واضح من داخل الحساب (رابط تغيير الدور أو الخروج)، لا من الصفحة العامة (/) ولا من
    /// صفحة تحويل عابرة؛ وإلا أُغلقت نافذة الدخول قبل أن يسجّل المعلم.
    private func noteUserNavigation() {
        guard !checking, isOnSchoolSite, loggedIn != true else { return }
        Task { @MainActor in
            guard await self.clearlyInside() else { return }
            await self.keepSession()
            self.loggedIn = true
        }
    }

    private func clearlyInside() async -> Bool {
        let path = webView.url?.path ?? ""
        guard isOnSchoolSite, !path.isEmpty, path != "/", !path.lowercased().contains("/errors/") else { return false }
        let r = (try? await js("""
        const has = s => { try { return !!document.querySelector(s); } catch (e) { return false; } };
        const inside = () => has('a[href*="ChangeUserType"]') || has('a[href*="logoff" i]') || has('a[href*="logout" i]')
          || has('a[href*="signout" i]');
        for (let k = 0; k < 150 && !inside() && document.readyState !== 'complete'; k++) await new Promise(r => setTimeout(r, 100));
        return !has('input[type=password]') && inside() ? 'yes' : 'no';
        """)) ?? "no"
        return r == "yes"
    }

    // MARK: - JavaScript

    /// يشغّل JavaScript داخل الصفحة ويعيد نصًّا (نرجع JSON.stringify دائمًا).
    func js(_ body: String) async throws -> String {
        try await withCheckedThrowingContinuation { c in
            webView.callAsyncJavaScript(body, arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let v): c.resume(returning: (v as? String) ?? "")
                case .failure(let e):
                    // رسالة WebKit العامة («حدث استثناء في JavaScript») تخفي السبب؛ نأخذ نص الاستثناء نفسه.
                    let info = (e as NSError).userInfo
                    if let msg = info["WKJavaScriptExceptionMessage"] as? String, !msg.isEmpty {
                        let clean = msg.replacingOccurrences(of: "Error: ", with: "")
                        self.note("JavaScript: \(msg)")
                        c.resume(throwing: MadrasatiError.failed(clean))
                    } else {
                        c.resume(throwing: e)
                    }
                }
            }
        }
    }

    // MARK: - التجهيز المسبق

    private var warming: Task<Void, Never>?
    /// صفحة حضور جهّزها `warmUp` ولم تُستعمل بعد (مرة واحدة).
    private var warmLecture: URL?

    /// عند فتح التطبيق، قبل أن يضغط المعلم: دور المعلم وحصص اليوم، ثم صفحة حضور الحصة الجارية إن لم تُرصد.
    /// قراءة فقط. لا يعمل ونافذة مدرستي معروضة (المعلم يسجّل الدخول) ولا أثناء عمل آخر، ومرة كل ٥ دقائق على الأكثر.
    func warmUp() {
        guard warming == nil, !busy, !checking, lastSync != nil,
              webView.window == nil || webView.superview is ParkingView else { return }
        if !todaysLessons.isEmpty, let t = loader.readyAt, Date().timeIntervalSince(t) < 300 { return }
        warming = Task {
            defer { warming = nil }
            await syncToday()
            guard lastError == nil else { return }
            let now = Weekdays.minutes(of: Date()), day = Weekdays.weekday(of: Date())
            guard let l = todaysLessons.first(where: { l in
                Store.shared.item(day: day, period: l.slot).map { $0.start < now && now < $0.end } == true
            }), !isRecorded(l) else { return }
            busy = true
            defer { busy = false }
            _ = try? await openLecture(l)
            if webView.url?.path.lowercased().contains("attendstudents") == true { warmLecture = lectureURL(l) }
        }
    }

    /// ينتظر التجهيز الجاري بدل إلغائه والبدء من جديد.
    func settle() async { await warming?.value }

    // MARK: - Timetable

    func syncToday() async {
        busy = true
        lastError = nil
        defer { busy = false }
        do {
            try await openTimetable()
            let now = Date()
            let day = try await getCal(now)
            if let d = lessonsDate, !Calendar.current.isDateInToday(d) { absentToday = [:] }
            lessons = day.vacation ? [] : day.rows.compactMap(Self.lesson)
            lessonsDate = now
            // أعداد التحضير تبقى لحصص اليوم فقط.
            let ids = Set(lessons.map(\.id))
            attendance = attendance.filter { ids.contains($0.key) }
            save()
            // أوقات الحصص في الإعدادات تتبع أوقات مدرستي.
            Store.shared.syncTimes(lessons.compactMap { l -> (slot: Int, start: Int, end: Int)? in
                guard let a = Self.minutes(l.start), let b = Self.minutes(l.end) else { return nil }
                return (slot: l.slot, start: a, end: b)
            })
            stopReminders()
        } catch is CancellationError {
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            note("خطأ: \(lastError ?? "")")
        }
    }

    /// حصة من جدول مدرستي الأسبوعي، للاستيراد إلى جدول المعلم.
    /// أسماء المقررات المعروفة (رقم المادة ← الاسم)، محفوظة في madrasati.json.
    private var courseNameCache: [String: String] = [:]

    /// أسماء المقررات برقم المادة من بطاقات الجدول الأسبوعي (عنوان البطاقة h2، ورقم المادة من data-subject-id
    /// أو من رابط ManageLecture). قراءة فقط.
    private func courseNames() async throws -> [String: String] {
        guard let sid = schoolIdEnc, let url = prepURL(schoolId: sid) else { return [:] }
        try await load(url)
        if !(try await isTeacherRole()) { return [:] }
        let raw = try await js("""
        const wait = ms => new Promise(r => setTimeout(r, ms));
        for (let k = 0; k < 50 && (typeof getTeacherScheduleUrl === 'undefined' || !window.jQuery); k++) await wait(200);
        if (typeof getTeacherScheduleUrl === 'undefined' || !window.jQuery) return '{}';
        const d = new Date(); d.setDate(d.getDate() - d.getDay());
        const date = d.getFullYear() + '/' + String(d.getMonth() + 1).padStart(2, '0') + '/' + String(d.getDate()).padStart(2, '0');
        const data = await new Promise(res => jQuery.post(getTeacherScheduleUrl + '&week=0&ScheduleDate=' + date, null)
          .done(res).fail(() => res('')));
        const doc = new DOMParser().parseFromString((data && data.html) || data || '', 'text/html');
        const names = {};
        doc.querySelectorAll('.cs-lesson-card').forEach(c => {
          const h = c.querySelector('h2'); const name = h ? h.textContent.trim().replace(/\\s+/g, ' ') : '';
          const a = c.querySelector('a[href*="subjectId="]');
          const id = c.dataset.subjectId || (a ? new URL(a.getAttribute('href'), location.href).searchParams.get('subjectId') : '');
          if (id && name && !names[id]) names[id] = name;
        });
        return JSON.stringify(names);
        """)
        note("أسماء المقررات: \(raw)")
        return (try? JSONDecoder().decode([String: String].self, from: Data(raw.utf8))) ?? [:]
    }

    struct WeekLesson: Equatable {
        let weekday: Int
        let slot: Int
        let start: Int
        let end: Int
        let className: String
        let subject: String
    }

    /// حصص أيام الدراسة من مدرستي. اليوم الذي يكون إجازة هذا الأسبوع يؤخذ من الأسبوع القادم ثم السابق.
    /// يرجع nil عند الخطأ (والسبب في lastError).
    func fetchWeek(days: [Int]) async -> [WeekLesson]? {
        busy = true
        lastError = nil
        defer { busy = false }
        do {
            try await openTimetable()
            var out: [WeekLesson] = []
            var subjectIds: [String] = []
            // الأيام كلها معًا؛ اليوم الذي يكون إجازة يُطلب من الأسبوع القادم ثم السابق (دفعة لكل منهما).
            let sorted = days.sorted()
            var rowsOf: [Int: [[String: Any]]] = [:]
            var pending = sorted
            for shift in [0, 7, -7] where !pending.isEmpty {
                let dates = pending.compactMap { Weekdays.calendar.date(byAdding: .day, value: shift, to: Weekdays.date(of: $0)) }
                guard dates.count == pending.count else { break }
                let res = try await getCalMany(dates)
                var still: [Int] = []
                for (d, r) in zip(pending, res) { if r.vacation { still.append(d) } else { rowsOf[d] = r.rows } }
                pending = still
            }
            for d in sorted {
                let rows = rowsOf[d] ?? []
                var seen = Set<Int>()
                for row in rows {
                    // حصص الانتظار والتقديم كمعلم بديل ليست من الجدول الثابت.
                    if ["true", "1"].contains(Self.str(row, "IsAlternativeTeacher").lowercased()) { continue }
                    guard let slot = Int(Self.str(row, "SlotNumber")), !seen.contains(slot),
                          let a = Self.minutes(Self.str(row, "StartTime")),
                          let b = Self.minutes(Self.str(row, "EndTime")) else { continue }
                    seen.insert(slot)
                    subjectIds.append(Self.str(row, "SubjectId"))
                    out.append(WeekLesson(weekday: d, slot: slot, start: a, end: b,
                                          className: Self.str(row, "ClassRoomName").trimmingCharacters(in: .whitespaces),
                                          subject: Self.str(row, "SubjectName").trimmingCharacters(in: .whitespaces)))
                }
            }
            // SubjectName في GetCal عنوان مسار الدرس («Integrated Learning: …»)، واسم المقرر («اللغة الإنجليزية»)
            // في بطاقات الجدول الأسبوعي، فنأخذه منها برقم المادة.
            // الأسماء محفوظة؛ لا نفتح الجدول الأسبوعي إلا لمادة جديدة.
            if subjectIds.contains(where: { !$0.isEmpty && courseNameCache[$0] == nil }),
               let fresh = try? await courseNames(), !fresh.isEmpty {
                courseNameCache.merge(fresh) { _, new in new }
                save()
            }
            let names = courseNameCache
            if !names.isEmpty {
                out = zip(out, subjectIds).map { l, id in
                    guard let n = names[id], !n.isEmpty else { return l }
                    return WeekLesson(weekday: l.weekday, slot: l.slot, start: l.start, end: l.end, className: l.className, subject: n)
                }
            }
            Store.shared.syncTimes(out.map { (slot: $0.slot, start: $0.start, end: $0.end) })
            note("استيراد الأسبوع: \(out.count) حصة")
            return out
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            note("خطأ: \(lastError ?? "")")
            return nil
        }
    }

    /// يفتح صفحة الجدول في مدرستي (منها #_hndSchoolId و #_hndlink).
    private func openTimetable() async throws {
        // فحص الدخول يفتح الصفحة نفسها: ننتظره بدل إلغائه والبدء من جديد.
        while checking { try await Task.sleep(nanoseconds: 100_000_000) }
        // رقم المدرسة المشفر: من رابط صفحة الجدول.
        if schoolIdEnc == nil {
            // الصفحة الرئيسية (/) قد تكون الواجهة العامة لمدرستي (بزر الدخول) حتى مع جلسة قائمة،
            // فنبدأ من لوحة الحساب ثم صفحة المعلم.
            try await load(Self.dashboard)
            var href = try await timetableLink()
            // الحساب قد يفتح بدور وليّ الأمر فلا يظهر رابط الجدول: ننتقل لدور المعلم ثم نبحث مرة أخرى.
            if href.isEmpty {
                let sw = try await js("""
                for (let k = 0; k < 25; k++) {
                  const a = document.querySelector('a[href*="ChangeUserTypeToTeacherFromParent"]');
                  if (a) return a.getAttribute('href');
                  await new Promise(r => setTimeout(r, 200));
                }
                return '';
                """)
                if !sw.isEmpty, let u = URL(string: sw, relativeTo: Self.base) {
                    try await load(u)
                    href = try await timetableLink()
                }
            }
            if href.isEmpty {
                // للتشخيص في «ردود مدرستي»: أين وصلنا وما الروابط التي في الصفحة.
                let links = (try? await js("""
                return JSON.stringify(Array.from(document.querySelectorAll('a[href]'))
                  .map(a => a.getAttribute('href')).filter(h => h && h.startsWith('/')).slice(0, 40));
                """)) ?? ""
                note("لم أجد رابط الجدول في \(webView.url?.path ?? "؟"): \(links)")
            }
            note("رابط الجدول: \(href)")
            if let last = href.split(separator: "/").last, href.lowercased().contains("/timetable/index/") {
                schoolIdEnc = String(last)
                save()
            }
        }
        guard let sid = schoolIdEnc else { throw MadrasatiError.noSchool }
        let timetable = timetableURL(sid)
        if !isOpen(timetable) { try await load(timetable) }
        // كل دخول موحّد يفتح الحساب بدور وليّ الأمر (لا حصص في الجدول): ننتقل لدور المعلم ثم نعيد فتحه.
        if await clearlyInside(), try await isTeacherRole() == false {
            try await switchToTeacher(schoolId: sid)
            try await load(timetable)
        }
    }

    private func timetableURL(_ schoolId: String) -> URL {
        Self.base.appendingPathComponent("Teacher/TimeTable/Index/\(schoolId)")
    }

    /// رابط صفحة الجدول في الصفحة المفتوحة (قد تبنيه الصفحة بعد التحميل، فننتظر قليلًا).
    private func timetableLink() async throws -> String {
        try await js("""
        for (let k = 0; k < 15; k++) {
          const a = document.querySelector('a[href*="/TimeTable/Index/" i]');
          if (a) return a.getAttribute('href');
          await new Promise(r => setTimeout(r, 200));
        }
        return '';
        """)
    }

    /// GetCal ليوم واحد: Date يحدد الأسبوع (من الأحد إلى السبت)، و index يوم الأسبوع فيه
    /// (٠ الأحد … ٦ السبت) كما في تبويبات الأيام في الصفحة (getdata(0..6)).
    /// الصفحة نفسها لا ترسل رمز الحماية مع هذا الطلب.
    /// GetCal لعدة أيام معًا (الطلبات متوازية داخل الصفحة) بدل يوم بعد يوم.
    private func getCalMany(_ dates: [Date]) async throws -> [(vacation: Bool, rows: [[String: Any]])] {
        if dates.isEmpty { return [] }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "MM/dd/yyyy"
        let items = dates.map { "[\(jsString(f.string(from: $0) + " 08:00:00")), '\(Weekdays.weekday(of: $0))']" }
            .joined(separator: ",")
        let raw = try await js("""
        \(Self.schoolIdJS)
        const linkEl = document.querySelector('#_hndlink');
        const url = (linkEl && linkEl.value) || '/Teacher/TimeTable/GetCal';
        const out = await Promise.all([\(items)].map(async ([d, i]) => {
          const body = new URLSearchParams();
          body.append('Date', d); body.append('index', i); body.append('SchoolId', sid);
          const r = await fetch(url, {
            method: 'POST', credentials: 'include',
            headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest'},
            body: body.toString()
          });
          return JSON.stringify({status: r.status, sid: sid, text: await r.text()});
        }));
        return JSON.stringify(out);
        """)
        guard let list = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String], list.count == dates.count else {
            throw MadrasatiError.failed(tr("رد غير متوقع من مدرستي.", "Unexpected response from Madrasati."))
        }
        note("GetCal لـ\(dates.count) أيام معًا")
        return try list.map { try parseGetCal($0) }
    }

    /// `sid` من الصفحة؛ ننتظره إن كانت سكربتاتها لم تكتبه بعد.
    private static let schoolIdJS = """
    const sidOf = () => (document.querySelector('#_hndSchoolId') || {}).value || '';
    for (let k = 0; k < 50 && !sidOf() && document.readyState !== 'complete'; k++) await new Promise(r => setTimeout(r, 100));
    const sid = sidOf();
    """

    private func getCal(_ date: Date) async throws -> (vacation: Bool, rows: [[String: Any]]) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "MM/dd/yyyy"
        let dateText = f.string(from: date) + " 08:00:00"
        let dayIndex = Weekdays.weekday(of: date)   // ٠ = الأحد
        let raw = try await js("""
        \(Self.schoolIdJS)
        const body = new URLSearchParams();
        body.append('Date', \(jsString(dateText)));
        body.append('index', '\(dayIndex)');
        body.append('SchoolId', sid);
        const linkEl = document.querySelector('#_hndlink');
        const r = await fetch((linkEl && linkEl.value) || '/Teacher/TimeTable/GetCal', {
          method: 'POST', credentials: 'include',
          headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest'},
          body: body.toString()
        });
        return JSON.stringify({status: r.status, sid: sid, text: await r.text()});
        """)
        note("GetCal (\(dateText), index \(dayIndex)): \(raw)")
        return try parseGetCal(raw)
    }

    private func parseGetCal(_ raw: String) throws -> (vacation: Bool, rows: [[String: Any]]) {
        guard let outer = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let text = outer["text"] as? String else { throw MadrasatiError.failed(tr("رد غير متوقع من مدرستي.", "Unexpected response from Madrasati.")) }
        if let status = outer["status"] as? Int, status == 401 || status == 302 { throw MadrasatiError.notLoggedIn }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else {
            if text.contains("<html") { throw MadrasatiError.notLoggedIn }
            throw MadrasatiError.failed(tr("رد الجدول ليس بالصيغة المتوقعة.", "The timetable response isn't in the expected format."))
        }
        // IsVacation يصل نصًّا «Yes» / «No».
        if let v = Self.find("IsVacation", in: obj),
           (v as? Bool) == true || ["yes", "true", "1"].contains("\(v)".lowercased()) { return (true, []) }
        return (false, (Self.find("TimeTable", in: obj) as? [[String: Any]]) ?? [])
    }

    private static func str(_ d: [String: Any], _ k: String) -> String {
        guard let v = d.first(where: { $0.key.lowercased() == k.lowercased() })?.value else { return "" }
        if v is NSNull { return "" }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return "\(v)"
    }

    private static func lesson(_ d: [String: Any]) -> MLesson? {
        guard let slot = Int(str(d, "SlotNumber")) else { return nil }
        return MLesson(slot: slot,
                       className: str(d, "ClassRoomName"),
                       classRoomId: str(d, "ClassRoomId"),
                       subjectId: str(d, "SubjectId"),
                       start: clock(str(d, "StartTime")),
                       end: clock(str(d, "EndTime")),
                       dateTicks: str(d, "DateTicks"),
                       // رصد المعلم نفسه. لا AttendStudentCount: يشمل غياب المدرسة اليومي (الحالة ٦) قبل رصد المعلم.
                       hasAttendance: ["true", "1"].contains(str(d, "HasAttendance").lowercased()),
                       schoolIdDec: str(d, "SchoolIdDec"),
                       scheduleId: str(d, "Id").isEmpty ? nil : str(d, "Id"),
                       lectureClassIdEnc: str(d, "LectureClassIdEnc").isEmpty ? nil : str(d, "LectureClassIdEnc"))
    }

    /// دقائق منذ منتصف الليل من «01:15 م».
    private static func minutes(_ s: String) -> Int? {
        let p = clock(s).split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }

    private static func find(_ key: String, in obj: Any) -> Any? {
        if let d = obj as? [String: Any] {
            if let v = d.first(where: { $0.key.lowercased() == key.lowercased() })?.value { return v }
            for v in d.values { if let f = find(key, in: v) { return f } }
        } else if let a = obj as? [Any] {
            for v in a { if let f = find(key, in: v) { return f } }
        }
        return nil
    }

    /// «13:15» من «01:15 م» (مدرستي ترسل الوقت بنظام ١٢ ساعة مع ص/م)، أو «07:45» من «07:45:00».
    static func clock(_ s: String) -> String {
        guard let r = s.range(of: #"(\d{1,2}):(\d{2})"#, options: .regularExpression) else { return s }
        let parts = s[r].split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return String(s[r]) }
        var h = parts[0]
        if s.contains("م") || s.uppercased().contains("PM") { h = h % 12 + 12 }
        else if s.contains("ص") || s.uppercased().contains("AM") { h = h % 12 }
        return String(format: "%02d:%02d", h, parts[1])
    }

    // MARK: - Attendance page

    /// رابط زر «الحضور والتحفيز» نفسه في صفحة الجدول:
    /// /SchoolSchedule/AttendStudents?Id={SchoolIdDec}&IdSchedule={Id}&dateAttend={DateTicks}&lectureClassId={LectureClassIdEnc}
    func lectureURL(_ l: MLesson) -> URL? {
        guard let sched = l.scheduleId, let lc = l.lectureClassIdEnc else { return nil }
        var c = URLComponents(url: Self.base.appendingPathComponent("SchoolSchedule/AttendStudents"),
                              resolvingAgainstBaseURL: false)
        c?.queryItems = [
            URLQueryItem(name: "Id", value: l.schoolIdDec),
            URLQueryItem(name: "IdSchedule", value: sched),
            URLQueryItem(name: "dateAttend", value: l.dateTicks),
            URLQueryItem(name: "lectureClassId", value: lc),
        ]
        return c?.url
    }

    struct PageInfo {
        let students: [MStudent]
        let hasForm: Bool
        let hasLate: Bool
        /// رسالة الصفحة إن لم تظهر قائمة الطلاب (للعرض بدل رسالة عامة).
        var message: String = ""
        /// الصفحة خارج الحساب (انتهت الجلسة).
        var outside: Bool = false
        /// أرقام الغائبين المسجلين في الصفحة (List[i]).
        var absent: [Int] = []
    }

    /// يكوّن `absentIdx`: أرقام (List[i]) الطلاب الغائبين كما تعرضهم الصفحة الآن:
    /// «غائب» (Attend=12) أو حالة غياب (AttendStatusId ١ أو ٢ أو ٦) أو الحالة المحفوظة، و«حاضر» (Attend=0) يلغيها.
    private static let absentIndicesJS = """
    const absentSet = new Set(['1', '2', '6']);
    const absentIdx = [];
    Array.from(document.querySelectorAll('tr.attend-row')).forEach((tr, n) => {
      const a = tr.querySelector('input[name^="Attend["]:checked');
      const s = tr.querySelector('input[name$=".AttendStatusId"]:checked');
      const old = tr.getAttribute('data-old-status');
      const isAbsent = a && a.value === '0' ? false
        : (a && a.value === '12') || (s && absentSet.has(s.value)) || (!a && !s && old !== null && absentSet.has(old));
      if (!isAbsent) return;
      const idInput = tr.querySelector('input[name$=".StudentId"]');
      const m = idInput ? (idInput.name.match(/\\[(\\d+)\\]/) || []) : [];
      absentIdx.push(m[1] !== undefined ? parseInt(m[1]) : n);
    });
    """

    /// عدد الطلاب والغائبين في صفحة التحضير المفتوحة الآن (قراءة فقط)، أو nil إن لم تكن صفحة التحضير.
    func pageCounts() async -> (total: Int, absent: Int)? {
        guard webView.url?.path.lowercased().contains("attendstudents") == true else { return nil }
        guard let raw = try? await js(Self.absentIndicesJS + """
        return JSON.stringify({rows: document.querySelectorAll('tr.attend-row').length, absent: absentIdx.length});
        """),
              let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let rows = obj["rows"] as? Int, rows > 0 else { return nil }
        return (rows, (obj["absent"] as? Int) ?? 0)
    }

    /// صفحة الحضور تجلب صفوف الطلاب بطلب منفصل بعد اكتمال تحميلها: ننتظر ظهورها (حتى ١٥ ثانية).
    func waitForRows() async {
        _ = try? await js("""
        for (let i = 0; i < 60; i++) {
          if (document.querySelector('tr.attend-row')) break;
          await new Promise(r => setTimeout(r, 250));
        }
        await new Promise(r => setTimeout(r, 300));
        return '';
        """)
    }

    /// يفتح صفحة التحضير الأصلية ويقرأ الطلاب منها.
    func openLecture(_ l: MLesson) async throws -> PageInfo {
        guard let url = lectureURL(l) else { throw MadrasatiError.failed(tr("حدّث حصص اليوم من مدرستي ثم افتح الحصة.", "Update today's lessons from Madrasati, then open the lesson.")) }
        let warm = warmLecture == url && isOpen(url)
        warmLecture = nil
        if !warm { try await load(url) }
        // بدور وليّ الأمر تعيد مدرستي الرابط إلى الجدول: ننتقل لدور المعلم ونعيد فتح الحصة.
        if webView.url?.path.lowercased().contains("attendstudents") != true, await clearlyInside(),
           try await isTeacherRole() == false {
            try await switchToTeacher(schoolId: l.schoolIdDec)
            try await load(url)
        }
        await waitForRows()
        let raw = try await js(Self.absentIndicesJS + """
        const rows = Array.from(document.querySelectorAll('tr.attend-row'));
        const students = rows.map((tr, n) => {
          const idInput = tr.querySelector('input[name$=".StudentId"]');
          const m = idInput ? (idInput.name.match(/\\[(\\d+)\\]/) || []) : [];
          const nameInput = tr.querySelector('input[name$=".StudentName"]');
          return {
            index: m[1] !== undefined ? parseInt(m[1]) : n,
            name: tr.getAttribute('data-student-name') || (nameInput ? nameInput.value : ''),
            id: idInput ? idInput.value : ''
          };
        });
        return JSON.stringify({
          students: students,
          // أول رصد: SaveAttendStudents، وبعد الرصد (تعديل): UpdateAttendStudents.
          hasForm: !!document.querySelector('form#SaveAttendStudents, form#UpdateAttendStudents'),
          absent: absentIdx,
          // زر «متأخر» موجود دائمًا لكن مدرستي تخفيه (display:none) حين لا تسمح به؛ نتبع ما تعرضه.
          hasLate: Array.from(document.querySelectorAll('input[name^="Attend["][value="34"]'))
                     .some(el => el.parentElement && el.parentElement.style.display !== 'none'),
          title: document.title,
          // نص ما تعرضه الصفحة حين لا تظهر القائمة: رسالة تنبيه أو عنوان، وإلا أول النص.
          msg: (() => {
            const vis = e => e && e.offsetParent !== null && e.textContent.trim();
            const el = Array.from(document.querySelectorAll('.alert, .swal2-html-container, .swal2-title, .toast-message, .validation-summary-errors, .text-danger, h1, h2, h3, h4')).find(vis);
            const t = (el ? el.textContent : (document.body ? document.body.innerText : '')).trim().replace(/\\s+/g, ' ');
            return t.slice(0, 160);
          })()
        });
        """)
        note("صفحة التحضير \(l.className) الحصة \(l.slot): \(raw)")
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else {
            throw MadrasatiError.failed(tr("تعذّرت قراءة صفحة التحضير.", "Couldn't read the attendance page."))
        }
        let students = ((obj["students"] as? [[String: Any]]) ?? []).map {
            MStudent(index: ($0["index"] as? Int) ?? 0,
                     name: ($0["name"] as? String) ?? "",
                     studentId: ($0["id"] as? String) ?? "")
        }
        var info = PageInfo(students: students,
                            hasForm: (obj["hasForm"] as? Bool) ?? false,
                            hasLate: (obj["hasLate"] as? Bool) ?? false)
        info.absent = (obj["absent"] as? [Int]) ?? []
        if students.isEmpty {
            info.message = (obj["msg"] as? String) ?? ""
            info.outside = !(await clearlyInside())
            if info.outside { loggedIn = false }
        }
        return info
    }

    /// يعبّئ أزرار الصفحة الأصلية كما لو ضغطها المعلم بيده. لا يرسل شيئًا.
    func fill(_ marks: [Int: MMark]) async throws -> String {
        var absent: [Int] = []
        var late: [Int] = []
        for (i, m) in marks {
            if m == .absent { absent.append(i) }
            if m == .late { late.append(i) }
        }
        let raw = try await js("""
        const absent = \(absent);
        const late = \(late);
        const missing = [];
        function pick(sel) {
          const el = document.querySelector(sel);
          if (!el) { missing.push(sel); return false; }
          el.click();
          el.checked = true;
          el.dispatchEvent(new Event('change', {bubbles: true}));
          return true;
        }
        // الجميع حاضر أولًا (القيمة الافتراضية ٠)
        document.querySelectorAll('input[name^="Attend["][value="0"]').forEach(el => {
          const n = (el.name.match(/\\[(\\d+)\\]/) || [])[1];
          if (n !== undefined && absent.includes(parseInt(n))) return;
          el.click(); el.checked = true; el.dispatchEvent(new Event('change', {bubbles: true}));
        });
        for (const i of absent) {
          // غائب مسجّل من قبل (مثل غياب المدرسة اليومي، الحالة ٦) يبقى كما هو.
          const cur = document.querySelector('input[name="Attend[' + i + ']"]:checked');
          if (cur && cur.value === '12') continue;
          pick('input[name="Attend[' + i + ']"][value="12"]');
          // غائب بعذر (١) بطلب المعلم (كان بدون عذر ٢). يظهر هذا الاختيار في div.have-reason بعد اختيار غائب.
          pick('input[name="List[' + i + '].AttendStatusId"][value="1"]');
        }
        for (const i of late) {
          pick('input[name="Attend[' + i + ']"][value="34"]');
          // متأخر بدون عذر (٣)، وبعذر (٤). يظهر في div.delay-div بعد اختيار متأخر.
          pick('input[name="List[' + i + '].AttendStatusId"][value="3"]');
        }
        // تحفيز الحاضر: ٣ نجمات (الضغط على النجمة الثالثة كما يفعل المعلم؛ الضغط على المختارة نفسها يلغيها، فنتخطاها).
        let stars = 0;
        document.querySelectorAll('tr.attend-row').forEach(tr => {
          const present = tr.querySelector('input[name^="Attend["][value="0"]');
          if (!present || !present.checked) return;
          const box = tr.querySelector('.ratings');
          const third = box && box.querySelector('.star-3, [data-star="3"]');
          if (!third) return;
          const cur = window.jQuery ? parseInt(jQuery(box).data('selected-rating')) || 0 : parseInt(box.dataset.selectedRating) || 0;
          if (cur !== 3) third.click();
          stars++;
        });
        return JSON.stringify({absent: absent.length, late: late.length, stars: stars, missing: missing});
        """)
        note("تعبئة: \(raw)")
        return raw
    }

    /// يضغط زر «حفظ» الأصلي في الصفحة (بعد تأكيد المعلم في التطبيق).
    /// بعده تتحقق الصفحة من الأسباب، ثم إن وُجد غائب جديد تفتح نافذتها «تأكيد الرصد» (#absenceAlertModal)
    /// بأسماء الغائبين وزر «حفظ» ثانٍ (#btnConfirmAbsenceAlert) فنضغطه أيضًا، إلا إن طلبت سببًا للتعديل
    /// (#editReason أو #DirectorRecordReason) فيكتبه المعلم بنفسه في الصفحة.
    /// بعد النجاح تنتقل الصفحة إلى redirectUrl (صفحة الجدول)، والأخطاء تظهر في رسالة الصفحة (showMessage) لا في alert.
    /// مدرستي (منذ ديسمبر ٢٠٢٦) تفتح كل حصة بنموذج التعديل (isUpdate) لأن غياب المدرسة اليومي مسجّل فيها،
    /// فنافذة «حفظ التعديلات؟» تطلب «سبب التعديل» دائمًا (حتى ١٦٠ حرفًا) وتسمح بتعديل واحد في اليوم:
    /// `pressSave` يعيد `.needsReason`، ثم يكتب المعلم السبب في التطبيق و`confirmReason` يكمل الحفظ.
    func pressSave() async throws -> SaveState {
        let raw = try await js(Self.trackMessageJS + """
        const b = document.querySelector('button[name="SendAttend"]');
        if (!b) return JSON.stringify({state: 'noButton'});
        b.scrollIntoView({block: 'center'});
        b.click();
        const m = document.querySelector('#absenceAlertModal');
        // النافذة قد تتأخر (تتحقق الصفحة أولًا): ننتظرها حتى ٦ ثوانٍ.
        for (let i = 0; i < 40; i++) {
          await new Promise(r => setTimeout(r, 150));
          if (m && m.classList.contains('show')) break;
        }
        if (!(m && m.classList.contains('show'))) return JSON.stringify({state: 'pressed', msg: window.__jadwaliMsg});
        // الصفحة تطلب السبب متى وُجد الحقل في النافذة (confirmAbsenceAlert يفحص وجوده لا ظهوره).
        if (m.querySelector('#editReason') || m.querySelector('#DirectorRecordReason')) return JSON.stringify({state: 'needsReason'});
        const c = m.querySelector('#btnConfirmAbsenceAlert');
        if (!c) return JSON.stringify({state: 'needsReason'});
        c.click();
        return JSON.stringify({state: 'confirmed'});
        """)
        note("حفظ: \(raw)")
        if raw.contains("\"noButton\"") { return .noButton }
        if raw.contains("\"needsReason\"") { return .needsReason }
        return await waitForLeave()
    }

    /// يكتب سبب التعديل (كتبه المعلم في التطبيق) في نافذة «حفظ التعديلات؟» ويضغط «حفظ» فيها.
    func confirmReason(_ reason: String) async throws -> SaveState {
        let text = String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        let quoted = String(data: try JSONSerialization.data(withJSONObject: [text]), encoding: .utf8) ?? "[\"\"]"
        let raw = try await js(Self.trackMessageJS + """
        const reason = \(quoted)[0];
        const m = document.querySelector('#absenceAlertModal');
        if (!m) return JSON.stringify({state: 'noModal'});
        for (const sel of ['#editReason', '#DirectorRecordReason']) {
          const el = m.querySelector(sel);
          if (!el) continue;
          el.value = reason;
          el.dispatchEvent(new Event('input', {bubbles: true}));
          el.dispatchEvent(new Event('change', {bubbles: true}));
        }
        const c = m.querySelector('#btnConfirmAbsenceAlert');
        if (!c) return JSON.stringify({state: 'noButton'});
        c.click();
        return JSON.stringify({state: 'confirmed'});
        """)
        note("حفظ بسبب: \(raw)")
        if !raw.contains("\"confirmed\"") { return .noButton }
        return await waitForLeave()
    }

    /// يسجّل آخر رسالة تعرضها الصفحة (showMessage) في `window.__jadwaliMsg` لنعرف الرفض وسببه.
    private static let trackMessageJS = """
    window.__jadwaliMsg = null;
    if (typeof window.showMessage === 'function' && !window.__jadwaliWrapped) {
      const orig = window.showMessage;
      window.showMessage = function (type, msg) { window.__jadwaliMsg = {type: String(type), msg: String(msg || '')}; return orig.apply(this, arguments); };
      window.__jadwaliWrapped = true;
    }
    """

    /// بعد «حفظ»: النجاح أن تنتقل الصفحة إلى صفحة الجدول؛ رسالة من الصفحة غير ١ = رفض.
    private func waitForLeave() async -> SaveState {
        for _ in 0..<60 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            if let p = webView.url?.path.lowercased(), !p.contains("attendstudents"), !p.contains("managelecture") {
                note("حُفظ التحضير: \(p)")
                return .saved
            }
            if let raw = try? await js("return JSON.stringify(window.__jadwaliMsg || null);"),
               let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: String],
               let type = obj["type"], type != "1" {
                note("رفض الحفظ: \(raw)")
                return .rejected(obj["msg"] ?? "")
            }
        }
        return .unknown
    }

    enum SaveState: Equatable { case noButton, saved, needsReason, rejected(String), unknown }

    /// بعد الحفظ: يتأكد من جدول مدرستي (GetCal، HasAttendance) أن رصد هذه الحصة سُجّل. قراءة فقط. nil إن تعذّرت القراءة.
    func verifyRecorded(_ l: MLesson) async -> Bool? {
        do {
            try await openTimetable()
            let day = try await getCal(Date())
            let found = day.rows.compactMap(Self.lesson).first { $0.id == l.id }
            note("تحقق الحفظ \(l.className) الحصة \(l.slot): \(found.map { $0.hasAttendance ? "سُجّل" : "لم يُسجَّل" } ?? "لم أجد الحصة")")
            return found?.hasAttendance
        } catch {
            note("تحقق الحفظ: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - غياب اليوم (للإرسال إلى WE CAN)

    struct DayAbsences {
        /// اسم الفصل كما في مدرستي ← أسماء الغائبين فيه (من كل حصصه اليوم).
        var byClass: [String: [String]] = [:]
        /// فصول حصصها اليوم لم يُرصد حضورها بعد في مدرستي.
        var notRecorded: [String] = []
    }

    /// يقرأ الغائبين من صفحات تحضير حصص اليوم في مدرستي، قراءة فقط بلا أي ضغط.
    /// الغائب: «غائب» (Attend=12) أو حالة غياب محفوظة (AttendStatusId ١ أو ٢ أو ٦).
    func todaysAbsences() async -> DayAbsences? {
        await settle()
        await syncToday()
        if lastError != nil { return nil }
        busy = true
        defer { busy = false }
        var out = DayAbsences()
        do {
            for l in todaysLessons {
                let name = l.className.trimmingCharacters(in: .whitespaces)
                if out.byClass[name] == nil { out.byClass[name] = [] }
                guard l.hasAttendance, let url = lectureURL(l) else {
                    if !out.notRecorded.contains(name) { out.notRecorded.append(name) }
                    continue
                }
                try await load(url)
                await waitForRows()
                let raw = try await js("""
                const absent = new Set(['1', '2', '6']);
                const names = [];
                document.querySelectorAll('tr.attend-row').forEach(tr => {
                  const a = tr.querySelector('input[name^="Attend["]:checked');
                  const s = tr.querySelector('input[name$=".AttendStatusId"]:checked');
                  const old = tr.getAttribute('data-old-status');
                  const isAbsent = (a && a.value === '12') || (s && absent.has(s.value)) || (!a && !s && old !== null && absent.has(old));
                  if (!isAbsent) return;
                  const n = tr.querySelector('input[name$=".StudentName"]');
                  names.push((tr.getAttribute('data-student-name') || (n ? n.value : '')).trim());
                });
                return JSON.stringify({rows: document.querySelectorAll('tr.attend-row').length, names: names});
                """)
                guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else { continue }
                note("غياب \(name) الحصة \(l.slot): \((obj["names"] as? [String])?.count ?? 0) من \(obj["rows"] ?? 0)")
                for n in (obj["names"] as? [String]) ?? [] where !n.isEmpty && !(out.byClass[name] ?? []).contains(n) {
                    out.byClass[name, default: []].append(n)
                }
            }
            return out
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            note("خطأ: \(lastError ?? "")")
            return nil
        }
    }

    // MARK: - Lesson preparation (تحضير الدرس)

    /// صفحة الجدول الأسبوعي للمعلم في مدرستي (منها يبدأ «إعداد الدرس»).
    func prepURL(schoolId: String) -> URL? {
        var c = URLComponents(url: Self.base.appendingPathComponent("SchoolSchedule/Schedule/TeacherSchedule"),
                              resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "SchoolId", value: schoolId)]
        return c?.url
    }

    /// تاريخ الحصة من DateTicks (تكات .NET لمنتصف ليل يوم الحصة).
    static func lessonDate(_ l: MLesson) -> Date? {
        guard let t = Int64(l.dateTicks), t > 621_355_968_000_000_000 else { return nil }
        let utc = Date(timeIntervalSince1970: TimeInterval(t - 621_355_968_000_000_000) / 10_000_000)
        var g = Calendar(identifier: .gregorian)
        g.timeZone = TimeZone(identifier: "UTC") ?? .current
        return Weekdays.calendar.date(from: g.dateComponents([.year, .month, .day], from: utc))
    }

    /// أحد الأسبوع الذي فيه التاريخ.
    static func sunday(of date: Date) -> Date {
        let d = Weekdays.calendar.startOfDay(for: date)
        return Weekdays.calendar.date(byAdding: .day, value: -Weekdays.weekday(of: d), to: d) ?? d
    }

    /// رقم أسبوع الدراسة في العام كله وعدد أسابيع العام (من `SchoolCalendar`): مسارات مدرستي «مقررات العام
    /// الدراسي» تضم دروس الفصلين، فالأسبوع الأول من الفصل الثاني يأتي بعد آخر أسبوع من الأول.
    static func studyWeek(of date: Date) -> (week: Int, total: Int)? {
        guard let w = SchoolCalendar.week(on: date) else { return nil }
        let sun = sunday(of: date)
        let days = (0..<5).compactMap { Weekdays.calendar.date(byAdding: .day, value: $0, to: sun) }
        guard let s = days.lazy.compactMap({ SchoolCalendar.semester(on: $0) }).first else { return nil }
        var before = 0
        for x in SchoolCalendar.semesters {
            if x.start == s.start { break }
            before += SchoolCalendar.totalWeeks(in: x)
        }
        let total = SchoolCalendar.semesters.reduce(0) { $0 + SchoolCalendar.totalWeeks(in: $1) }
        return (before + w.number, max(total, 1))
    }

    /// حصة من الجدول الأسبوعي للمعلم، ومعها الدرس المقترح لها.
    struct PrepCard: Codable, Identifiable, Equatable {
        var id: String { "\(day)-\(slot)-\(classId)" }
        let day: Int
        let slot: Int
        let classId: String
        let className: String
        let subject: String
        /// new: بانتظار الإعداد، prepared: مُعدّة، closed: مضى وقتها دون إعداد.
        let state: String
        let href: String?
        let data: String?
        /// رقم المسار (المادة) في شجرة مدرستي؛ مفتاح قائمة دروسه في `lessonTrees`.
        let track: String?
        /// [المسار، الوحدة (والفصل)، الدرس] بأرقام شجرة مدرستي.
        var chain: [String]?
        var path: [String]?
        var lesson: String?
        var index: Int?
        var total: Int?

        /// الحصة نفسها بدرس اختاره المعلم من القائمة.
        func choosing(_ t: TreeLesson, in list: [TreeLesson]) -> PrepCard {
            var c = self
            c.chain = t.chain; c.path = t.path; c.lesson = t.lesson
            c.index = list.firstIndex(of: t); c.total = list.count
            return c
        }
    }

    /// درس من شجرة المسار بترتيبها: [المسار، الوحدة (والفصل)، الدرس] وعناوين الوحدات.
    struct TreeLesson: Codable, Equatable, Hashable {
        let chain: [String]
        let path: [String]
        let lesson: String
    }

    /// دروس كل مسار (بترتيب الشجرة) من آخر قراءة للأسبوع، لاختيار الدرس يدويًا.
    @Published private(set) var lessonTrees: [String: [TreeLesson]] = [:]
    /// تاريخ قراءة الأشجار: تُستعمل المحفوظة أسبوعًا ثم تُقرأ من جديد.
    private var treesDate: Date?

    /// دروس مسار الحصة.
    func lessons(for c: PrepCard?) -> [TreeLesson] {
        guard let t = c?.track else { return [] }
        return lessonTrees[t] ?? []
    }

    /// الدرس المقترح للحصة المفتوحة في «تحضير الدرس».
    @Published private(set) var plannedPick: PrepCard?

    /// يقرأ حصص الأسبوع من الجدول الأسبوعي (POST إلى GetTeacherSchedule بالرابط الموجود في الصفحة، ومعه رمز
    /// الحماية الذي تضيفه الصفحة لطلبات jQuery)، ثم يقترح لكل حصة بانتظار الإعداد درسًا من شجرة مسارها
    /// (GET إلى DrawTreeToClassLesson). مدرستي لا تعطي رقم أسبوع للدروس، فالتوزيع متساوٍ على أسابيع الفصل:
    /// الفصل الذي له k حصص في الأسبوع تأخذ حصته رقم j الدرس floor(((أسبوع-1)×k + j) × عدد الدروس / (أسابيع الفصل × k)).
    /// قراءة فقط.
    func planWeek(of date: Date) async throws -> [PrepCard] {
        await settle()
        guard let sid = schoolIdEnc ?? lessons.first?.schoolIdDec, let url = prepURL(schoolId: sid) else {
            throw MadrasatiError.noSchool
        }
        // الصفحة مفتوحة من قبل (التنقل بين الأسابيع): لا نعيد تحميلها، فالطلب نفسه يحدد الأسبوع.
        var ready = isOpen(url)
        if ready { ready = try await isTeacherRole() }
        if !ready {
            try await load(url)
            if !(try await isTeacherRole()) {
                try await switchToTeacher(schoolId: sid)
                try await load(url)
            }
        }
        let info = Self.studyWeek(of: date)
        // أشجار الدروس المعروفة (أقل من أسبوع) لا تُقرأ ثانية.
        let fresh = treesDate.map { Date().timeIntervalSince($0) < 7 * 86400 } ?? false
        let knownJSON = fresh ? (String(data: (try? JSONEncoder().encode(lessonTrees)) ?? Data(), encoding: .utf8) ?? "{}") : "{}"
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy/MM/dd"
        let raw = try await js("""
        const date = '\(f.string(from: Self.sunday(of: date)))', week = \(info?.week ?? 0), totalWeeks = \(max(info?.total ?? 1, 1));
        const wait = ms => new Promise(r => setTimeout(r, ms));
        for (let k = 0; k < 50 && (typeof getTeacherScheduleUrl === 'undefined' || !window.jQuery); k++) await wait(200);
        if (typeof getTeacherScheduleUrl === 'undefined' || !window.jQuery) throw new Error('لم تكتمل صفحة الجدول الأسبوعي');
        const school = (document.querySelector('#hSchoolId') || {}).value || new URLSearchParams(location.search).get('SchoolId') || '';
        const treeUrl = '/Teacher/Lessons/DrawTreeToClassLesson?schoolId=' + encodeURIComponent(school);
        const data = await new Promise((res, rej) => jQuery.post(getTeacherScheduleUrl + '&week=0&ScheduleDate=' + date, null)
          .done(res).fail(x => rej(new Error('GetTeacherSchedule ' + x.status))));
        const doc = new DOMParser().parseFromString((data && data.html) || data, 'text/html');
        const txt = (c, s) => { const e = c.querySelector(s); return e ? e.textContent.trim().replace(/\\s+/g, ' ') : ''; };
        const cards = Array.from(doc.querySelectorAll('.cs-lesson-card')).map(c => {
          const a = c.querySelector('a[href*="ManageLecture"]');
          return {day: +c.dataset.day || 0, slot: +c.dataset.lectureId || 0, classId: c.dataset.classId || '', subjectId: c.dataset.subjectId || '',
            className: txt(c, 'small'), subject: txt(c, 'h2'),
            state: a ? 'prepared' : (c.classList.contains('no-lesson') && c.dataset.data ? 'new' : 'closed'),
            href: a ? a.getAttribute('href') : null, data: c.dataset.data || null};
        }).sort((x, y) => x.day - y.day || x.slot - y.slot);
        const get = id => new Promise((res, rej) => jQuery.ajax({url: treeUrl, type: 'GET', dataType: 'json', cache: false, data: {id: id}})
          .done(r => res((r && r.obj) || [])).fail(x => rej(new Error('DrawTreeToClassLesson ' + x.status))));
        const known = \(knownJSON);
        const trees = {};
        // فروع الشجرة تُقرأ معًا (لا واحدًا بعد الآخر) ثم تُجمع بترتيبها.
        async function walk(track, id, ids, titles, depth) {
          if (depth > 5) return [];
          const items = (await get(id)).filter(x => x.CodeType !== 'ClassRoomG');
          if (!items.length) return [];
          if (items[0].CodeType === 'LESSON')
            return items.map(x => ({chain: [String(track)].concat(ids, [String(x.Id)]), path: titles, lesson: (x.Title || '').trim()}));
          const parts = await Promise.all(items.map(x =>
            walk(track, x.Id, ids.concat([String(x.Id)]), titles.concat([(x.Title || '').trim()]), depth + 1)));
          return [].concat(...parts);
        }
        const tracks = [...new Set(cards.filter(c => c.state === 'new' && c.subjectId).map(c => c.subjectId))];
        cards.forEach(c => { if (c.state === 'new' && c.subjectId) c.track = c.subjectId; });
        await Promise.all(tracks.map(async t => {
          if (known[t] && known[t].length) { trees[t] = known[t]; return; }
          try { trees[t] = await walk(t, t, [], [], 0); } catch (e) { trees[t] = []; }
        }));
        if (week > 0) {
          for (const c of cards) {
            if (c.state !== 'new' || !c.subjectId) continue;
            const flat = trees[c.subjectId] || [];
            if (!flat.length) continue;
            const same = cards.filter(x => x.classId === c.classId && x.subject === c.subject);
            const k = same.length, j = same.indexOf(c);
            const idx = Math.min(flat.length - 1, Math.max(0, Math.floor(((week - 1) * k + j) * flat.length / (totalWeeks * k))));
            Object.assign(c, flat[idx], {index: idx, total: flat.length});
          }
        }
        cards.forEach(c => { delete c.subjectId; });
        return JSON.stringify({cards: cards, trees: trees});
        """)
        struct Plan: Decodable { let cards: [PrepCard]; let trees: [String: [TreeLesson]] }
        let plan = try? JSONDecoder().decode(Plan.self, from: Data(raw.utf8))
        let cards = plan?.cards ?? []
        for (k, v) in plan?.trees ?? [:] where !v.isEmpty { lessonTrees[k] = v }
        if !fresh, !(plan?.trees ?? [:]).isEmpty { treesDate = Date() }
        notePrepared(cards, week: date)
        save()
        note("إعداد الدرس: الأسبوع \(info?.week ?? 0) — \(cards.count) حصة، \(cards.filter { $0.state == "new" }.count) بانتظار الإعداد")
        return cards
    }

    /// الحساب بدور المعلم؟ شعار الصفحة يشير إلى ChangeUserTypeToParentFromTeacher بدور المعلم، وإلى
    /// /Dashboards/Schools بدور وليّ الأمر. بدور وليّ الأمر يعيد GetTeacherSchedule «لايوجد جدول دراسي في هذه الفترة».
    private func isTeacherRole() async throws -> Bool {
        try await js("""
        const teacher = () => document.querySelector('a[href*="ChangeUserTypeToParentFromTeacher"]');
        for (let k = 0; k < 150 && !teacher() && document.readyState !== 'complete'; k++) await new Promise(r => setTimeout(r, 100));
        return teacher() ? 'yes' : 'no';
        """) == "yes"
    }

    /// في لوحة الحساب: رابط الانتقال لدور المعلم (مدرسة `sid` أولًا)، أو `teacher` إن كان الحساب بدور المعلم أصلًا
    /// (لا يظهر الرابط حينها)، أو نص فارغ بعد ٢٠ ثانية.
    static let teacherLinkJS = """
    for (let k = 0; k < 100; k++) {
      if (document.querySelector('a[href*="ChangeUserTypeToParentFromTeacher"]')) return 'teacher';
      const a = document.querySelector('a[href*="ChangeUserTypeToTeacherFromParent/' + sid + '"]')
        || document.querySelector('a[href*="ChangeUserTypeToTeacherFromParent"]');
      if (a) return a.getAttribute('href');
      await new Promise(r => setTimeout(r, 200));
    }
    return '';
    """

    /// ينتقل إلى دور المعلم كما يفعل المعلم: رابط «الصفحة الرئيسية» للمدرسة في /Dashboards/Schools
    /// (ChangeUserTypeToTeacherFromParent/{SchoolId}). تغيير دور فقط، لا يحفظ شيئًا.
    private func switchToTeacher(schoolId: String) async throws {
        if !isOpen(Self.dashboard) { try await load(Self.dashboard) }
        let href = try await js("const sid = '\(schoolId)';\n" + Self.teacherLinkJS)
        // الصفحة السابقة كانت قديمة أو بلا شعار: الحساب بدور المعلم أصلًا، ومن نادانا يعيد فتح صفحته.
        if href == "teacher" { note("الدور: الحساب بدور المعلم أصلًا"); return }
        note("الدور: وليّ الأمر؛ الانتقال لدور المعلم \(href.isEmpty ? "تعذّر" : "")")
        if href.isEmpty {
            // للتشخيص في «ردود مدرستي»: أين وصلنا وما الروابط التي في الصفحة.
            let links = (try? await js("""
            return document.readyState + ' ' + JSON.stringify(Array.from(document.querySelectorAll('a[href]'))
              .map(a => a.getAttribute('href')).filter(h => h && h.startsWith('/')).slice(0, 40));
            """)) ?? ""
            note("لم أجد رابط دور المعلم في \(webView.url?.path ?? "؟"): \(links)")
        }
        guard !href.isEmpty, let u = URL(string: href, relativeTo: Self.base) else {
            throw MadrasatiError.failed(tr("الحساب في مدرستي بدور وليّ الأمر؛ افتح «الصفحة الرئيسية» للمدرسة بدور المعلم ثم أعد المحاولة", "The Madrasati account is in the parent role; open the school's home page in the teacher role, then try again"))
        }
        try await load(u)
    }

    enum PrepState: Equatable {
        /// صفحة «إعداد الدرس» مفتوحة وفيها قائمة المسار التعليمي.
        case form
        /// الحصة مُعدّة من قبل: صفحة «إدارة الحصص» مفتوحة.
        case prepared
        case unavailable(String)
    }

    /// يفتح «إعداد الدرس» لحصة اليوم: يقرأ بطاقتها من خطة أسبوعها (اليوم ورقم الحصة والفصل)،
    /// فإن كانت بانتظار الإعداد فتح صفحة الإعداد لها وحدها، وإن كانت مُعدّة فتح صفحة «إدارة الحصص».
    func openPrep(_ l: MLesson) async throws -> PrepState {
        guard let date = Self.lessonDate(l) else { throw MadrasatiError.failed(tr("رابط الحصة غير صالح.", "The lesson link isn't valid.")) }
        if schoolIdEnc == nil { schoolIdEnc = l.schoolIdDec }
        let cards = try await planWeek(of: date)
        let day = Weekdays.weekday(of: date)
        let same = cards.filter { $0.day == day && $0.slot == l.slot }
        guard let card = same.first(where: { $0.classId == l.classRoomId }) ?? same.first else {
            return .unavailable(tr("لم أجد الحصة في الجدول الأسبوعي", "The lesson wasn't found in the weekly timetable"))
        }
        plannedPick = card
        switch card.state {
        case "new":
            guard let d = card.data else { break }
            try await openForm(data: d)
            return .form
        case "prepared":
            if let href = card.href, let u = URL(string: href, relativeTo: Self.base) {
                try await load(u)
                return .prepared
            }
        default:
            return .unavailable(tr("لا يمكن إعداد درس لحصة مضى وقتها", "A lesson that has passed can't be prepared"))
        }
        return .unavailable(tr("تعذّر فتح إعداد الدرس", "Couldn't open lesson preparation"))
    }

    /// يرسل قيمة `data` لبطاقة الحصة إلى /Teacher/Lessons/MultiLessonDetailsNew كما يفعل زر «إعداد الدرس»
    /// (نموذج POST من داخل الصفحة، بلا رمز حماية)، ثم ينتظر نموذج الإعداد (POST إلى MlutiLessonPlan). لا يحفظ شيئًا.
    private func openForm(data: String) async throws {
        let d = String(data.filter { $0.isLetter || $0.isNumber })
        try await navigate { w in
            w.evaluateJavaScript("""
            (function () {
              var f = document.createElement('form');
              f.method = 'post';
              f.action = '/Teacher/Lessons/MultiLessonDetailsNew';
              var i = document.createElement('input');
              i.type = 'hidden'; i.name = 'data'; i.value = '\(d)';
              f.appendChild(i);
              document.body.appendChild(f);
              f.submit();
            })();
            """)
        }
        let r = try await js("""
        for (let k = 0; k < 250; k++) {
          if (document.querySelector('#LessonForm #SelectedUnitId') && typeof DrawTrees === 'function') return 'yes';
          await new Promise(r => setTimeout(r, 80));
        }
        return 'no';
        """)
        if r != "yes" { throw MadrasatiError.failed(tr("لم تظهر صفحة إعداد الدرس", "The lesson preparation page didn't appear")) }
        // قبل اختيار الدرس: تغيير نوع الدرس قد يعيد بناء قوائم المسار في الصفحة.
        let mode = try await js(Self.lessonModeJS + Self.pickInPersonJS)
        note("نوع الدرس: \(mode)")
    }

    /// حقل «نوع الدرس» (LessonType) في صفحة الإعداد: ١ متزامن عن بعد (تيمز)، ٢ حضوري. `mode()` ما هو مختار الآن.
    static let lessonModeJS = """
    const types = Array.from(document.querySelectorAll('[name="LessonType"]'));
    const label = e => { const l = e.closest('label') || (e.id && document.querySelector('label[for="' + e.id + '"]')); return l ? l.textContent.trim().replace(/\\s+/g, ' ') : ''; };
    const radios = types.filter(e => e.type === 'radio');
    const school = radios.find(e => label(e).includes('حضوري')) || radios.find(e => e.value === '2');
    const mode = () => !types.length ? 'none'
      : (radios.length ? !!(school && school.checked) : types[0].value === '2') ? 'school' : 'remote';
    """

    /// يختار «حضوري» (طلب المعلم: كل الدروس حضورية، والصفحة تبدأ بـ«عن بعد»).
    static let pickInPersonJS = """
    if (mode() === 'remote') {
      const fire = e => e.dispatchEvent(new Event('change', {bubbles: true}));
      if (school) { school.click(); if (!school.checked) { school.checked = true; fire(school); } }
      else if (!radios.length) { types[0].value = '2'; fire(types[0]); }
      await new Promise(r => setTimeout(r, 300));
    }
    return mode() + ' ' + JSON.stringify(types.map(e => [e.type, e.value, !!e.checked, label(e)]));
    """

    /// يختار المسار ثم الوحدة ثم الدرس في قوائم صفحة الإعداد كما يفعل المعلم (DrawTrees لكل مستوى).
    private func applyChain(_ chain: [String]) async throws {
        guard let json = try? JSONSerialization.data(withJSONObject: chain), let list = String(data: json, encoding: .utf8) else { return }
        let r = try await js("""
        const chain = \(list);
        const wait = ms => new Promise(r => setTimeout(r, ms));
        async function until(f, n = 190) { for (let k = 0; k < n; k++) { const v = f(); if (v) return v; await wait(80); } return null; }
        const track = await until(() => document.querySelector('#SelectedUnitId'));
        if (!track || !window.jQuery || typeof DrawTrees !== 'function') return 'لم تظهر قائمة «المسار التعليمي للحصة»';
        if (!Array.from(track.options).some(o => o.value === chain[0])) return 'المسار التعليمي غير موجود في الصفحة';
        jQuery('#trees').empty();
        const lc = document.querySelector('#hfLevelsCount'); if (lc) lc.value = 1;
        jQuery(track).val(chain[0]).trigger('change.select2');
        DrawTrees(1, chain[0]);
        for (let i = 1; i < chain.length; i++) {
          const level = i + 1, v = chain[i];
          const sel = await until(() => {
            const s = document.querySelector('#SelectedTrees_' + level);
            return s && Array.from(s.options).some(o => o.value === v) ? s : null;
          });
          if (!sel) return 'لم تظهر قائمة المستوى ' + level;
          if (i === chain.length - 1) {
            jQuery(sel).val([v]).trigger('change');
            sel.scrollIntoView({block: 'center'});
          } else {
            jQuery(sel).val(v).trigger('change.select2');
            DrawTrees(level, v);
          }
        }
        return 'ok';
        """)
        if r != "ok" { throw MadrasatiError.failed(r) }
    }

    struct SmartPick {
        let path: [String]
        let lesson: String
        let index: Int
        let total: Int
    }

    /// الاختيار الذكي في صفحة الإعداد المفتوحة: يختار الدرس المقترح للحصة من خطة الأسبوع. لا يحفظ شيئًا.
    func smartSelect() async throws -> SmartPick {
        guard let p = plannedPick, let chain = p.chain, let lesson = p.lesson else {
            throw MadrasatiError.failed(tr("لا يوجد درس مقترح لهذه الحصة", "No suggested lesson for this period"))
        }
        try await applyChain(chain)
        return SmartPick(path: p.path ?? [], lesson: lesson, index: p.index ?? 0, total: p.total ?? 0)
    }

    /// يختار في صفحة الإعداد المفتوحة درسًا اختاره المعلم من قائمة دروس المسار. لا يحفظ شيئًا.
    func choose(_ t: TreeLesson) async throws {
        try await applyChain(t.chain)
        if let p = plannedPick { plannedPick = p.choosing(t, in: lessons(for: p)) }
    }

    struct PrepStatus {
        /// عدد الدروس المختارة في قائمة الدروس.
        let lessons: Int
        /// إثراءات وواجبات واختبارات وأنشطة مضافة في الصفحة.
        let resources: Int
        /// نوع الحصة «مراجعة» (لا تشترط مدرستي تكليفات له).
        let review: Bool
        /// نوع الدرس المختار في الصفحة «حضوري».
        let inPerson: Bool
        var needsEnrichment: Bool { resources == 0 && !review }
    }

    func prepStatus() async throws -> PrepStatus {
        let raw = try await js(Self.lessonModeJS + """
        const len = a => (Array.isArray(a) ? a.length : 0);
        const ls = document.querySelector('select.LESSONCURR');
        return JSON.stringify({
          inPerson: mode() === 'school',
          lessons: ls ? Array.from(ls.selectedOptions).filter(o => o.value).length : 0,
          resources: len(window.listOfAssignments) + len(window.listOfExams) + len(window.listOfProjects) + len(window.listOfActivities),
          review: !!document.querySelector('input[name="LessonTempleateType"][value="2"]:checked')
        });
        """)
        let o = (try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]) ?? [:]
        return PrepStatus(lessons: (o["lessons"] as? Int) ?? 0,
                          resources: (o["resources"] as? Int) ?? 0,
                          review: (o["review"] as? Bool) ?? false,
                          inPerson: (o["inPerson"] as? Bool) ?? false)
    }

    /// قائمة البنك قد تعرض مؤشر تحميل أولًا، فلا يُحكم بأنها فارغة إلا بعد انتهاء طلبات الصفحة.
    static let enrichmentJS = """
    const wait = ms => new Promise(r => setTimeout(r, ms));
    async function until(f, n = 100) { for (let k = 0; k < n; k++) { const v = f(); if (v) return v; await wait(200); } return null; }
    if (Array.isArray(window.listOfActivities) && window.listOfActivities.length)
      return JSON.stringify({ok: true, name: window.listOfActivities[0].activityName || ''});
    if (typeof loadActivities !== 'function') return JSON.stringify({ok: false, reason: 'لم أجد زر «إضافة إثراء»'});
    const old = document.querySelector('#divSearchActivitesResultId'); if (old) old.innerHTML = '';
    loadActivities();
    const box = () => document.querySelector('#divSearchActivitesResultId');
    let idle = 0;
    const listed = await until(() => {
      if (box() && box().querySelector('.selectActivity')) return true;
      idle = box() && box().innerHTML.trim() && !(window.jQuery && jQuery.active) ? idle + 1 : 0;
      return idle >= 8;
    });
    const btn = box() && box().querySelector('.selectActivity');
    const m = btn && (btn.getAttribute('onclick') || '').match(/addActivityToLesson\\('([^']+)'\\)/);
    if (!m || typeof addActivityToLesson !== 'function') {
      if (typeof showhidedivs === 'function') showhidedivs('secondPage', 'mainPage');
      return JSON.stringify({ok: false, reason: listed ? 'لا يوجد إثراء لهذا الدرس في بنك الإثراءات' : 'لم تكتمل قائمة الإثراءات في مدرستي',
        page: box() ? box().textContent.trim().replace(/\\s+/g, ' ').slice(0, 120) : ''});
    }
    const name = (document.getElementById('activityName_' + m[1]) || {}).value || '';
    addActivityToLesson(m[1]);
    await wait(500);
    return JSON.stringify({ok: Array.isArray(window.listOfActivities) && window.listOfActivities.length > 0, name: name, reason: 'لم يُضف الإثراء'});
    """

    /// يضيف أول إثراء من «بنك الإثراءات» للدرس المختار كما يفعل المعلم: «إضافة إثراء» (loadActivities ← AddActivity،
    /// ثم القائمة من GetActivitiesList) ثم «اختر الإثراء» (addActivityToLesson: يضيفه إلى listOfActivities في الصفحة
    /// ويرسل AddActivityToLecture). يعيد اسم الإثراء.
    func addEnrichment() async throws -> String {
        let raw = try await js(Self.enrichmentJS)
        let o = (try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]) ?? [:]
        note("إعداد الدرس: إثراء \(raw)")
        guard (o["ok"] as? Bool) == true else {
            throw MadrasatiError.failed((o["reason"] as? String) ?? tr("لم يُضف الإثراء", "The enrichment wasn't added"))
        }
        return (o["name"] as? String) ?? ""
    }

    /// يضغط «حفظ و إنهاء» في الصفحة نفسها بعد تأكيد المعلم (لا نرسل طلب الحفظ بأنفسنا): الصفحة تتحقق
    /// (validateForm) ثم ترسل LessonForm إلى /Teacher/Lessons/SaveLastLessonPlan مع __RequestVerificationToken
    /// فتنتقل. الرفض يظهر برسالة الصفحة showMessage(2, …). النجاح = انتقال الصفحة من MultiLessonDetailsNew.
    func savePrep() async throws -> (ok: Bool, message: String) {
        let started = try await js("""
        if (!window.__jdwMsgHook && typeof window.showMessage === 'function') {
          const orig = window.showMessage;
          window.showMessage = function (t, m) { window.__jdwMsg = {t: String(t), m: String(m || '')}; return orig.apply(this, arguments); };
          window.__jdwMsgHook = true;
        }
        window.__jdwMsg = null;
        const b = jQuery('.submit-form-btn').first();
        if (!b.length) return 'none';
        setTimeout(() => b.trigger('click'), 0);
        return 'ok';
        """)
        if started != "ok" { return (false, tr("لم أجد زر «حفظ و إنهاء»", "The “Save and finish” button wasn't found")) }
        for _ in 0..<160 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            if let p = webView.url?.path.lowercased(), !p.contains("multilessondetailsnew") {
                var k = 0
                repeat {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    k += 1
                } while loader.readyAt == nil && k < 200
                note("إعداد الدرس: انتقلت الصفحة بعد الحفظ إلى \(webView.url?.path ?? "")")
                return (isOnSchoolSite, isOnSchoolSite ? tr("تم حفظ إعداد الدرس", "Lesson preparation saved") : tr("انتهت جلسة مدرستي", "The Madrasati session has ended"))
            }
            guard let raw = try? await js("return JSON.stringify(window.__jdwMsg || null);"), raw != "null",
                  let o = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else { continue }
            let t = (o["t"] as? String) ?? ""
            let m = (o["m"] as? String) ?? ""
            note("إعداد الدرس: رسالة الصفحة \(t): \(m)")
            // رسالة «تم إضافة الإثراء» وأمثالها نوعها ١؛ نجاح الحفظ نفسه يُعرف بانتقال الصفحة.
            if t != "1" { return (false, m.isEmpty ? tr("لم يُحفظ", "Not saved") : m) }
        }
        return (false, tr("لم تؤكد مدرستي الحفظ؛ راجع الصفحة", "Madrasati didn't confirm the save; check the page"))
    }

    /// تحضير حصة من خطة الأسبوع كاملًا: صفحة الإعداد ← الدرس المقترح ← إثراء ← «حفظ و إنهاء».
    /// يُستدعى فقط بعد تأكيد المعلم.
    func prepareCard(_ c: PrepCard) async throws {
        guard c.state == "new", let d = c.data, let chain = c.chain else {
            throw MadrasatiError.failed(tr("لا يوجد درس مقترح لهذه الحصة", "No suggested lesson for this period"))
        }
        try await openForm(data: d)
        try await applyChain(chain)
        _ = try await addEnrichment()
        // لا يُحفظ درس «عن بعد» دون علم المعلم.
        guard try await prepStatus().inPerson else {
            throw MadrasatiError.failed(tr("لم يُختر «حضوري» في صفحة مدرستي، فلم يُحفظ الدرس", "“In person” couldn't be selected in Madrasati, so the lesson wasn't saved"))
        }
        let r = try await savePrep()
        if !r.ok { throw MadrasatiError.failed(r.message) }
    }

    // MARK: - Page inspector (قراءة فقط)

    /// يسجّل في «ردود مدرستي» بنية الصفحة المفتوحة الآن: النماذج، والقوائم المنسدلة، والحقول، والأزرار،
    /// والروابط، والعناوين التي تستدعيها سكربتات الصفحة. لا يضغط شيئًا ولا يرسل شيئًا.
    func inspectCurrentPage() async {
        do {
            let raw = try await js("""
            const pick = (arr, n) => arr.slice(0, n);
            const text = el => (el.innerText || el.value || '').trim().replace(/\\s+/g, ' ').slice(0, 60);
            const forms = pick(Array.from(document.forms).map(f => ({id: f.id, action: f.getAttribute('action'), method: f.method})), 20);
            const selects = pick(Array.from(document.querySelectorAll('select')).map(s => ({
              name: s.name, id: s.id, count: s.options.length,
              first: pick(Array.from(s.options).map(o => o.value + '=' + o.text.trim()), 6)
            })), 30);
            const inputs = pick(Array.from(document.querySelectorAll('input:not([type=hidden])')).map(i => (i.type + ':' + (i.name || i.id))), 60);
            const hidden = pick(Array.from(document.querySelectorAll('input[type=hidden]')).map(i => i.name || i.id), 60);
            const buttons = pick(Array.from(document.querySelectorAll('button, input[type=submit], a.btn')).map(b => (b.name || b.id || '') + ':' + text(b)), 50);
            const links = pick(Array.from(document.querySelectorAll('a[href]')).map(a => a.getAttribute('href')).filter(h => h && h.startsWith('/') ), 80);
            const scriptText = Array.from(document.scripts).map(s => s.textContent || '').join('\\n');
            const urls = Array.from(new Set((scriptText.match(/['"](\\/[A-Za-z][A-Za-z0-9_\\/-]{3,})['"]/g) || []).map(u => u.slice(1, -1)))).slice(0, 80);
            return JSON.stringify({url: location.pathname, title: document.title, forms, selects, inputs, hidden, buttons, links, scriptUrls: urls});
            """)
            note("فحص الصفحة: \(raw)")
        } catch {
            note("فحص الصفحة: خطأ \(error.localizedDescription)")
        }
    }

    // MARK: - Page dialogs → نوافذ التطبيق

    nonisolated func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                             initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            self.note("رسالة من الصفحة: \(message)")
            self.dialog = WebDialog(message: message, isConfirm: false) { _ in completionHandler() }
        }
    }

    nonisolated func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                             initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        Task { @MainActor in
            self.note("تأكيد من الصفحة: \(message)")
            self.dialog = WebDialog(message: message, isConfirm: true) { completionHandler($0) }
        }
    }

    private func jsString(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        let arr = String(data: data, encoding: .utf8) ?? "[\"\"]"
        return String(arr.dropFirst().dropLast())
    }
}

/// يعرض نافذة الويب نفسها داخل شاشة، ويعيدها لمكانها المخفي عند الإغلاق.
struct MadrasatiWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        let wv = Madrasati.shared.webView
        wv.removeFromSuperview()
        wv.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(wv)
        NSLayoutConstraint.activate([
            wv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            wv.topAnchor.constraint(equalTo: container.topAnchor),
            wv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        let wv = Madrasati.shared.webView
        if wv.superview === uiView {
            wv.removeFromSuperview()
            wv.translatesAutoresizingMaskIntoConstraints = true
            Task { @MainActor in Madrasati.shared.parkOffscreen() }
        }
    }
}
