import SwiftUI

/// آخر إصدار منشور في GitHub إن كان أحدث من المثبّت.
struct AppUpdate {
    let build: Int
    let url: URL

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let assets: [Asset]
    }

    /// رقم البناء من اسم الملف: ‏Jadwali-1.123.ipa ← 123.
    static func latest(in data: Data) -> AppUpdate? {
        guard let release = try? JSONDecoder().decode(Release.self, from: data) else { return nil }
        for a in release.assets where a.name.hasSuffix(".ipa") {
            if let r = a.name.range(of: "-1."), let n = Int(a.name[r.upperBound...].dropLast(4)) {
                return AppUpdate(build: n, url: a.browser_download_url)
            }
        }
        return nil
    }

    /// nil إذا كان المثبّت هو الأحدث أو تعذّر الاتصال.
    static func check() async -> AppUpdate? {
        let api = URL(string: "https://api.github.com/repos/Hamadtov503/jadwali/releases/tags/latest")!
        guard let (data, _) = try? await URLSession.shared.data(from: api),
              let found = latest(in: data),
              let mine = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""),
              found.build > mine else { return nil }
        return found
    }
}

/// رسالة أعلى الشاشة عند صدور تحديث: الضغط عليها يفتح ملفه في GitHub.
struct UpdateBanner: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var update: AppUpdate?
    @State private var dismissed = 0

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let u = update, u.build != dismissed {
                    banner(u).transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .task(id: phase) {
                guard phase == .active, let u = await AppUpdate.check() else { return }
                withAnimation(.easeOut(duration: 0.3)) { update = u }
            }
    }

    private func banner(_ u: AppUpdate) -> some View {
        HStack(spacing: 4) {
            Button { openURL(u.url) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 26))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("يتوفر تحديث جديد", "Update available"))
                            .font(.subheadline.weight(.bold))
                        Text(tr("الإصدار ", "Version ") + Fmt.ar("1.\(u.build)"))
                            .font(.footnote)
                            .opacity(0.8)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            Button { withAnimation(.easeOut(duration: 0.2)) { dismissed = u.build } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(tr("إغلاق", "Close"))
        }
        .buttonStyle(.plain)
        .foregroundColor(.white)
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .fill(Theme.deepBrown)
            .shadow(color: Color.black.opacity(0.2), radius: 12, x: 0, y: 5))
        .frame(maxWidth: 460)
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }
}
