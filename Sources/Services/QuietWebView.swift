import UIKit
import WebKit

/// نافذة ويب (مدرستي وWE CAN) باتجاه التطبيق.
/// قائمة iOS فوق النص المحدد يصلحها `EditMenuFix` (ثبت على الجهاز أن اتجاه النافذة لا يغيّرها).
final class QuietWebView: WKWebView {
    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        Self.matchApp(self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        Self.matchApp(self)
    }

    /// مثل `AppDirection`: يُضبط الاتجاه فقط إن خالف اتجاه التطبيق.
    private static func matchApp(_ v: UIView) {
        let app = UIApplication.shared.userInterfaceLayoutDirection
        if v.effectiveUserInterfaceLayoutDirection != app {
            v.semanticContentAttribute = app == .rightToLeft ? .forceRightToLeft : .forceLeftToRight   // RTL-OK: فقط حين يخالف اتجاه التطبيق
        }
        v.subviews.forEach(matchApp)
    }

    /// للتحقق في «ردود مدرستي».
    var directionReport: String {
        func d(_ x: UIUserInterfaceLayoutDirection) -> String { x == .rightToLeft ? "RTL" : "LTR" }
        let app = d(UIApplication.shared.userInterfaceLayoutDirection)
        let mine = d(effectiveUserInterfaceLayoutDirection)
        let langs = Locale.preferredLanguages.prefix(2).joined(separator: ",")
        let sys = ((UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]) ?? []).prefix(2).joined(separator: ",")
        let kb = UITextInputMode.activeInputModes.first?.primaryLanguage ?? "-"
        return "الاتجاه: التطبيق \(app)، الويب \(mine)، لغات التطبيق \(langs)، النظام \(sys)، لوحة المفاتيح \(kb)، iOS \(UIDevice.current.systemVersion)"
    }
}
