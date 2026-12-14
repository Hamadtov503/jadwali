import SwiftUI

/// اختيار الدرس يدويًا: دروس مسار الحصة بترتيب شجرة مدرستي، مجمّعة بالوحدات، والمقترح أو المختار مميّز.
struct LessonPicker: View {
    let lessons: [Madrasati.TreeLesson]
    let current: [String]?
    var onPick: (Madrasati.TreeLesson) -> Void
    @Environment(\.dismiss) private var dismiss

    /// الوحدات بترتيبها، وكل درس مع رقمه في المسار.
    private var groups: [(title: String, items: [(n: Int, l: Madrasati.TreeLesson)])] {
        var out: [(title: String, items: [(n: Int, l: Madrasati.TreeLesson)])] = []
        for (i, l) in lessons.enumerated() {
            let title = l.path.joined(separator: " · ")
            if out.last?.title == title {
                out[out.count - 1].items.append((i + 1, l))
            } else {
                out.append((title, [(i + 1, l)]))
            }
        }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("اختيار الدرس", "Choose lesson"))
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.fg)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Theme.muted)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Theme.surface2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("إغلاق", "Close"))
            }
            .padding(16)

            if lessons.isEmpty {
                Spacer()
                Text(tr("لا توجد دروس لهذه المادة", "No lessons for this subject"))
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.muted)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                                VStack(alignment: .leading, spacing: 6) {
                                    if !g.title.isEmpty {
                                        Text(g.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundColor(Theme.muted)
                                            .padding(.horizontal, 4)
                                    }
                                    VStack(spacing: 0) {
                                        ForEach(g.items.map { $0.n }, id: \.self) { n in
                                            row(n, lessons[n - 1])
                                                .id(n)
                                            if n != g.items.last?.n {
                                                Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 52)
                                            }
                                        }
                                    }
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                    .onAppear {
                        if let i = lessons.firstIndex(where: { $0.chain == current }) {
                            proxy.scrollTo(i + 1, anchor: .center)
                        }
                    }
                }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
    }

    private func row(_ n: Int, _ l: Madrasati.TreeLesson) -> some View {
        let on = l.chain == current
        return Button {
            onPick(l)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Text(Fmt.n(n))
                    .font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundColor(on ? .white : Theme.deepBrown)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(on ? Theme.deepBrown : Theme.surface2))
                Text(l.lesson)
                    .font(.subheadline.weight(on ? .semibold : .regular))
                    .foregroundColor(Theme.fg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                if on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Theme.deepBrown)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
