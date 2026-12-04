import SwiftUI
import UIKit

/// صفحة الطباعة: الجدول بالعرض على ورقة A4، الحصص أعمدة والأيام صفوف.
struct PrintableTimetable: View {
    let store: Store
    static let page = CGSize(width: 842, height: 595)

    private let dayW: CGFloat = 78
    private let restW: CGFloat = 28
    private let gap: CGFloat = 6

    private enum Col: Hashable { case period(Int), rest }

    var body: some View {
        let settings = store.settings
        let slots = settings.periods()
        let n = max(slots.count, 1)
        let days = settings.schoolDays.sorted()
        let hasRest = settings.breakSlot() != nil && settings.breakAfter < slots.count
        var cols: [Col] = []
        for p in 1...n {
            cols.append(.period(p))
            if hasRest && p == settings.breakAfter { cols.append(.rest) }
        }
        let gridW = Self.page.width - 56
        let cw = (gridW - dayW - (hasRest ? restW : 0) - gap * CGFloat(cols.count)) / CGFloat(n)
        let headerH: CGFloat = 46
        let gridH = Self.page.height - 56 - 64
        let rh = min((gridH - headerH - gap * CGFloat(days.count)) / CGFloat(max(days.count, 1)), 86)
        let name = (UserDefaults.standard.string(forKey: "userName") ?? "").trimmingCharacters(in: .whitespaces)
        let semester = SchoolCalendar.currentOrNextSemester(Date())?.name

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("جدول الحصص الأسبوعي")
                    .font(.system(size: 26, weight: .bold))
                Spacer()
                Text([name.isEmpty ? nil : "أ. \(name)", semester].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.gray)
            }

            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    Color.clear.frame(width: dayW, height: headerH)
                    ForEach(cols, id: \.self) { col in
                        switch col {
                        case .period(let p):
                            VStack(spacing: 2) {
                                Text("الحصة \(Fmt.n(p))")
                                    .font(.system(size: 13, weight: .bold))
                                if p <= slots.count {
                                    Text(Fmt.range(slots[p - 1].start, slots[p - 1].end))
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(Color(UIColor(hex: 0x1D6B48)))
                                }
                            }
                            .frame(width: cw, height: headerH)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(UIColor(hex: 0xF1EADF))))
                        case .rest:
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: 12))
                                .foregroundColor(Color(UIColor(hex: 0x1F4E8C)))
                                .frame(width: restW, height: headerH)
                        }
                    }
                }
                ForEach(days, id: \.self) { d in
                    HStack(spacing: gap) {
                        Text(Weekdays.names[d])
                            .font(.system(size: 14, weight: .bold))
                            .frame(width: dayW, height: rh)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(UIColor(hex: 0xF1EADF))))
                        ForEach(cols, id: \.self) { col in
                            switch col {
                            case .period(let p):
                                cell(day: d, period: p, w: cw, h: rh)
                            case .rest:
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(UIColor(hex: 0x1F4E8C)))
                                    .frame(width: restW, height: rh)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundColor(Color(UIColor(hex: 0x2B1E16)))
        .padding(28)
        .frame(width: Self.page.width, height: Self.page.height, alignment: .topLeading)
        .background(Color.white)
        .environment(\.layoutDirection, .rightToLeft)
    }

    @ViewBuilder
    private func cell(day: Int, period: Int, w: CGFloat, h: CGFloat) -> some View {
        let item = store.item(day: day, period: period)
        if let item = item {
            VStack(spacing: 3) {
                Text(item.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(item.color.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                if item.className != nil && !item.subject.isEmpty {
                    Text(item.subject)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(item.color.ink.opacity(0.8))
                        .lineLimit(1)
                }
            }
            .padding(4)
            .frame(width: w, height: h)
            .background(RoundedRectangle(cornerRadius: 8).fill(item.color.soft))
        } else if period > store.settings.periodCount(on: day) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(UIColor(hex: 0xD8D5D0)))
                .frame(width: w, height: h)
        } else {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(UIColor(hex: 0xD9CDBA)), lineWidth: 1)
                .frame(width: w, height: h)
        }
    }
}

enum TimetablePrinter {
    /// يرسم الجدول في ملف PDF بالعرض ويفتح نافذة المشاركة (طباعة، حفظ في الملفات، إرسال).
    static func share(store: Store) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first,
              var top = window.rootViewController else { return }
        while let p = top.presentedViewController { top = p }

        let size = PrintableTimetable.page
        let host = UIHostingController(rootView: PrintableTimetable(store: store))
        host.view.frame = CGRect(origin: CGPoint(x: -size.width * 2, y: 0), size: size)
        host.view.backgroundColor = .white
        host.overrideUserInterfaceStyle = .light
        window.addSubview(host.view)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        // صورة بدقة عالية ثم توضع في صفحة PDF.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 3
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                host.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
            }
            host.view.removeFromSuperview()

            let pdf = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { ctx in
                ctx.beginPage()
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("جدول الحصص.pdf")
            try? pdf.write(to: url, options: .atomic)

            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = top.view
            top.present(sheet, animated: true)
        }
    }
}
