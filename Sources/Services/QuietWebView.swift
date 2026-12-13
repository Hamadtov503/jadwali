import UIKit
import WebKit

/// نافذة ويب باتجاه التطبيق (من اليمين لليسار).
/// قائمة iOS فوق النص المحدد («نسخ، لصق، اختيار») ظهرت حروفها معكوسة في نافذة مدرستي: iOS يبني القائمة
/// باتجاه النافذة التي فيها النص، ونافذة الويب كانت تُعامل من اليسار لليمين، فتُقلب القائمة وحروفها.
/// الحل من الأصل: النافذة وما فيها باتجاه التطبيق، فتظهر قائمة iOS نفسها صحيحة بلا بديل.
final class QuietWebView: WKWebView {
    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        Self.rightToLeft(self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        Self.rightToLeft(self)
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        Self.rightToLeft(self)
    }

    /// النافذة وكل ما بداخلها (ومنها عرض المحتوى الذي يملك قائمة النسخ واللصق)، مثل `AppDirection`:
    /// تُضبط فقط إن خالف اتجاهُها اتجاهَ التطبيق؛ فرض الاتجاه نفسه يقلب ما يرسمه iOS مرة ثانية.
    private static func rightToLeft(_ v: UIView) {
        let app = UIApplication.shared.userInterfaceLayoutDirection
        if v.effectiveUserInterfaceLayoutDirection != app {
            v.semanticContentAttribute = app == .rightToLeft ? .forceRightToLeft : .forceLeftToRight   // RTL-OK: فقط حين يخالف اتجاه التطبيق
        }
        v.subviews.forEach(rightToLeft)
    }

    /// للتحقق في «ردود مدرستي»: اتجاه التطبيق واتجاه النافذة الفعلي.
    var directionReport: String {
        let app = UIApplication.shared.userInterfaceLayoutDirection == .rightToLeft ? "RTL" : "LTR"
        let mine = effectiveUserInterfaceLayoutDirection == .rightToLeft ? "RTL" : "LTR"
        let langs = Locale.preferredLanguages.prefix(2).joined(separator: ",")
        return "الاتجاه: التطبيق \(app)، نافذة الويب \(mine)، اللغات \(langs)، iOS \(UIDevice.current.systemVersion)"
    }
}
