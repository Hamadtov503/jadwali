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

    /// يحفظ اللغة. اتجاه الإنجليزية يضبطه `AppDirection` داخل التطبيق.
    static func set(_ l: AppLanguage) {
        UserDefaults.standard.set(l.rawValue, forKey: key)
        applySystemLanguage()
    }

    /// iOS يشغّل التطبيق بالعربية دائمًا (السعودية، أرقام عربية)، والتطبيق نفسه لغته العربية وحدها
    /// (`CFBundleLocalizations: [ar]`). ثبت على الجهاز: إضافة الإنجليزية للتطبيق جعلت iOS يختار لغة الجهاز
    /// (الإنجليزية) فانقلبت أجزاء iOS (شريط العنوان) وتبدلت أماكن الخيارات. الإنجليزية اختيار داخل التطبيق فقط.
    static func applySystemLanguage() {
        let d = UserDefaults.standard
        let locale = "ar_SA@numbers=arab"
        let langs = ["ar-SA"]
        if d.string(forKey: "AppleLocale") != locale { d.set(locale, forKey: "AppleLocale") }
        if d.stringArray(forKey: "AppleLanguages")?.first != langs[0] { d.set(langs, forKey: "AppleLanguages") }
    }
}

/// النص بلغة التطبيق: العربية أو ترجمتها الإنجليزية.
func tr(_ ar: String, _ en: String) -> String {
    Lang.en ? en : ar
}
