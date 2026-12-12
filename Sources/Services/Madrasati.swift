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
    let hasAttendance: Bool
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
        case .notLoggedIn: return "سجّل الدخول إلى مدرستي أولًا."
        case .noSchool: return "افتح صفحة «الجدول» في مدرستي مرة واحدة من نافذة الدخول، ثم حدّث."
        case .timeout: return "تأخرت مدرستي في الاستجابة."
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

    @Published private(set) var lessons: [MLesson] = []
    @Published private(set) var lessonsDate: Date?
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

    let webView: WKWebView
    private var navWaiter: CheckedContinuation<Void, Error>?
    private var navToken = 0
    private let fileURL: URL

    private struct Saved: Codable {
        var lessons: [MLesson]
        var lessonsDate: Date?
        var schoolIdEnc: String?
    }

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()   // الجلسة محفوظة بين مرات التشغيل
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800), configuration: config)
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
        }
    }

    private func save() {
        let s = Saved(lessons: lessons, lessonsDate: lessonsDate, schoolIdEnc: schoolIdEnc)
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

    /// حصة مدرستي اليوم المطابقة لحصة من جدول المعلم: برقم الحصة، وإلا باسم الفصل.
    func todaysLesson(for item: ClassItem) -> MLesson? {
        let list = todaysLessons
        if let p = item.period, let l = list.first(where: { $0.slot == p }) { return l }
        let name = Fmt.ar(item.className ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let same = list.filter { Fmt.ar($0.className).trimmingCharacters(in: .whitespaces) == name }
        return same.count == 1 ? same[0] : nil
    }

    private func note(_ s: String) {
        diagnostics.append(s.count > 3000 ? String(s.prefix(3000)) + "…" : s)
        if diagnostics.count > 12 { diagnostics.removeFirst(diagnostics.count - 12) }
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

    func load(_ url: URL) async throws {
        parkIfNeeded()
        navWaiter?.resume(throwing: MadrasatiError.failed("أُلغي التحميل"))
        navWaiter = nil
        navToken += 1
        let token = navToken
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            navWaiter = c
            webView.load(URLRequest(url: url))
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 40_000_000_000)
                guard let self = self, self.navToken == token, let w = self.navWaiter else { return }
                self.navWaiter = nil
                w.resume(throwing: MadrasatiError.timeout)
            }
        }
        loggedIn = isOnSchoolSite
        if !isOnSchoolSite { throw MadrasatiError.notLoggedIn }
    }

    /// يتحقق من الدخول بفتح الصفحة الرئيسية للمعلم: إن تحوّلت إلى صفحة الدخول فالجلسة منتهية.
    func checkLogin() async {
        let url = schoolIdEnc.flatMap { URL(string: "https://schools.madrasati.sa/SchoolManagment/Actions/Teacher/\($0)") }
            ?? URL(string: "https://schools.madrasati.sa/Dashboards/Schools")!
        do {
            try await load(url)
            loggedIn = isOnSchoolSite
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

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.captureSchoolId(from: webView.url)
            if let w = self.navWaiter { self.navWaiter = nil; w.resume() }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            if let w = self.navWaiter { self.navWaiter = nil; w.resume(throwing: error) }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            if let w = self.navWaiter { self.navWaiter = nil; w.resume(throwing: error) }
        }
    }

    /// إذا فتح المعلم صفحة الجدول بنفسه نلتقط رقم المدرسة المشفر من الرابط.
    private func captureSchoolId(from url: URL?) {
        guard let u = url, u.host == Self.base.host else { return }
        let parts = u.path.split(separator: "/").map(String.init)
        if let i = parts.firstIndex(where: { $0.lowercased() == "index" }),
           parts.count > i + 1,
           parts.map({ $0.lowercased() }).contains("timetable") {
            schoolIdEnc = parts[i + 1]
            save()
        }
    }

    // MARK: - JavaScript

    /// يشغّل JavaScript داخل الصفحة ويعيد نصًّا (نرجع JSON.stringify دائمًا).
    func js(_ body: String) async throws -> String {
        try await withCheckedThrowingContinuation { c in
            webView.callAsyncJavaScript(body, arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let v): c.resume(returning: (v as? String) ?? "")
                case .failure(let e): c.resume(throwing: e)
                }
            }
        }
    }

    // MARK: - Timetable

    func syncToday() async {
        busy = true
        lastError = nil
        defer { busy = false }
        do {
            try await openTimetable()
            let now = Date()
            let day = try await getCal(now)
            lessons = day.vacation ? [] : day.rows.compactMap(Self.lesson)
            lessonsDate = now
            save()
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            note("خطأ: \(lastError ?? "")")
        }
    }

    /// حصة من جدول مدرستي الأسبوعي، للاستيراد إلى جدول المعلم.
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
            for d in days.sorted() {
                let base = Weekdays.date(of: d)
                var rows: [[String: Any]] = []
                for shift in [0, 7, -7] {
                    guard let date = Weekdays.calendar.date(byAdding: .day, value: shift, to: base) else { continue }
                    let r = try await getCal(date)
                    if !r.vacation { rows = r.rows; break }
                }
                var seen = Set<Int>()
                for row in rows {
                    // حصص الانتظار والتقديم كمعلم بديل ليست من الجدول الثابت.
                    if ["true", "1"].contains(Self.str(row, "IsAlternativeTeacher").lowercased()) { continue }
                    guard let slot = Int(Self.str(row, "SlotNumber")), !seen.contains(slot),
                          let a = Self.minutes(Self.str(row, "StartTime")),
                          let b = Self.minutes(Self.str(row, "EndTime")) else { continue }
                    seen.insert(slot)
                    out.append(WeekLesson(weekday: d, slot: slot, start: a, end: b,
                                          className: Self.str(row, "ClassRoomName").trimmingCharacters(in: .whitespaces),
                                          subject: Self.str(row, "SubjectName").trimmingCharacters(in: .whitespaces)))
                }
            }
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
        // رقم المدرسة المشفر: من رابط صفحة الجدول.
        if schoolIdEnc == nil {
            try await load(Self.base)
            let href = try await js("""
            const a = Array.from(document.querySelectorAll('a[href*="/TimeTable/Index/"]'))[0];
            return a ? a.getAttribute('href') : '';
            """)
            note("رابط الجدول: \(href)")
            if let last = href.split(separator: "/").last, href.contains("/TimeTable/Index/") {
                schoolIdEnc = String(last)
            }
        }
        guard let sid = schoolIdEnc else { throw MadrasatiError.noSchool }
        try await load(Self.base.appendingPathComponent("Teacher/TimeTable/Index/\(sid)"))
    }

    /// GetCal ليوم واحد: Date يحدد الأسبوع (من الأحد إلى السبت)، و index يوم الأسبوع فيه
    /// (٠ الأحد … ٦ السبت) كما في تبويبات الأيام في الصفحة (getdata(0..6)).
    /// الصفحة نفسها لا ترسل رمز الحماية مع هذا الطلب.
    private func getCal(_ date: Date) async throws -> (vacation: Bool, rows: [[String: Any]]) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "MM/dd/yyyy"
        let dateText = f.string(from: date) + " 08:00:00"
        let dayIndex = Weekdays.weekday(of: date)   // ٠ = الأحد
        let raw = try await js("""
        const sidEl = document.querySelector('#_hndSchoolId');
        const sid = sidEl ? sidEl.value : '';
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
              let text = outer["text"] as? String else { throw MadrasatiError.failed("رد غير متوقع من مدرستي.") }
        if let status = outer["status"] as? Int, status == 401 || status == 302 { throw MadrasatiError.notLoggedIn }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else {
            if text.contains("<html") { throw MadrasatiError.notLoggedIn }
            throw MadrasatiError.failed("رد الجدول ليس بالصيغة المتوقعة.")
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
                       // الصفحة تعرض «تم رصد الحضور» حين AttendStudentCount > 0.
                       hasAttendance: ["true", "1"].contains(str(d, "HasAttendance").lowercased())
                           || (Int(str(d, "AttendStudentCount")) ?? 0) > 0,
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
        guard let url = lectureURL(l) else { throw MadrasatiError.failed("حدّث حصص اليوم من مدرستي ثم افتح الحصة.") }
        try await load(url)
        await waitForRows()
        let raw = try await js("""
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
          hasForm: !!document.querySelector('form#SaveAttendStudents'),
          // زر «متأخر» موجود دائمًا لكن مدرستي تخفيه (display:none) حين لا تسمح به؛ نتبع ما تعرضه.
          hasLate: Array.from(document.querySelectorAll('input[name^="Attend["][value="34"]'))
                     .some(el => el.parentElement && el.parentElement.style.display !== 'none'),
          title: document.title
        });
        """)
        note("صفحة التحضير \(l.className) الحصة \(l.slot): \(raw)")
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else {
            throw MadrasatiError.failed("تعذّرت قراءة صفحة التحضير.")
        }
        let students = ((obj["students"] as? [[String: Any]]) ?? []).map {
            MStudent(index: ($0["index"] as? Int) ?? 0,
                     name: ($0["name"] as? String) ?? "",
                     studentId: ($0["id"] as? String) ?? "")
        }
        return PageInfo(students: students,
                        hasForm: (obj["hasForm"] as? Bool) ?? false,
                        hasLate: (obj["hasLate"] as? Bool) ?? false)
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
          el.click(); el.checked = true; el.dispatchEvent(new Event('change', {bubbles: true}));
        });
        for (const i of absent) {
          pick('input[name="Attend[' + i + ']"][value="12"]');
          // غائب بدون عذر (٢). يظهر هذا الاختيار في div.have-reason بعد اختيار غائب.
          pick('input[name="List[' + i + '].AttendStatusId"][value="2"]');
        }
        for (const i of late) {
          pick('input[name="Attend[' + i + ']"][value="34"]');
          // متأخر بدون عذر (٣)، وبعذر (٤). يظهر في div.delay-div بعد اختيار متأخر.
          pick('input[name="List[' + i + '].AttendStatusId"][value="3"]');
        }
        return JSON.stringify({absent: absent.length, late: late.length, missing: missing});
        """)
        note("تعبئة: \(raw)")
        return raw
    }

    /// يضغط زر «حفظ» الأصلي في الصفحة (بعد تأكيد المعلم في التطبيق).
    /// بعده تتحقق الصفحة من الأسباب، ثم إن وُجد غائب جديد تفتح نافذتها «تأكيد الرصد» (#absenceAlertModal)
    /// بأسماء الغائبين وزر «حفظ» ثانٍ (#btnConfirmAbsenceAlert) فنضغطه أيضًا، إلا إن طلبت سببًا للتعديل
    /// (#editReason أو #DirectorRecordReason) فيكتبه المعلم بنفسه في الصفحة.
    /// بعد النجاح تنتقل الصفحة إلى redirectUrl (صفحة الجدول)، والأخطاء تظهر في رسالة الصفحة (showMessage) لا في alert.
    func pressSave() async throws -> SaveState {
        let raw = try await js("""
        const b = document.querySelector('button[name="SendAttend"]');
        if (!b) return JSON.stringify({state: 'noButton'});
        b.scrollIntoView({block: 'center'});
        b.click();
        const m = document.querySelector('#absenceAlertModal');
        for (let i = 0; i < 20; i++) {
          await new Promise(r => setTimeout(r, 150));
          if (m && m.classList.contains('show')) break;
        }
        if (!(m && m.classList.contains('show'))) return JSON.stringify({state: 'pressed'});
        if (m.querySelector('#editReason') || m.querySelector('#DirectorRecordReason')) return JSON.stringify({state: 'needsReason'});
        const c = m.querySelector('#btnConfirmAbsenceAlert');
        if (!c) return JSON.stringify({state: 'needsReason'});
        c.click();
        return JSON.stringify({state: 'confirmed'});
        """)
        note("حفظ: \(raw)")
        if raw.contains("\"noButton\"") { return .noButton }
        if raw.contains("\"needsReason\"") { return .needsReason }
        // النجاح: تنتقل الصفحة من صفحة التحضير إلى صفحة الجدول.
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            if let p = webView.url?.path.lowercased(), !p.contains("attendstudents"), !p.contains("managelecture") {
                note("حُفظ التحضير: \(p)")
                return .saved
            }
        }
        return .unknown
    }

    enum SaveState { case noButton, saved, needsReason, unknown }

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

    /// صفحة إدارة الحصة في مدرستي (فيها اختيار الوحدة والدرس):
    /// /SchoolSchedule/Schedule/ManageLecture?SchoolId=&lectureId=&dateTicks=&subjectId=&classroomId=
    func prepURL(_ l: MLesson) -> URL? {
        var c = URLComponents(url: Self.base.appendingPathComponent("SchoolSchedule/Schedule/ManageLecture"),
                              resolvingAgainstBaseURL: false)
        c?.queryItems = [
            URLQueryItem(name: "SchoolId", value: l.schoolIdDec),
            URLQueryItem(name: "lectureId", value: String(l.slot)),
            URLQueryItem(name: "dateTicks", value: l.dateTicks),
            URLQueryItem(name: "subjectId", value: l.subjectId),
            URLQueryItem(name: "classroomId", value: l.classRoomId),
        ]
        return c?.url
    }

    func openPrep(_ l: MLesson) async throws {
        guard let url = prepURL(l) else { throw MadrasatiError.failed("رابط الحصة غير صالح.") }
        try await load(url)
        await inspectCurrentPage()
    }

    struct SmartPick {
        let ok: Bool
        let unit: String
        let lesson: String
        let index: Int
        let total: Int
        let reason: String
    }

    /// الاختيار الذكي: يقرأ قائمتي الوحدة والدرس من الصفحة المفتوحة (مع انتظار تحميل الدروس بعد
    /// اختيار كل وحدة)، ويرتّب الدروس كلها، ثم يختار درس الأسبوع حسب توزيع متساوٍ على أسابيع الفصل.
    /// لا يحفظ شيئًا؛ المعلم يراجع ويضغط «حفظ» في الصفحة.
    func smartSelect(week: Int, totalWeeks: Int) async throws -> SmartPick {
        let raw = try await js("""
        const week = \(week), totalWeeks = \(max(totalWeeks, 1));
        const wait = ms => new Promise(r => setTimeout(r, ms));
        const norm = s => (s || '').toLowerCase();
        function labelOf(el) {
          let t = '';
          if (el.id) { const l = document.querySelector('label[for="' + el.id + '"]'); if (l) t = l.innerText; }
          if (!t) { const p = el.closest('.form-group, .col, td, div'); const l = p && p.querySelector('label'); if (l) t = l.innerText; }
          return t || '';
        }
        const sels = Array.from(document.querySelectorAll('select')).map(s => ({el: s, key: norm(s.name + ' ' + s.id + ' ' + labelOf(s))}));
        const unit = sels.find(x => /unit|وحد/.test(x.key));
        const lesson = sels.find(x => x !== unit && /lesson|درس|dars/.test(x.key));
        if (!lesson) return JSON.stringify({ok: false, reason: 'لم أجد قائمة الدروس في الصفحة', selects: sels.map(x => x.key)});
        const real = s => Array.from(s.options).filter(o => o.value && o.value !== '0' && o.value !== '-1' && !/اختر|select|--/i.test(o.text));
        function setVal(s, v) {
          s.value = v;
          s.dispatchEvent(new Event('change', {bubbles: true}));
          if (window.jQuery) { try { window.jQuery(s).val(v).trigger('change'); } catch (e) {} }
        }
        async function lessonsNow(before) {
          for (let k = 0; k < 30; k++) {
            await wait(200);
            const o = real(lesson.el);
            if (o.length && lesson.el.innerHTML !== before) return o;
          }
          return real(lesson.el);
        }
        const plan = [];
        if (unit) {
          for (const u of real(unit.el)) {
            const before = lesson.el.innerHTML;
            setVal(unit.el, u.value);
            const o = await lessonsNow(before);
            plan.push({u: u.value, ut: u.text.trim(), ls: o.map(x => ({v: x.value, t: x.text.trim()}))});
          }
        } else {
          plan.push({u: null, ut: '', ls: real(lesson.el).map(x => ({v: x.value, t: x.text.trim()}))});
        }
        const flat = [];
        plan.forEach(p => p.ls.forEach(l => flat.push({u: p.u, ut: p.ut, v: l.v, t: l.t})));
        if (!flat.length) return JSON.stringify({ok: false, reason: 'قائمة الدروس فارغة', units: plan.length});
        const idx = Math.min(flat.length - 1, Math.max(0, Math.floor((week - 1) * flat.length / totalWeeks)));
        const pick = flat[idx];
        if (unit && pick.u !== null) {
          const before = lesson.el.innerHTML;
          setVal(unit.el, pick.u);
          await lessonsNow(before);
        }
        setVal(lesson.el, pick.v);
        lesson.el.scrollIntoView({block: 'center'});
        return JSON.stringify({ok: true, unit: pick.ut, lesson: pick.t, index: idx, total: flat.length});
        """)
        note("الاختيار الذكي: \(raw)")
        guard let o = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else {
            throw MadrasatiError.failed("تعذّرت قراءة نتيجة الاختيار.")
        }
        return SmartPick(ok: (o["ok"] as? Bool) ?? false,
                         unit: (o["unit"] as? String) ?? "",
                         lesson: (o["lesson"] as? String) ?? "",
                         index: (o["index"] as? Int) ?? 0,
                         total: (o["total"] as? Int) ?? 0,
                         reason: (o["reason"] as? String) ?? "")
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
