import Foundation
import WebKit

/// كوكيز الجلسة بلا تاريخ انتهاء يمسحها iOS مع إغلاق التطبيق، فيُطلب الدخول من جديد. بعد الدخول نعطي كوكيز
/// مدرستي وحدها أسبوعًا (في مخزن WebKit نفسه، بلا نسخة خارجه). مدرستي تبقى صاحبة القرار: إن أنهت الجلسة من
/// خادمها لزم الدخول. كوكيز مايكروسوفت لا تُمس: بقاؤها من «البقاء مسجلًا للدخول» في صفحتها.
@MainActor
enum SessionKeeper {
    static let days = 7.0

    /// يعيد وصفًا للتشخيص (أسماء وأعداد، بلا أي قيمة).
    @discardableResult
    static func keep(_ store: WKHTTPCookieStore, host: String) async -> String {
        let all = await store.allCookies()
        var kept = 0, skipped = 0
        for c in all where matches(c.domain, host) && c.isSessionOnly {
            var p = c.properties ?? [:]
            p[.discard] = nil
            p[.maximumAge] = nil
            p[.expires] = Date().addingTimeInterval(days * 86400)
            // لا نُضعف حماية الكوكي: إن لم تُنسخ خصائصه كاملة يُترك كما هو.
            guard let n = HTTPCookie(properties: p), !n.isSessionOnly, n.isHTTPOnly == c.isHTTPOnly,
                  n.isSecure == c.isSecure, n.sameSitePolicy == c.sameSitePolicy else { skipped += 1; continue }
            await store.setCookie(n)
            kept += 1
        }
        let microsoft = all.contains { $0.name == "ESTSAUTHPERSISTENT" && !$0.isSessionOnly }
        return "حفظ الجلسة: \(kept) لأسبوع، \(skipped) لم تُحفظ، مايكروسوفت \(microsoft ? "باقٍ" : "مؤقت")"
    }

    /// صفحة «مدرستك غير مفعلة»: كوكي الدخول باقٍ لكن خادم مدرستي أنهى الجلسة (تظهر بدل لوحة الحساب، وفيها رابط
    /// الخروج فتبدو داخل الحساب).
    static func isBroken(_ url: URL?) -> Bool {
        url?.path.lowercased().contains("/errors/modulenotadded") == true
    }

    /// يمسح كوكيز مدرستي وحدها، فتظهر صفحة الدخول بدل صفحة الخطأ.
    static func drop(_ store: WKHTTPCookieStore, host: String) async {
        for c in await store.allCookies() where matches(c.domain, host) { await store.deleteCookie(c) }
    }

    private static func matches(_ domain: String, _ host: String) -> Bool {
        let d = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        return host == d || host.hasSuffix("." + d)
    }
}
