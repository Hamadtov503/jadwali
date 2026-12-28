// اختبار على macOS (في البناء): PageLoader مع خادم محلي، واختيار «حضوري» على نموذج يشبه صفحة مدرستي.
import AppKit
import WebKit

enum MadrasatiError: Error { case timeout, failed(String) }

final class Delegate: NSObject, WKNavigationDelegate {
    var loader: PageLoader!
    func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { Task { @MainActor in loader.started(n) } }
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { Task { @MainActor in loader.committed(n) } }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { Task { @MainActor in loader.finished(n) } }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { Task { @MainActor in loader.failed(n, e) } }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { Task { @MainActor in loader.failed(n, e) } }
}

func swiftString(_ name: String) -> String {
    let src = try! String(contentsOfFile: "Sources/Services/Madrasati.swift", encoding: .utf8)
    let a = src.range(of: "static let \(name) = \"\"\"\n")!
    let b = src.range(of: "\n    \"\"\"", range: a.upperBound..<src.endIndex)!
    return src[a.upperBound..<b.lowerBound].replacingOccurrences(of: "\\\\", with: "\\")
}

@MainActor func run() async throws {
    let base = "http://127.0.0.1:8765"
    let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
    let d = Delegate()
    var early = true
    d.loader = PageLoader(web) { _ in early }
    web.navigationDelegate = d
    func js(_ s: String) async throws -> String { (try await web.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) as? String) ?? "" }
    func open(_ p: String) async throws -> Double {
        let t = Date()
        try await d.loader.load(timeout: 15) { _ = $0.load(URLRequest(url: URL(string: base + p)!)) }
        return Date().timeIntervalSince(t)
    }
    func check(_ ok: Bool, _ what: String) { print(ok ? "✓" : "✗", what); if !ok { exit(1) } }

    // أول تشغيل لـ WebKit على جهاز البناء بطيء جدًا (١٥ ث)؛ لا يُحسب من القياس.
    try await d.loader.load(timeout: 90) { _ = $0.load(URLRequest(url: URL(string: base + "/slow?0")!)) }
    early = false
    let full = try await open("/slow?1")
    early = true
    let fast = try await open("/slow?2")
    check(full > 2.5 && fast < 1.5, "لا ينتظر الصور: \(String(format: "%.1f", full)) ث ← \(String(format: "%.1f", fast)) ث")
    // انتقال جديد والصفحة السابقة ما زالت تحمّل صورها: إلغاؤها لا يُفشل الجديد.
    for i in 0..<8 {
        _ = try await open("/slow?a\(i)")
        let title = try await js("return document.title")
        check(title == "/slow?a\(i)", "انتقال متتالٍ \(i): \(title)")
    }
    _ = try await open("/jump")
    try await Task.sleep(nanoseconds: 1_000_000_000)
    check(web.url?.path == "/slow", "صفحة تحوّل نفسها")
    try await d.loader.load(timeout: 15) { w in
        w.evaluateJavaScript("var f=document.createElement('form');f.method='post';f.action='/form';document.body.appendChild(f);f.submit();")
    }
    check(web.url?.path == "/form" && d.loader.readyAt != nil, "إرسال نموذج")

    let pick = swiftString("lessonModeJS") + "\n" + swiftString("pickInPersonJS")
    let forms = [
        ("أزرار", "<label><input type=radio name=LessonType value=1 checked>متزامن</label><label><input type=radio name=LessonType value=2>غير متزامن</label>", "school"),
        ("أزرار بعنوان حضوري", "<input id=b type=radio name=LessonType value=2 checked><label for=b>عن بعد</label><input id=a type=radio name=LessonType value=3><label for=a>حضوري</label>", "school"),
        ("قائمة", "<select name=LessonType><option value=1 selected>تيمز<option value=2>حضوري</select>", "school"),
        ("بلا خيار", "<p>x</p>", "none"),
    ]
    for (name, html, want) in forms {
        _ = try await js("document.body.innerHTML = `<form id=LessonForm>\(html)</form>`; return ''")
        let before = try await js(swiftString("lessonModeJS") + "\nreturn mode()")
        let after = try await js(pick)
        check(after.hasPrefix(want) && before == (want == "none" ? "none" : "remote"), "\(name): \(before) ← \(after)")
    }
    // جلسة بلا تاريخ انتهاء تصير أسبوعًا بالقيمة والحماية نفسيهما، وكوكيز المواقع الأخرى لا تُمس.
    let store = web.configuration.websiteDataStore.httpCookieStore
    await store.setCookie(HTTPCookie(properties: [.name: "other", .value: "x", .domain: "login.example.com", .path: "/"])!)
    _ = try await open("/login")
    print(await SessionKeeper.keep(store, host: "127.0.0.1"))
    let jar = await store.allCookies()
    for (name, value, httpOnly) in [("sid", "v1", true), ("plain", "v2", false)] {
        let c = jar.filter { $0.name == name }
        let left = (c.first?.expiresDate?.timeIntervalSinceNow ?? 0) / 86400
        check(c.count == 1 && c[0].value == value && c[0].isHTTPOnly == httpOnly && left > 6.9 && left < 7.1,
              "جلسة \(name): \(String(format: "%.1f", left)) يوم، HttpOnly \(c.first?.isHTTPOnly == true)")
    }
    check(jar.first { $0.name == "other" }?.isSessionOnly == true, "كوكي موقع آخر كما هو")
    // «مدرستك غير مفعلة» = جلسة منتهية: تُمسح كوكيز مدرستي وحدها.
    for (p, want) in [("/Errors/ModuleNotAdded", true), ("/errors/modulenotadded", true), ("/Dashboards/Schools", false), ("/Teacher/TimeTable/Index/1", false)] {
        check(SessionKeeper.isBroken(URL(string: base + p)) == want, "جلسة منتهية؟ \(p): \(want)")
    }
    await SessionKeeper.drop(store, host: "127.0.0.1")
    let rest = await store.allCookies().map(\.name)
    check(!rest.contains("sid") && !rest.contains("plain") && rest.contains("other"), "مسح جلسة مدرستي وحدها: \(rest)")
    // قائمة الإثراءات: مؤشر تحميل ثم النتيجة، أو بنك فارغ فعلًا.
    let button = "<a class=selectActivity onclick=\"addActivityToLesson('A1')\">x</a>"
    for (name, result, want) in [("إثراء بعد مؤشر تحميل", button, "\"ok\":true"), ("بنك فارغ", "لا توجد نتائج", "لا يوجد إثراء")] {
        _ = try await js("""
        document.body.innerHTML = '<div id=divSearchActivitesResultId></div>';
        window.jQuery = {active: 0}; window.listOfActivities = [];
        window.addActivityToLesson = id => listOfActivities.push({id});
        window.loadActivities = () => { const d = document.querySelector('#divSearchActivitesResultId');
          jQuery.active = 1; d.innerHTML = 'جاري التحميل';
          setTimeout(() => { d.innerHTML = `\(result)`; jQuery.active = 0; }, 2500); };
        return '';
        """)
        let r = try await js(swiftString("enrichmentJS"))
        check(r.contains(want), "\(name): \(r)")
    }
    // دور المعلم: لا تظهر رسالة «بدور وليّ الأمر» والحساب بدور المعلم أصلًا، ولا قبل ظهور رابط متأخر.
    let toTeacher = "<a href=/X/ChangeUserTypeToTeacherFromParent/"
    for (name, now, later, want) in [
        ("بدور المعلم أصلًا", "<a href=/X/ChangeUserTypeToParentFromTeacher/S1>x</a>", "", "teacher"),
        ("مدرسة المعلم من بين مدرستين", toTeacher + "S2>x</a>" + toTeacher + "S1>x</a>", "", "/X/ChangeUserTypeToTeacherFromParent/S1"),
        ("رابط متأخر ١٢ ث", "", toTeacher + "S1>x</a>", "/X/ChangeUserTypeToTeacherFromParent/S1"),
    ] {
        _ = try await js("document.body.innerHTML = `\(now)`; if (`\(later)`) setTimeout(() => { document.body.innerHTML = `\(later)`; }, 12000); return ''")
        let r = try await js("const sid = 'S1';\n" + swiftString("teacherLinkJS"))
        check(r == want, "\(name): \(r)")
    }
    // نموذج ثم انتقال فوري: اكتمال صفحة النموذج القديمة لا يُحسب للجديدة.
    try await d.loader.load(timeout: 15) { $0.evaluateJavaScript("var f=document.createElement('form');f.method='post';f.action='/form';document.body.appendChild(f);f.submit();") }
    _ = try await js("setTimeout(() => document.querySelector('img').remove(), 0); return ''")
    _ = try await open("/slow?z")
    let last = try await js("return document.title")
    check(last == "/slow?z", "انتقال بعد نموذج لم يكتمل")
    do { try await d.loader.load(timeout: 5) { _ = $0.load(URLRequest(url: URL(string: "http://127.0.0.1:8799/")!)) }; check(false, "خطأ الاتصال: \(web.url?.absoluteString ?? "nil")") }
    catch { check(true, "خطأ الاتصال يظهر") }
}

NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in
    do { try await run(); print("كل الاختبارات نجحت"); exit(0) } catch { print("✗", error); exit(1) }
}
NSApplication.shared.run()
