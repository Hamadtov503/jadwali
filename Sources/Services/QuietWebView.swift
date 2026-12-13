import UIKit
import WebKit

/// نافذة ويب (مدرستي وWE CAN).
/// قائمة iOS فوق النص المحدد («قص، نسخ، لصق») تظهر معكوسة في نافذة الويب على بعض الأجهزة.
/// لا يمكن رؤية السبب إلا على الجهاز، فاتجاه النافذة قابل للتجربة من «ردود مدرستي» (`Direction`)،
/// ويُحفظ المختار ويُطبّق على النافذتين فورًا.
final class QuietWebView: WKWebView {
    enum Direction: Int, CaseIterable {
        case auto = 0, rightAll = 1, left = 2, leftAll = 3

        var title: String {
            switch self {
            case .auto: return "١"
            case .rightAll: return "٢"
            case .left: return "٣"
            case .leftAll: return "٤"
            }
        }

        static var current: Direction {
            get { Direction(rawValue: UserDefaults.standard.integer(forKey: "webDirection")) ?? .auto }
            set {
                UserDefaults.standard.set(newValue.rawValue, forKey: "webDirection")
                all.allObjects.forEach { $0.applyDirection() }
            }
        }
    }

    private static let all = NSHashTable<QuietWebView>.weakObjects()
    /// الحاويات التي فرضنا اتجاهها (لإرجاعها).
    private let forced = NSHashTable<UIView>.weakObjects()

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        Self.all.add(self)
        applyDirection()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyDirection()
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        applyDirection()
    }

    func applyDirection() {
        let mode = Direction.current
        let app = UIApplication.shared.userInterfaceLayoutDirection
        func walk(_ v: UIView) {
            switch mode {
            case .auto:
                // مثل `AppDirection`: فقط إن خالف اتجاهُها اتجاهَ التطبيق.
                if v.semanticContentAttribute == .forceLeftToRight || v.semanticContentAttribute == .forceRightToLeft {   // RTL-OK: يعيد الاتجاه الطبيعي
                    v.semanticContentAttribute = .unspecified   // RTL-OK: يعيد الاتجاه الطبيعي
                }
                if v.effectiveUserInterfaceLayoutDirection != app {
                    v.semanticContentAttribute = app == .rightToLeft ? .forceRightToLeft : .forceLeftToRight   // RTL-OK: فقط حين يخالف اتجاه التطبيق
                }
            case .rightAll:
                v.semanticContentAttribute = .forceRightToLeft   // RTL-OK: تجربة اتجاه نافذة الويب
            case .left, .leftAll:
                v.semanticContentAttribute = .forceLeftToRight   // RTL-OK: تجربة اتجاه نافذة الويب
            }
            v.subviews.forEach(walk)
        }
        walk(self)
        // ٢ و٤: الحاويات فوق النافذة أيضًا (حتى نافذة التطبيق). ما غيّرناه منها يعود كما كان في ١ و٣.
        for s in forced.allObjects { s.semanticContentAttribute = .unspecified }   // RTL-OK: يعيد الاتجاه الطبيعي
        forced.removeAllObjects()
        guard mode == .rightAll || mode == .leftAll else { return }
        var p = superview
        while let s = p, !(s is UIWindow) {
            if s.semanticContentAttribute == .unspecified { forced.add(s) }   // RTL-OK: يحفظ ما سيُغيَّر
            s.semanticContentAttribute = mode == .rightAll ? .forceRightToLeft : .forceLeftToRight   // RTL-OK: تجربة اتجاه نافذة الويب
            p = s.superview
        }
    }

    /// للتحقق في «ردود مدرستي»: اتجاه التطبيق واتجاه النافذة الفعلي.
    var directionReport: String {
        func d(_ x: UIUserInterfaceLayoutDirection) -> String { x == .rightToLeft ? "RTL" : "LTR" }
        let app = d(UIApplication.shared.userInterfaceLayoutDirection)
        let mine = d(effectiveUserInterfaceLayoutDirection)
        let trait = traitCollection.layoutDirection == .rightToLeft ? "RTL" : "LTR"
        let win = window.map { d($0.effectiveUserInterfaceLayoutDirection) } ?? "-"
        let langs = Locale.preferredLanguages.prefix(2).joined(separator: ",")
        let sys = ((UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]) ?? []).prefix(2).joined(separator: ",")
        let kb = UITextInputMode.activeInputModes.first?.primaryLanguage ?? "-"
        return "الاتجاه (\(Direction.current.title)): التطبيق \(app)، الويب \(mine)، السمة \(trait)، النافذة \(win)، لغات التطبيق \(langs)، النظام \(sys)، لوحة المفاتيح \(kb)، iOS \(UIDevice.current.systemVersion)"
    }
}
