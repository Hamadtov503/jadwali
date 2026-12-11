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
    let schoolIdDec: String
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
        if !isOnSchoolSite { throw MadrasatiError.notLoggedIn }
    }

    private func parkIfNeeded() {
        if webView.window == nil { parkOffscreen() }
    }

    /// الصفحة الحالية من مدرستي نفسها، وليست صفحة الدخول.
    var isOnSchoolSite: Bool {
        guard let u = webView.url, u.host == Self.base.host else { return false }
        let p = u.path.lowercased()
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
            // ١) رقم المدرسة المشفر: من رابط صفحة الجدول.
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

            // ٢) صفحة الجدول: منها #_hndSchoolId ورمز الحماية.
            try await load(Self.base.appendingPathComponent("Teacher/TimeTable/Index/\(sid)"))

            // ٣) GetCal لليوم.
            let now = Date()
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = Calendar(identifier: .gregorian)
            f.dateFormat = "MM/dd/yyyy"
            let dateText = f.string(from: now) + " 08:00:00"
            let dayIndex = Weekdays.weekday(of: now)   // ٠ = الأحد
            let raw = try await js("""
            const sidEl = document.querySelector('#_hndSchoolId');
            const sid = sidEl ? sidEl.value : '';
            const body = new URLSearchParams();
            body.append('Date', \(jsString(dateText)));
            body.append('index', '\(dayIndex)');
            body.append('SchoolId', sid);
            const tok = document.querySelector('input[name=__RequestVerificationToken]');
            if (tok) body.append('__RequestVerificationToken', tok.value);
            const r = await fetch('/Teacher/TimeTable/GetCal', {
              method: 'POST', credentials: 'include',
              headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest'},
              body: body.toString()
            });
            return JSON.stringify({status: r.status, sid: sid, text: await r.text()});
            """)
            note("GetCal (\(dateText), index \(dayIndex)): \(raw)")
            let parsed = try parseGetCal(raw)
            lessons = parsed
            lessonsDate = now
            save()
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            note("خطأ: \(lastError ?? "")")
        }
    }

    private func parseGetCal(_ raw: String) throws -> [MLesson] {
        guard let outer = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let text = outer["text"] as? String else { throw MadrasatiError.failed("رد غير متوقع من مدرستي.") }
        if let status = outer["status"] as? Int, status == 401 || status == 302 { throw MadrasatiError.notLoggedIn }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else {
            if text.contains("<html") { throw MadrasatiError.notLoggedIn }
            throw MadrasatiError.failed("رد الجدول ليس بالصيغة المتوقعة.")
        }
        if let vacation = Self.find("IsVacation", in: obj) as? Bool, vacation { return [] }
        guard let list = Self.find("TimeTable", in: obj) as? [[String: Any]] else { return [] }
        func str(_ d: [String: Any], _ k: String) -> String {
            guard let v = d.first(where: { $0.key.lowercased() == k.lowercased() })?.value else { return "" }
            if let s = v as? String { return s }
            if let n = v as? NSNumber { return n.stringValue }
            return "\(v)"
        }
        return list.compactMap { d in
            guard let slot = Int(str(d, "SlotNumber")) else { return nil }
            return MLesson(slot: slot,
                           className: str(d, "ClassRoomName"),
                           classRoomId: str(d, "ClassRoomId"),
                           subjectId: str(d, "SubjectId"),
                           start: Self.clock(str(d, "StartTime")),
                           end: Self.clock(str(d, "EndTime")),
                           dateTicks: str(d, "DateTicks"),
                           hasAttendance: ["true", "1"].contains(str(d, "HasAttendance").lowercased()),
                           schoolIdDec: str(d, "SchoolIdDec"))
        }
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

    /// «07:45» من «07:45:00» أو ما يشبهها.
    private static func clock(_ s: String) -> String {
        if let r = s.range(of: #"\d{1,2}:\d{2}"#, options: .regularExpression) { return String(s[r]) }
        return s
    }

    // MARK: - Attendance page

    func lectureURL(_ l: MLesson) -> URL? {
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

    struct PageInfo {
        let students: [MStudent]
        let hasForm: Bool
        let hasLate: Bool
    }

    /// يفتح صفحة التحضير الأصلية ويقرأ الطلاب منها.
    func openLecture(_ l: MLesson) async throws -> PageInfo {
        guard let url = lectureURL(l) else { throw MadrasatiError.failed("رابط الحصة غير صالح.") }
        try await load(url)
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
          hasLate: !!document.querySelector('input[name^="Attend["][value="34"]'),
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
        }
        return JSON.stringify({absent: absent.length, late: late.length, missing: missing});
        """)
        note("تعبئة: \(raw)")
        return raw
    }

    /// يضغط زر «حفظ» الأصلي في الصفحة.
    func pressSave() async throws -> Bool {
        let raw = try await js("""
        const b = document.querySelector('button[name="SendAttend"]');
        if (!b) return JSON.stringify({ok: false});
        b.scrollIntoView({block: 'center'});
        b.click();
        return JSON.stringify({ok: true});
        """)
        note("حفظ: \(raw)")
        return raw.contains("\"ok\":true")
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
