import Foundation
import SwiftUI
import WebKit

/// موقع المعلم WE CAN (https://hamad-eng.com): يُرسل له غياب اليوم فقط.
/// الدخول بيد المعلم في نافذة ويب داخل التطبيق؛ التطبيق لا يرى كلمة المرور.
/// الإرسال من داخل الصفحة نفسها بطلبات الموقع: GET /api/me (رمز csrf)، GET /api/data (الفصول والطلاب)،
/// POST /api/attendance {date, entries: [{student_id, status: "absent"}]}.
@MainActor
final class WeCan: NSObject, ObservableObject, WKNavigationDelegate {
    static let shared = WeCan()
    static let base = URL(string: "https://hamad-eng.com/")!

    let webView: QuietWebView
    @Published var busy = false
    private var navWaiter: CheckedContinuation<Void, Never>?

    /// فصل جاهز للإرسال: فصل مدرستي وما يقابله في WE CAN.
    struct ClassPlan: Identifiable {
        var id: String { madrasatiName }
        let madrasatiName: String
        let weCanClassId: Int?
        let weCanName: String
        let studentIds: [Int]
        let unmatched: [String]
        let skipped: Bool
    }

    enum Failure: LocalizedError {
        case notLoggedIn, failed(String)
        var errorDescription: String? {
            switch self {
            case .notLoggedIn: return "سجّل الدخول إلى WE CAN أولًا."
            case .failed(let m): return m
            }
        }
    }

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = QuietWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800), configuration: config)
        super.init()
        webView.navigationDelegate = self
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in if let w = self.navWaiter { self.navWaiter = nil; w.resume() } }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in if let w = self.navWaiter { self.navWaiter = nil; w.resume() } }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in if let w = self.navWaiter { self.navWaiter = nil; w.resume() } }
    }

    /// يفتح الموقع إن لم يكن مفتوحًا (الطلبات تُرسل من داخل صفحته).
    private func ensureLoaded() async {
        if webView.url?.host == Self.base.host { return }
        if webView.window == nil { park() }
        navWaiter?.resume()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            navWaiter = c
            webView.load(URLRequest(url: Self.base))
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if let w = self?.navWaiter { self?.navWaiter = nil; w.resume() }
            }
        }
    }

    private func park() {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return }
        let holder = UIView(frame: CGRect(x: -2000, y: 0, width: 390, height: 800))
        holder.isUserInteractionEnabled = false
        window.addSubview(holder)
        webView.removeFromSuperview()
        webView.frame = holder.bounds
        holder.addSubview(webView)
    }

    private func js(_ body: String, _ args: [String: Any] = [:]) async throws -> String {
        try await withCheckedThrowingContinuation { c in
            webView.callAsyncJavaScript(body, arguments: args, in: nil, in: .page) { result in
                switch result {
                case .success(let v): c.resume(returning: (v as? String) ?? "")
                case .failure(let e): c.resume(throwing: e)
                }
            }
        }
    }

    /// يطابق غياب مدرستي مع فصول WE CAN وطلابها (بالصف والشعبة، ثم بالاسم داخل الفصل). لا يرسل شيئًا.
    /// فصول الصف الأول تُترك.
    func prepare(_ absences: Madrasati.DayAbsences) async throws -> [ClassPlan] {
        busy = true
        defer { busy = false }
        await ensureLoaded()
        let input: [[String: Any]] = absences.byClass.keys.sorted().map { ["name": $0, "absent": absences.byClass[$0] ?? []] }
        let json = String(data: (try? JSONSerialization.data(withJSONObject: input)) ?? Data("[]".utf8), encoding: .utf8) ?? "[]"
        let raw = try await js("""
        const me = await fetch('/api/me', {credentials: 'same-origin'});
        if (!me.ok) return JSON.stringify({login: true});
        const d = await (await fetch('/api/data', {credentials: 'same-origin'})).json();
        const norm = s => String(s || '')
          .replace(/[\\u064B-\\u0652\\u0640]/g, '').replace(/[أإآ]/g, 'ا').replace(/ى/g, 'ي').replace(/ة/g, 'ه')
          .replace(/[٠-٩]/g, c => String(c.charCodeAt(0) - 0x660))
          .replace(/(^|\\s)(عبد|ابو)\\s+/g, '$1$2').replace(/\\s+/g, ' ').trim();
        const words = s => norm(s).split(' ').filter(w => w && !['بن', 'ابن', 'بنت'].includes(w)).map(w => w.replace(/^ال/, ''));
        const GRADES = {'اول': 1, 'ثاني': 2, 'ثالث': 3, 'رابع': 4, 'خامس': 5, 'سادس': 6};
        const parseClass = s => {
          const n = norm(s).replace(/[()\\/\\-_]/g, ' ');
          let grade = null;
          const dg = n.match(/\\d+/);
          if (dg) grade = Number(dg[0]);
          for (const w of n.split(' ')) { const k = w.replace(/^ال/, ''); if (GRADES[k]) grade = GRADES[k]; }
          const letters = n.split(' ').filter(w => /^[\\u0621-\\u064A]$/.test(w));
          return {grade, label: letters.length ? letters[letters.length - 1] : null};
        };
        const years = d.classes.map(c => c.year_id || 0);
        const year = Math.max(...years);
        const out = [];
        for (const c of JSON.parse(input)) {
          const p = parseClass(c.name);
          if (p.grade === 1) { out.push({name: c.name, skipped: true, ids: [], unmatched: []}); continue; }
          const cls = d.classes.find(x => (x.year_id || 0) === year && x.grade === p.grade && norm(x.label) === p.label);
          if (!cls) { out.push({name: c.name, classId: null, ids: [], unmatched: c.absent}); continue; }
          const toPool = list => list.filter(s => s.active).map(s => ({id: s.id, w: words(s.name)}));
          const pool = toPool(d.students.filter(s => s.class_id === cls.id));
          // طلاب الشعب الأخرى من الصف نفسه (قد تختلف شعبة الطالب بين مدرستي والموقع).
          const gradeIds = d.classes.filter(x => (x.year_id || 0) === year && x.grade === p.grade && x.id !== cls.id).map(x => x.id);
          const gradePool = toPool(d.students.filter(s => gradeIds.includes(s.class_id)));
          // المفاتيح من الأدق إلى الأعم: الاسم كاملًا، ثم الأول والأب والجد والعائلة، ثم الأول والأب والعائلة، ثم الأول والعائلة، ثم الأول والأب.
          const KEYS = [
            w => w.join('|'),
            w => w.length >= 4 ? [w[0], w[1], w[2], w[w.length - 1]].join('|') : null,
            w => [w[0], w[1], w[w.length - 1]].join('|'),
            w => [w[0], w[w.length - 1]].join('|'),
            w => [w[0], w[1]].join('|'),
          ];
          const find = (list, w, levels) => {
            for (let k = 0; k < levels; k++) {
              const key = KEYS[k](w);
              if (!key) continue;
              const found = list.filter(s => s.w.length >= 2 && KEYS[k](s.w) === key);
              if (found.length === 1) return found[0];
              if (found.length > 1) return null;
            }
            return null;
          };
          const ids = [], unmatched = [];
          for (const name of c.absent) {
            const w = words(name);
            const hit = w.length >= 2 ? (find(pool, w, KEYS.length) || find(gradePool, w, 3)) : null;
            if (hit) { if (!ids.includes(hit.id)) ids.push(hit.id); } else unmatched.push(name);
          }
          out.push({name: c.name, classId: cls.id, className: cls.grade + '/' + cls.label, ids, unmatched});
        }
        return JSON.stringify({plans: out});
        """, ["input": json])
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else {
            throw Failure.failed("تعذّرت قراءة بيانات WE CAN.")
        }
        if obj["login"] as? Bool == true { throw Failure.notLoggedIn }
        return ((obj["plans"] as? [[String: Any]]) ?? []).map { p in
            ClassPlan(madrasatiName: p["name"] as? String ?? "",
                      weCanClassId: p["classId"] as? Int,
                      weCanName: Fmt.ar(p["className"] as? String ?? ""),
                      studentIds: (p["ids"] as? [Int]) ?? [],
                      unmatched: (p["unmatched"] as? [String]) ?? [],
                      skipped: p["skipped"] as? Bool == true)
        }
    }

    /// يرسل الغائبين المطابَقين لكل فصل بتاريخ اليوم. يرجع عدد الطلاب المرسلين.
    func send(_ plans: [ClassPlan], date: Date = Date()) async throws -> Int {
        busy = true
        defer { busy = false }
        await ensureLoaded()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        let ids = plans.filter { !$0.skipped && $0.weCanClassId != nil }.flatMap(\.studentIds)
        guard !ids.isEmpty else { return 0 }
        let raw = try await js("""
        const me = await fetch('/api/me', {credentials: 'same-origin'});
        if (!me.ok) return JSON.stringify({login: true});
        const m = await me.json();
        const csrf = (m.user || m).csrf || '';
        const r = await fetch('/api/attendance', {
          method: 'POST', credentials: 'same-origin',
          headers: {'Content-Type': 'application/json', 'X-CSRF-Token': csrf},
          body: JSON.stringify({date: date, entries: JSON.parse(ids).map(id => ({student_id: id, status: 'absent'}))})
        });
        let b = {};
        try { b = await r.json(); } catch (_) {}
        return JSON.stringify({ok: r.ok, status: r.status, error: b.error || ''});
        """, ["date": f.string(from: date), "ids": "\(ids)"])
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else {
            throw Failure.failed("رد غير متوقع من WE CAN.")
        }
        if obj["login"] as? Bool == true { throw Failure.notLoggedIn }
        guard obj["ok"] as? Bool == true else {
            let e = obj["error"] as? String ?? ""
            throw Failure.failed(e.isEmpty ? "لم يقبل WE CAN الإرسال." : e)
        }
        UserDefaults.standard.set(f.string(from: date), forKey: "weCanSentDate")
        return ids.count
    }

    /// أُرسل غياب هذا اليوم من قبل.
    nonisolated static func sentToday() -> Bool {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return UserDefaults.standard.string(forKey: "weCanSentDate") == f.string(from: Date())
    }
}

/// نافذة WE CAN داخل شاشة (للدخول)، مع شريط النسخ واللصق من التطبيق.
struct WeCanWebView: View {
    var body: some View {
        WeCanWebHost()
            .overlay(WebEditBar(web: WeCan.shared.webView), alignment: .bottom)
    }
}

private struct WeCanWebHost: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        let wv = WeCan.shared.webView
        wv.removeFromSuperview()
        wv.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(wv)
        NSLayoutConstraint.activate([
            wv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            wv.topAnchor.constraint(equalTo: container.topAnchor),
            wv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        if wv.url == nil { wv.load(URLRequest(url: WeCan.base)) }
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        let wv = WeCan.shared.webView
        if wv.superview === uiView {
            wv.removeFromSuperview()
            wv.translatesAutoresizingMaskIntoConstraints = true
        }
    }
}
