import Foundation

enum Fmt {
    static var locale: Locale { Locale(identifier: Lang.en ? "en_SA" : "ar_SA") }

    /// يحوّل الأرقام إلى أرقام عربية (٠١٢٣٤٥٦٧٨٩)، وفي الإنجليزية تبقى كما هي.
    static func ar(_ s: String) -> String {
        if Lang.en { return s }
        return String(s.map { c -> Character in
            if let d = c.wholeNumberValue, c.isASCII {
                return Character(UnicodeScalar(0x0660 + d)!)
            }
            return c
        })
    }

    static func n(_ v: Int) -> String { ar(String(v)) }

    /// ٧:٣٠ ص
    static func time(_ m: Int) -> String {
        short(m) + " " + (m / 60 < 12 ? tr("ص", "AM") : tr("م", "PM"))
    }

    /// ٧:٣٠
    static func short(_ m: Int) -> String {
        let h = m / 60, mm = m % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        return ar("\(h12):" + String(format: "%02d", mm))
    }

    /// ٧:٠٠ - ٧:٤٥ (البداية على اليمين دائمًا، وفي الإنجليزية على اليسار)
    static func range(_ a: Int, _ b: Int) -> String {
        (Lang.en ? "\u{2066}" : "\u{2067}") + "\(short(a)) - \(short(b))\u{2069}"
    }

    static func duration(_ d: Int) -> String {
        if d < 60 { return tr("\(n(d)) د", "\(n(d)) min") }
        let h = d / 60, m = d % 60
        if m > 0 { return tr("\(n(h)) س \(n(m)) د", "\(n(h)) h \(n(m)) min") }
        switch h {
        case 1: return tr("ساعة", "1 hour")
        case 2: return tr("ساعتان", "2 hours")
        default: return tr("\(n(h)) ساعات", "\(n(h)) hours")
        }
    }

    static func dayNumber(_ date: Date) -> String {
        n(Weekdays.calendar.component(.day, from: date))
    }

    private static var longDate: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: Lang.en ? "en_US" : "ar_SA@calendar=gregorian;numbers=latn")
        f.calendar = Weekdays.calendar
        f.dateFormat = Lang.en ? "EEEE, MMMM d" : "EEEE، d MMMM"
        return f
    }

    static func today(_ date: Date = Date()) -> String {
        ar(longDate.string(from: date))
    }
}

import SwiftUI

extension Binding where Value == String {
    /// يحوّل الأرقام الإنجليزية المكتوبة إلى أرقام عربية أثناء الكتابة.
    var arabicDigits: Binding<String> {
        Binding(get: { wrappedValue }, set: { wrappedValue = Fmt.ar($0) })
    }
}
