import UIKit
import WebKit

/// نافذة ويب بلا قائمة «نسخ / لصق / اختيار» التي يرسمها iOS فوق النص المحدد: تظهر حروفها معكوسة
/// في التطبيق (مثل نافذة المشاركة). الكتابة واقتراحات كلمات المرور في شريط لوحة المفاتيح تبقى كما هي.
final class QuietWebView: WKWebView {
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        false
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        for id: UIMenu.Identifier in [.standardEdit, .lookup, .share, .replace, .format, .textStyle, .spelling, .speech] { // RTL-OK: يحذف قائمة iOS ولا يعرضها
            builder.remove(menu: id)
        }
    }
}
