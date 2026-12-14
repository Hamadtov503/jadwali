import Foundation
import UIKit

/// لغة التطبيق: العربية (الأصل) أو الإنجليزية. تُختار في صفحة الترحيب وفي «الملف الشخصي».
enum AppLanguage: String, CaseIterable {
    case ar, en

    var title: String { self == .ar ? "العربية" : "English" }
}

enum Lang {
    static let key = "appLanguage"

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .ar
    }

    static var en: Bool { current == .en }

    /// اتجاه الكتابة للغة المختارة.
    static var direction: UIUserInterfaceLayoutDirection { en ? .leftToRight : .rightToLeft }

    /// يحفظ اللغة ويطلب من iOS تشغيل التطبيق بها (يسري اتجاه iOS من التشغيل التالي؛
    /// حتى ذلك يضبط `AppDirection` اتجاه الشاشات).
    static func set(_ l: AppLanguage) {
        UserDefaults.standard.set(l.rawValue, forKey: key)
        applySystemLanguage()
    }

    /// iOS يشغّل التطبيق بلغته: العربية (السعودية، أرقام عربية) أو الإنجليزية.
    static func applySystemLanguage() {
        let d = UserDefaults.standard
        let locale = en ? "en_SA" : "ar_SA@numbers=arab"
        let langs = en ? ["en"] : ["ar-SA"]
        if d.string(forKey: "AppleLocale") != locale { d.set(locale, forKey: "AppleLocale") }
        if d.stringArray(forKey: "AppleLanguages")?.first != langs[0] { d.set(langs, forKey: "AppleLanguages") }
    }
}

/// النص بلغة التطبيق: العربية أو ترجمتها الإنجليزية.
func tr(_ ar: String, _ en: String) -> String {
    Lang.en ? en : ar
}
