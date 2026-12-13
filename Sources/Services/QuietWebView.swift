import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

/// حالة الكتابة والتحديد في الصفحة: تظهر بها أزرار «نسخ / قص / لصق / تحديد الكل» التي يرسمها التطبيق.
final class WebEditState: ObservableObject {
    @Published var editable = false
    @Published var selected = false
    @Published var isPassword = false
    var visible: Bool { editable || selected }
}

/// نافذة ويب بقائمة نسخ ولصق من التطبيق بدل قائمة iOS: قائمة iOS فوق النص المحدد تظهر حروفها معكوسة في
/// التطبيق (مثل نافذة المشاركة)، فنخفيها ونعرض `WebEditBar` بحروف صحيحة. شريط كلمات المرور في لوحة المفاتيح يبقى.
final class QuietWebView: WKWebView {
    let edit = WebEditState()

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        let proxy = EditMessageProxy()
        configuration.userContentController.add(proxy, name: "jadwaliEdit")
        configuration.userContentController.addUserScript(WKUserScript(source: Self.watchScript,
                                                                       injectionTime: .atDocumentEnd,
                                                                       forMainFrameOnly: true))
        super.init(frame: frame, configuration: configuration)
        proxy.target = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        false
    }

    fileprivate func receive(_ body: Any) {
        guard let d = body as? [String: Any] else { return }
        let editable = (d["editable"] as? Bool) ?? false
        let selected = (d["selected"] as? Bool) ?? false
        let password = (d["password"] as? Bool) ?? false
        if edit.editable != editable { edit.editable = editable }
        if edit.selected != selected { edit.selected = selected }
        if edit.isPassword != password { edit.isPassword = password }
    }

    // MARK: - الأوامر

    /// النص المحدد: من الحقل المركّز (selectionStart/End) أو من تحديد الصفحة.
    private static let selectedJS = """
    const a = document.activeElement;
    let t = '';
    try { if (a && a.value != null && a.selectionStart != null) t = a.value.substring(a.selectionStart, a.selectionEnd); } catch (e) {}
    if (!t) t = String(window.getSelection() || '');
    """

    func copySelection(cut: Bool = false) {
        guard !edit.isPassword else { return }
        evaluateJavaScript("(function(){ \(Self.selectedJS) \(cut ? "if (t) document.execCommand('delete');" : "") return t; })()") { result, _ in
            if let s = result as? String, !s.isEmpty { UIPasteboard.general.string = s }
        }
    }

    func paste(_ text: String) {
        let data = (try? JSONSerialization.data(withJSONObject: [text])) ?? Data("[\"\"]".utf8)
        let arr = String(data: data, encoding: .utf8) ?? "[\"\"]"
        evaluateJavaScript("""
        (function(){
          const text = \(arr)[0];
          if (document.execCommand('insertText', false, text)) return;
          const a = document.activeElement;
          if (!a || a.value == null) return;
          let s = a.value.length, e = s;
          try { s = a.selectionStart; e = a.selectionEnd; } catch (x) {}
          const proto = a.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
          Object.getOwnPropertyDescriptor(proto, 'value').set.call(a, a.value.slice(0, s) + text + a.value.slice(e));
          a.dispatchEvent(new Event('input', {bubbles: true}));
        })()
        """)
    }

    func selectAll() {
        evaluateJavaScript("(function(){ const a = document.activeElement; if (a && a.select) a.select(); else document.execCommand('selectAll'); })()")
    }

    /// يرسل حالة التحديد والكتابة كلما تغيّرت.
    private static let watchScript = """
    (function(){
      const post = () => {
        const a = document.activeElement;
        const editable = !!a && (a.isContentEditable || a.tagName === 'TEXTAREA' ||
          (a.tagName === 'INPUT' && !/^(button|submit|checkbox|radio|file|image|reset|hidden|range|color)$/i.test(a.type || '')));
        let t = '';
        try { if (editable && a.value != null && a.selectionStart != null) t = a.value.substring(a.selectionStart, a.selectionEnd); } catch (e) {}
        if (!t) t = String(window.getSelection() || '');
        try { webkit.messageHandlers.jadwaliEdit.postMessage({editable: editable, selected: t.length > 0,
          password: !!a && a.tagName === 'INPUT' && (a.type || '').toLowerCase() === 'password'}); } catch (e) {}
      };
      document.addEventListener('selectionchange', post);
      document.addEventListener('focusin', post);
      document.addEventListener('focusout', () => setTimeout(post, 0));
      post();
    })();
    """
}

/// وسيط ضعيف: WKUserContentController يحتفظ بالمعالج، فلا يمسك نافذة الويب نفسها.
private final class EditMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: QuietWebView?
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.receive(message.body)
    }
}

/// شريط النسخ واللصق أسفل نافذة الويب (يرسمه التطبيق فتظهر الحروف صحيحة).
struct WebEditBar: View {
    let web: QuietWebView
    @ObservedObject private var edit: WebEditState

    init(web: QuietWebView) {
        self.web = web
        _edit = ObservedObject(wrappedValue: web.edit)
    }

    var body: some View {
        Group {
            if edit.visible {
                HStack(spacing: 8) {
                    if edit.selected && !edit.isPassword {
                        item("doc.on.doc", "نسخ") { web.copySelection() }
                        if edit.editable { item("scissors", "قص") { web.copySelection(cut: true) } }
                    }
                    if edit.editable {
                        pasteItem
                        item("text.badge.checkmark", "تحديد الكل") { web.selectAll() }
                    }
                }
                .padding(6)
                .background(Capsule().fill(Theme.surface).shadow(color: .black.opacity(0.15), radius: 8, y: 2))
                .padding(.bottom, 10)
            }
        }
    }

    private func item(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold))
                Text(label).font(.system(.subheadline, design: .rounded).weight(.semibold))
            }
            .foregroundColor(Theme.fg)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Capsule().fill(Theme.bg))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// لصق: في iOS 16 زر اللصق الآمن من النظام (أيقونة فقط، بلا نافذة «السماح باللصق»)، وقبله من الحافظة مباشرة.
    @ViewBuilder private var pasteItem: some View {
        if #available(iOS 16.0, *) {
            PasteControl { web.paste($0) }
                .frame(width: 44, height: 36)
                .accessibilityLabel("لصق")
        } else {
            item("doc.on.clipboard", "لصق") {
                if let s = UIPasteboard.general.string { web.paste(s) }
            }
        }
    }
}

@available(iOS 16.0, *)
private struct PasteControl: UIViewRepresentable {
    let onPaste: (String) -> Void

    func makeCoordinator() -> Target { Target(onPaste) }

    func makeUIView(context: Context) -> UIPasteControl {
        let cfg = UIPasteControl.Configuration()
        cfg.displayMode = .iconOnly
        cfg.cornerStyle = .capsule
        cfg.baseBackgroundColor = UIColor(Theme.bg)
        cfg.baseForegroundColor = UIColor(Theme.fg)
        let c = UIPasteControl(configuration: cfg)
        c.target = context.coordinator
        return c
    }

    func updateUIView(_ uiView: UIPasteControl, context: Context) {
        context.coordinator.onPaste = onPaste
    }

    final class Target: UIResponder {
        var onPaste: (String) -> Void
        init(_ f: @escaping (String) -> Void) {
            onPaste = f
            super.init()
            pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [UTType.plainText.identifier, UTType.text.identifier])
        }
        override func paste(itemProviders: [NSItemProvider]) {
            guard let p = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return }
            _ = p.loadObject(ofClass: NSString.self) { s, _ in
                guard let s = s as? String else { return }
                DispatchQueue.main.async { self.onPaste(s) }
            }
        }
    }
}
