import Foundation
import WebKit

/// ينتظر جاهزية صفحة ويب بعد بدء انتقال (رابط أو نموذج). الجاهزية = اكتمال محتوى الصفحة وسكربتاتها
/// (DOMContentLoaded) دون انتظار الصور والخطوط، لصفحات `early` فقط؛ وغيرها (صفحات الدخول) = اكتمال التحميل كله.
/// يُختبر في البناء بـ `scripts/test-page-loader.sh`.
@MainActor
final class PageLoader {
    private weak var webView: WKWebView?
    private let early: (URL?) -> Bool
    private var waiter: CheckedContinuation<Void, Error>?
    private var token = 0
    private var current: WKNavigation?
    /// بدأ الانتقال فعلًا. انتقالات الصفحة نفسها (نموذج) رقمها nil، فالمقارنة برقم الانتقال وحدها لا تكفي.
    private var begun = false
    /// متى صارت الصفحة المعروضة جاهزة (nil أثناء الانتقال).
    private(set) var readyAt: Date?
    /// آخر انتقال بدأه التطبيق (لا المستخدم ولا الصفحة).
    private(set) var appDriven = false

    init(_ webView: WKWebView, early: @escaping (URL?) -> Bool) {
        self.webView = webView
        self.early = early
    }

    func load(timeout: UInt64 = 40, _ start: (WKWebView) -> Void) async throws {
        guard let webView = webView else { return }
        finish(.failure(MadrasatiError.failed("أُلغي التحميل")))
        token += 1
        let mine = token
        current = nil
        begun = false
        readyAt = nil
        appDriven = true
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            waiter = c
            start(webView)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: timeout * 1_000_000_000)
                guard let self = self, self.token == mine else { return }
                self.finish(.failure(MadrasatiError.timeout))
            }
        }
    }

    func started(_ n: WKNavigation?) {
        if waiter == nil { appDriven = false }
        current = n
        begun = true
        readyAt = nil
    }

    func committed(_ n: WKNavigation?) {
        guard begun, n === current, let webView = webView, early(webView.url) else { return }
        webView.callAsyncJavaScript("""
        if (document.readyState === 'loading') await new Promise(r => document.addEventListener('DOMContentLoaded', r));
        return '';
        """, arguments: [:], in: nil, in: .defaultClient) { [weak self] result in
            guard case .success = result, let self = self, self.begun, n === self.current else { return }
            self.ready()
        }
    }

    func finished(_ n: WKNavigation?) {
        if begun, n === current { ready() }
    }

    func failed(_ n: WKNavigation?, _ error: Error) {
        // الإلغاء (‎-999) يعني أن الصفحة حوّلت نفسها إلى رابط آخر: ننتظر التالي.
        guard !begun || n === current, (error as NSError).code != NSURLErrorCancelled else { return }
        finish(.failure(error))
    }

    private func ready() {
        readyAt = Date()
        finish(.success(()))
    }

    private func finish(_ r: Result<Void, Error>) {
        guard let w = waiter else { return }
        waiter = nil
        w.resume(with: r)
    }
}
