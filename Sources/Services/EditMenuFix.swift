import UIKit

/// قائمة iOS فوق النص المحدد («قص، نسخ، لصق…») تظهر حروفها معكوسة (كالمرآة) في iOS 16 حين تكون لغة
/// الجهاز إنجليزية والتطبيق بالعربية. ثبت على الجهاز أن اتجاه نافذة الويب لا يغيّرها: iOS يرسم القائمة
/// في طبقة خاصة به. الحل: عند ظهور القائمة نبحث فيها عن كل نص أو أيقونة تظهر على الشاشة معكوسة
/// ونقلبها مرة ثانية فتُقرأ صحيحة. القائمة نفسها تبقى قائمة iOS (بلا بديل ولا منع).
@MainActor
final class EditMenuFix: NSObject {
    private static let shared = EditMenuFix()
    private static var timer: Timer?
    private static var logged = Set<ObjectIdentifier>()
    /// ثبت في هذا الجهاز أن iOS يرسم القائمة معكوسة.
    private static var deviceMirrors = false
    /// للتحقق في «ردود مدرستي»: آخر ما وُجد في القائمة.
    static var onReport: ((String) -> Void)?

    static func start() {
        guard timer == nil else { return }
        // فحص خفيف: أعلى مستويات النوافذ فقط حتى نجد القائمة.
        let t = Timer(timeInterval: 0.08, target: shared, selector: #selector(EditMenuFix.tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func tick() { Self.scan() }

    private static func isMenu(_ v: UIView) -> Bool {
        let n = NSStringFromClass(type(of: v))
        return n.contains("EditMenu") || n.contains("CalloutBar")
    }

    private static func scan() {
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for w in ws.windows where !w.isHidden {
                find(in: w, depth: 0)
            }
        }
    }

    private static func find(in v: UIView, depth: Int) {
        if isMenu(v) {
            fix(menu: v)
            return
        }
        guard depth < 7 else { return }
        for s in v.subviews where !s.isHidden { find(in: s, depth: depth + 1) }
    }

    /// يظهر على الشاشة معكوسًا إن كان اتجاه محوره الأفقي في النافذة من اليمين لليسار.
    private static func mirrored(_ v: UIView) -> Bool {
        let a = v.convert(CGPoint(x: 0, y: 0), to: nil)
        let b = v.convert(CGPoint(x: 10, y: 0), to: nil)
        return b.x < a.x
    }

    private static func fix(menu: UIView) {
        var found: [String] = []
        var secure: [UIView] = []
        func walk(_ v: UIView) {
            // «لصق» في iOS 16 زر لصق آمن يُرسم من خارج التطبيق (لا نص فيه نقلبه): يُجمع ويُقلب كله أدناه.
            let name = NSStringFromClass(type(of: v))
            if name.contains("Paste") || name.contains("Slot") || name.contains("Remote") {
                secure.append(v)
                found.append(name)
                return
            }
            if v is UILabel || v is UIImageView {
                let was = mirrored(v)
                if was {
                    v.transform = v.transform.scaledBy(x: -1, y: 1)
                    deviceMirrors = true
                }
                let text = (v as? UILabel)?.text ?? "🖼"
                found.append("\(text)\(was ? "↔︎" : "")")
                return
            }
            v.subviews.forEach(walk)
        }
        walk(menu)
        // فقط في جهاز ثبت فيه انعكاس القائمة (وُجدت فيه كلمات معكوسة)، ومرة واحدة لكل زر.
        if deviceMirrors {
            for v in secure where v.transform.a > 0 {
                v.transform = v.transform.scaledBy(x: -1, y: 1)
            }
        }
        let id = ObjectIdentifier(menu)
        if !logged.contains(id), !found.isEmpty {
            logged.insert(id)
            var chain: [String] = []
            var p: UIView? = menu
            while let x = p {
                let t = x.transform
                chain.append(NSStringFromClass(type(of: x)) + (t.a < 0 ? "(-1)" : "") + (x.layer.transform.m11 < 0 ? "(L-1)" : ""))
                p = x.superview
            }
            onReport?("قائمة النص: " + found.joined(separator: " | ") + "\n" + chain.joined(separator: " ← "))
        }
    }
}
