import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PDFFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// صفحة الطباعة: الجدول بالعرض على ورقة A4، الحصص أعمدة والأيام صفوف.
struct PrintableTimetable: View {
    let store: Store
    var landscape = true
    static func page(landscape: Bool) -> CGSize {
        landscape ? CGSize(width: 842, height: 595) : CGSize(width: 595, height: 842)
    }
    private var page: CGSize { Self.page(landscape: landscape) }

    private let dayW: CGFloat = 78
    private let restW: CGFloat = 28
    private let gap: CGFloat = 6

    private enum Col: Hashable { case period(Int), rest }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            title
            if landscape { landscapeGrid } else { portraitGrid }
            Spacer(minLength: 0)
        }
        .foregroundColor(Color(UIColor(hex: 0x2B1E16)))
        .padding(28)
        .frame(width: page.width, height: page.height, alignment: .topLeading)
        .background(Color.white)
        .modifier(AppDirection())
    }

    private var title: some View {
        let name = (UserDefaults.standard.string(forKey: "userName") ?? "").trimmingCharacters(in: .whitespaces)
        let semester = SchoolCalendar.currentOrNextSemester(Date())?.name
        return HStack(alignment: .firstTextBaseline) {
            Text("جدول الحصص الأسبوعي")
                .font(.system(size: 26, weight: .bold))
            Spacer()
            Text([name.isEmpty ? nil : "أ. \(name)", semester].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.gray)
        }
    }

    private let beige = Color(UIColor(hex: 0xF1EADF))
    private let navy = Color(UIColor(hex: 0x1F4E8C))

    /// بالطول: الأيام أعمدة والحصص صفوف، مثل صفحة الأسبوع.
    private var portraitGrid: some View {
        let settings = store.settings
        let slots = settings.periods()
        let days = settings.schoolDays.sorted()
        let labelW: CGFloat = 92
        let gridW = page.width - 56
        let cw = (gridW - labelW - gap * CGFloat(days.count)) / CGFloat(max(days.count, 1))
        let headerH: CGFloat = 36
        let restH: CGFloat = 26
        let hasRest = settings.breakSlot() != nil && settings.breakAfter < slots.count
        let gridH = page.height - 56 - 64
        let rows = CGFloat(max(slots.count, 1))
        let rh = min((gridH - headerH - (hasRest ? restH + gap : 0) - gap * rows) / rows, 96)
        return VStack(spacing: gap) {
            HStack(spacing: gap) {
                Color.clear.frame(width: labelW, height: headerH)
                ForEach(days, id: \.self) { d in
                    Text(Weekdays.names[d])
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: cw, height: headerH)
                        .background(RoundedRectangle(cornerRadius: 8).fill(beige))
                }
            }
            ForEach(Array(slots.enumerated()), id: \.offset) { i, slot in
                HStack(spacing: gap) {
                    VStack(spacing: 2) {
                        Text("الحصة \(Fmt.n(i + 1))")
                            .font(.system(size: 13, weight: .bold))
                        Text(Fmt.range(slot.start, slot.end))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(Color(UIColor(hex: 0x1D6B48)))
                    }
                    .frame(width: labelW, height: rh)
                    .background(RoundedRectangle(cornerRadius: 8).fill(beige))
                    ForEach(days, id: \.self) { d in
                        cell(day: d, period: i + 1, w: cw, h: rh)
                    }
                }
                if hasRest, i + 1 == settings.breakAfter, let b = settings.breakSlot() {
                    HStack {
                        Image(systemName: "cup.and.saucer.fill").font(.system(size: 11))
                        Text("الفسحة").font(.system(size: 12, weight: .bold))
                        Spacer()
                        Text(Fmt.range(b.start, b.end)).font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .frame(height: restH)
                    .background(RoundedRectangle(cornerRadius: 6).fill(navy))
                }
            }
        }
    }

    /// بالعرض: الحصص أعمدة والأيام صفوف.
    private var landscapeGrid: some View {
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
        let gridW = page.width - 56
        let cw = (gridW - dayW - (hasRest ? restW : 0) - gap * CGFloat(cols.count)) / CGFloat(n)
        let headerH: CGFloat = 46
        let gridH = page.height - 56 - 64
        let rh = min((gridH - headerH - gap * CGFloat(days.count)) / CGFloat(max(days.count, 1)), 86)
        return VStack(spacing: gap) {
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
                            .background(RoundedRectangle(cornerRadius: 8).fill(beige))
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
                            .background(RoundedRectangle(cornerRadius: 8).fill(beige))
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
    /// يفتح صفحة خيارات الطباعة في iOS مباشرة. نافذة المشاركة (UIActivityViewController) تُرسم في
    /// عملية منفصلة وتظهر حروفها معكوسة، أما صفحة الطباعة فتظهر صحيحة.
    /// يختار الطابعة ثم يطبع مباشرة، دون صفحة خيارات الطباعة التي فيها زر المشاركة (نافذته تظهر معكوسة).
    /// آخر طابعة استُخدمت.
    static var savedPrinter: UIPrinter? {
        UserDefaults.standard.url(forKey: "lastPrinter").map { UIPrinter(url: $0) }
    }

    /// قائمة الطابعات (تظهر صحيحة، بلا زر مشاركة).
    static func pickPrinter(_ done: @escaping (UIPrinter) -> Void) {
        let picker = UIPrinterPickerController(initiallySelectedPrinter: savedPrinter)
        picker.present(animated: true) { picker, selected, _ in
            guard selected, let printer = picker.selectedPrinter else { return }
            UserDefaults.standard.set(printer.url, forKey: "lastPrinter")
            done(printer)
        }
    }

    /// يطبع مباشرة إلى الطابعة المختارة، بعدد النسخ المطلوب.
    static func print(store: Store, landscape: Bool, printer: UIPrinter, copies: Int) {
        makePDF(store: store, landscape: landscape) { url in
            func send(_ left: Int) {
                guard left > 0 else { return }
                let info = UIPrintInfo(dictionary: nil)
                info.outputType = .general
                info.jobName = "جدول الحصص"
                info.orientation = landscape ? .landscape : .portrait
                let pc = UIPrintInteractionController.shared
                pc.printInfo = info
                pc.printingItem = url
                pc.print(to: printer) { _, done, _ in
                    if done { DispatchQueue.main.async { send(left - 1) } }
                }
            }
            send(copies)
        }
    }

    /// ملف PDF للحفظ في «الملفات».
    static func pdfData(store: Store, landscape: Bool, done: @escaping (Data) -> Void) {
        makePDF(store: store, landscape: landscape) { url in
            if let data = try? Data(contentsOf: url) { done(data) }
        }
    }

    /// يرسم الجدول في ملف PDF ويعيد مكانه، لتعرضه الشاشة في نافذة المشاركة.
    static func makePDF(store: Store, landscape: Bool, done: @escaping (URL) -> Void) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return }

        let size = PrintableTimetable.page(landscape: landscape)
        let host = UIHostingController(rootView: PrintableTimetable(store: store, landscape: landscape))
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
            done(url)
        }
    }
}

/// صورة مصغّرة لصفحة الطباعة كما ستُطبع أو تُحفظ.
struct PagePreview: View {
    let landscape: Bool
    let width: CGFloat

    var body: some View {
        let page = PrintableTimetable.page(landscape: landscape)
        let scale = width / page.width
        PrintableTimetable(store: Store.shared, landscape: landscape)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: page.width * scale, height: page.height * scale, alignment: .topLeading)
            .clipped()
            .overlay(Rectangle().stroke(Color.black.opacity(0.12), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 3)
            .allowsHitTesting(false)
    }
}
