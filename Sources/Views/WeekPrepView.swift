import SwiftUI

/// تحضير الأسبوع في مدرستي (من نافذة مدرستي): حصص الأسبوع من الجدول الأسبوعي للمعلم مع الدرس المقترح لكل حصة
/// بانتظار الإعداد، ثم بعد تأكيد المعلم تُحضَّر المحددة واحدة واحدة (الدرس + إثراء + «حفظ و إنهاء»).
struct WeekPrepView: View {
    @ObservedObject private var m = Madrasati.shared
    @State private var sunday: Date
    /// «نعم» في إشعار مساء الخميس: تُحضَّر الحصص المقترحة فور ظهورها، مرة واحدة.
    @State private var auto: Bool
    @State private var cards: [Madrasati.PrepCard] = []
    @State private var selected: Set<String> = []
    @State private var results: [String: String?] = [:]
    @State private var loading = false
    @State private var running = false
    @State private var progress = 0
    @State private var total = 0
    @State private var confirm = false
    @State private var message: String?
    @State private var choosingFor: Madrasati.PrepCard?

    init(week: NoticeAction.Week? = nil) {
        _sunday = State(initialValue: week?.sunday ?? Self.defaultSunday())
        _auto = State(initialValue: week?.run ?? false)
    }

    /// الأسبوع الحالي، أو القادم إن كان اليوم الجمعة أو السبت.
    static func defaultSunday() -> Date {
        let today = Date()
        let sun = Madrasati.sunday(of: today)
        return Weekdays.weekday(of: today) >= 5 ? (Weekdays.calendar.date(byAdding: .day, value: 7, to: sun) ?? sun) : sun
    }

    private var weekInfo: (week: Int, total: Int)? { Madrasati.studyWeek(of: sunday) }

    private var ready: [Madrasati.PrepCard] {
        cards.filter { $0.state == "new" && $0.chain != nil && selected.contains($0.id) && results[$0.id] == nil }
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                weekBar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                ScrollView {
                    VStack(spacing: 10) {
                        if loading {
                            ProgressView().padding(.vertical, 30)
                        } else if cards.isEmpty {
                            Text(tr("لا توجد حصص في هذا الأسبوع", "No lessons this week"))
                                .font(.system(.headline, design: .rounded))
                                .foregroundColor(Theme.muted)
                                .padding(.vertical, 30)
                        }
                        ForEach(cards) { c in row(c) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 100)
                }
            }

            VStack {
                Spacer()
                Button { confirm = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                        Text(tr("تحضير \(Fmt.n(ready.count)) حصة", "Prepare \(Fmt.n(ready.count)) lessons"))
                    }
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.deepBrown))
                }
                .buttonStyle(.plain)
                .disabled(ready.isEmpty || running || loading)
                // أثناء التحضير يبقى العدد الكلي في نافذة التقدّم وحدها (هنا ينقص مع كل حصة).
                .opacity(running ? 0 : ready.isEmpty ? 0.5 : 1)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }

            if running {
                Color.black.opacity(0.35).ignoresSafeArea()
                VStack(spacing: 14) {
                    Text(tr("تحضير \(Fmt.n(min(progress + 1, total))) / \(Fmt.n(total))", "Preparing \(Fmt.n(min(progress + 1, total))) / \(Fmt.n(total))"))
                        .font(.system(.headline, design: .rounded))
                        .foregroundColor(Theme.fg)
                    ProgressView(value: Double(progress), total: Double(max(total, 1)))
                        .tint(Theme.deepBrown)
                }
                .padding(24)
                .frame(maxWidth: 300)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surface))
            }

            if confirm {
                ConfirmPopup(title: tr("تحضير \(Fmt.n(ready.count)) حصة في مدرستي؟\nحضوري، ويُضاف إثراء لكل حصة ثم «حفظ و إنهاء»", "Prepare \(Fmt.n(ready.count)) lessons in Madrasati?\nIn person, with an enrichment added to each, then “Save and finish”"),
                             icon: "checkmark",
                             onYes: { Task { await run() } },
                             onDismissed: { confirm = false })
                    .zIndex(3)
            }
            if let t = message {
                MessagePopup(text: t) { message = nil }
                    .zIndex(4)
            }
        }
        .task(id: sunday) {
            await load()
            guard auto else { return }
            auto = false
            if !ready.isEmpty { Task { await run() } }
        }
        .sheet(item: $choosingFor) { c in
            LessonPicker(lessons: m.lessons(for: c), current: c.chain) { l in
                if let i = cards.firstIndex(where: { $0.id == c.id }) {
                    cards[i] = c.choosing(l, in: m.lessons(for: c))
                    results[c.id] = nil
                    selected.insert(c.id)
                }
            }
            .environment(\.locale, Fmt.locale)
        }
    }

    private var weekBar: some View {
        HStack(spacing: 10) {
            iconButton(Lang.en ? "chevron.left" : "chevron.right", tr("الأسبوع السابق", "Previous week")) { shift(-7) }
            VStack(spacing: 2) {
                Text(weekInfo.map { tr("الأسبوع \(Fmt.n($0.week))", "Week \(Fmt.n($0.week))") } ?? tr("خارج أسابيع الدراسة", "Outside school weeks"))
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.fg)
                Text(SchoolCalendar.weekTitle(for: sunday).sub)
                    .font(.caption)
                    .foregroundColor(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            iconButton(Lang.en ? "chevron.right" : "chevron.left", tr("الأسبوع التالي", "Next week")) { shift(7) }
        }
    }

    private func iconButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Theme.fg)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.surface2))
        }
        .buttonStyle(.plain)
        .disabled(running || loading)
        .accessibilityLabel(label)
    }

    private func row(_ c: Madrasati.PrepCard) -> some View {
        // التي لم تُحفظ يمكن تغيير درسها أو تحديدها من جديد.
        let failed = results[c.id].map { $0 != nil } ?? false
        let open = c.state == "new" && (results[c.id] == nil || failed)
        let isNew = c.state == "new" && c.chain != nil
        let on = selected.contains(c.id)
        let result = results[c.id]
        let list = m.lessons(for: c)
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("\(Weekdays.names[min(max(c.day, 0), 6)]) · الحصة \(Fmt.n(c.slot)) · \(c.className)", "\(Weekdays.names[min(max(c.day, 0), 6)]) · Period \(Fmt.n(c.slot)) · \(c.className)"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.fg)
                if c.state == "new" {
                    // اختيار الدرس يدويًا بدل المقترح.
                    Button { if open && !list.isEmpty { choosingFor = c } } label: {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 11, weight: .bold))
                                .padding(.top, 2)
                            Text(c.lesson.map { ((c.path ?? []) + [$0]).joined(separator: " · ") } ?? tr("اختيار الدرس", "Choose lesson"))
                                .font(.caption)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .foregroundColor(Theme.fg)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface2))
                    }
                    .buttonStyle(.plain)
                    .disabled(!open || list.isEmpty || running)
                    .accessibilityLabel(tr("اختيار الدرس", "Choose lesson"))
                }
                Text(status(c, result))
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(statusColor(c, result))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: icon(c, result, on))
                .font(.system(size: 22))
                .foregroundColor(statusColor(c, result))
        }
        .padding(14)
        .card()
        .contentShape(Rectangle())
        .onTapGesture {
            guard isNew, open, !running else { return }
            if failed { results[c.id] = nil; selected.insert(c.id); return }
            if on { selected.remove(c.id) } else { selected.insert(c.id) }
        }
    }

    private func status(_ c: Madrasati.PrepCard, _ r: String??) -> String {
        if let r = r { return r ?? tr("تم التحضير", "Prepared") }
        switch c.state {
        case "prepared": return tr("مُعدّة", "Prepared")
        case "closed": return tr("مضى وقتها", "Passed")
        default: return c.chain == nil ? tr("لا يوجد درس مقترح", "No suggested lesson") : tr("بانتظار الإعداد", "Waiting to be prepared")
        }
    }

    private func statusColor(_ c: Madrasati.PrepCard, _ r: String??) -> Color {
        if let r = r { return r == nil ? Theme.green : .red }
        switch c.state {
        case "prepared": return Theme.green
        case "new": return c.chain == nil ? Theme.muted : Theme.deepBrown
        default: return Theme.muted
        }
    }

    private func icon(_ c: Madrasati.PrepCard, _ r: String??, _ on: Bool) -> String {
        if let r = r { return r == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill" }
        switch c.state {
        case "prepared": return "checkmark.circle.fill"
        case "new": return c.chain == nil ? "minus.circle" : (on ? "checkmark.square.fill" : "square")
        default: return "clock"
        }
    }

    private func shift(_ days: Int) {
        sunday = Weekdays.calendar.date(byAdding: .day, value: days, to: sunday) ?? sunday
    }

    private func load() async {
        loading = true
        defer { loading = false }
        results = [:]
        do {
            cards = try await m.planWeek(of: sunday)
            selected = Set(cards.filter { $0.state == "new" && $0.chain != nil }.map(\.id))
        } catch {
            if Task.isCancelled { return }
            cards = []
            message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func run() async {
        let list = ready
        total = list.count
        progress = 0
        running = true
        // قفل الشاشة يوقف التحضير.
        UIApplication.shared.isIdleTimerDisabled = true
        var done = 0
        for c in list {
            await BackgroundWork.shared.waitUntilSafe()
            BackgroundWork.shared.hold(180)
            do {
                try await m.prepareCard(c)
                results[c.id] = .some(nil)
                m.markPrepared(c, week: sunday)
                done += 1
            } catch MadrasatiError.notLoggedIn {
                results[c.id] = .some(tr("انتهت جلسة مدرستي", "The Madrasati session has ended"))
                break
            } catch {
                results[c.id] = .some((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
            progress += 1
        }
        // بعد فشل حصة: مدرستي تحدد ما حُفظ فعلًا، فلا تُحضَّر حصة محفوظة مرتين.
        if done < list.count, let fresh = try? await m.planWeek(of: sunday) {
            for c in fresh where c.state == "prepared" {
                guard let i = cards.firstIndex(where: { $0.id == c.id }), cards[i].state == "new" else { continue }
                if let r = results[c.id], r != nil { results[c.id] = nil; done += 1 }
                cards[i] = c
            }
        }
        running = false
        UIApplication.shared.isIdleTimerDisabled = false
        let summary = tr("تم تحضير \(Fmt.n(done)) من \(Fmt.n(list.count))", "Prepared \(Fmt.n(done)) of \(Fmt.n(list.count))")
        message = summary
        BackgroundWork.shared.tell(summary)
        BackgroundWork.shared.release()
    }
}
