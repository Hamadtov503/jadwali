import SwiftUI

/// جدول الأسبوع على شكل مربعات: الأيام أعمدة، والحصص صفوف.
struct WeekView: View {
    @EnvironmentObject var store: Store
    var onTap: (Int, Int) -> Void
    var onClear: () -> Void
    var onPrint: () -> Void = {}
    var onMessage: (String) -> Void = { _ in }

    @ObservedObject private var madrasati = Madrasati.shared
    @AppStorage(UserRole.key) private var roleRaw = ""
    /// حالة مدرستي للمعلم فقط.
    private var showsStatus: Bool { UserRole(rawValue: roleRaw) != .student && !store.isExample }
    @State private var refreshing: Task<Void, Never>?

    @State private var weekOffset = 0
    @State private var forward = true

    private let labelWidth: CGFloat = 70

    /// تاريخ مرجعي داخل الأسبوع المعروض.
    private var refDate: Date {
        Weekdays.calendar.date(byAdding: .day, value: 7 * weekOffset, to: Date()) ?? Date()
    }

    private var slide: AnyTransition {
        .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    /// السحب لليمين يأتي بالأسبوع التالي (التالي على اليسار في الاتجاه العربي)، ولليسار بالسابق.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 25, coordinateSpace: .global)
            .onEnded { v in
                let dx = v.translation.width, dy = v.translation.height
                guard abs(dx) > abs(dy) * 1.3, abs(dx) > 50 else { return }
                changeWeek(dx > 0 ? 1 : -1)
            }
    }

    private func changeWeek(_ delta: Int) {
        forward = delta > 0
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) { weekOffset += delta }
        }
    }
    private let spacing: CGFloat = 6

    var body: some View {
        content
            // قراءة الحالة لا تزاحم شاشة أخرى على صفحة مدرستي.
            .onDisappear { refreshing?.cancel() }
            .onReceive(NoticeAction.shared.$request) { if $0 != nil { refreshing?.cancel() } }
    }

    private func refresh() {
        guard refreshing == nil, !madrasati.busy else { return }
        let date = refDate
        refreshing = Task {
            do {
                try await madrasati.refreshWeek(of: date)
            } catch {
                if !Task.isCancelled { onMessage((error as? LocalizedError)?.errorDescription ?? error.localizedDescription) }
            }
            refreshing = nil
        }
    }

    private func prepared(_ day: Int, _ period: Int) -> Bool? {
        showsStatus ? madrasati.isPrepared(Weekdays.date(of: day, from: refDate), period) : nil
    }

    private func recorded(_ day: Int, _ period: Int) -> Bool {
        showsStatus && madrasati.isRecorded(Weekdays.date(of: day, from: refDate), period)
    }

    /// مفتاح الألوان، يظهر حين تُعرف حالة الأسبوع.
    private func legend(_ days: [Int]) -> some View {
        let known = days.contains { d in (1...max(store.settings.periodsPerDay, 1)).contains { prepared(d, $0) != nil } }
        return Group {
            if known {
                HStack(spacing: 16) {
                    HStack(spacing: 5) {
                        Capsule().fill(Theme.green).frame(width: 16, height: 5)
                        Text(tr("محضّرة", "Prepared"))
                    }
                    HStack(spacing: 5) {
                        Capsule().fill(Theme.orange).frame(width: 16, height: 5)
                        Text(tr("غير محضّرة", "Not prepared"))
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.seal.fill").foregroundColor(Theme.green)
                        Text(tr("مرصودة", "Attendance taken"))
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundColor(Theme.onBg)
                .padding(.top, 10)
            }
        }
    }

    private var content: some View {
        TimelineView(.periodic(from: Date(), by: 60)) { context in
            // تمييز اليوم الحالي فقط في الأسبوع الحالي.
            let today = weekOffset == 0 ? Weekdays.weekday(of: context.date) : -1
            let now = Weekdays.minutes(of: context.date)
            let days = store.weekDays
            let slots = store.settings.periods()

            GeometryReader { geo in
                if geo.size.width > geo.size.height {
                    landscape(size: geo.size, days: days, slots: slots, today: today, now: now)
                } else {
                let count = CGFloat(max(days.count, 1))
                let free = geo.size.width - 32 - 24 - labelWidth - spacing * count
                let side = min(max(free / count, 46), 90)

                ScrollView(.vertical, showsIndicators: false) {
                    weekHeader
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                    ZStack {
                    // الفسحة صف صغير: اسمها ووقتها، وكوب قهوة داخل عمود اليوم فقط (بلا شريط يقطع مربع اليوم).
                    let cut = store.settings.breakSlot() != nil ? min(store.settings.breakAfter, slots.count) : slots.count
                    VStack(spacing: spacing) {
                        headerRow(days: days, today: today, side: side)
                        periodRows(Array(slots.enumerated().prefix(cut)), days: days, today: today, now: now, side: side)
                        if let b = store.settings.breakSlot(), cut < slots.count {
                            breakLine(b, days: days, today: today, side: side)
                            periodRows(Array(slots.enumerated().dropFirst(cut)), days: days, today: today, now: now, side: side)
                        }
                    }
                    .background(alignment: .topLeading) { todayBox(days: days, today: today, side: side) }
                    .padding(12)
                    .card()
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
                    .id(weekOffset)
                    .transition(slide)
                    }

                    legend(days)

                    if !store.items.isEmpty && !store.isExample {
                        HStack(spacing: 14) {
                            if showsStatus {
                                iconButton("arrow.triangle.2.circlepath", color: Theme.onBg, label: tr("تحديث الحالة من مدرستي", "Refresh status from Madrasati"), action: refresh)
                                    .opacity(refreshing == nil ? 1 : 0)
                                    .overlay { if refreshing != nil { ProgressView() } }
                            }
                            iconButton("square.and.arrow.down.fill", color: Theme.onBg, label: tr("حفظ الجدول", "Save timetable"), action: onPrint)
                            iconButton("trash.fill", color: .red, label: tr("إفراغ الجدول", "Clear timetable"), action: onClear)
                        }
                        .padding(.top, 16)
                    }

                    Color.clear.frame(height: 24)
                }
                .simultaneousGesture(swipe)
                }
            }
        }
    }

    private func iconButton(_ icon: String, color: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Theme.onBg.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Week header

    /// «الأسبوع ١٣» مع الفصل وتاريخ الأسبوع، وأسهم للتنقل.
    private var weekHeader: some View {
        let (title, sub) = SchoolCalendar.weekTitle(for: refDate)
        return HStack(spacing: 8) {
            navButton(Lang.en ? "chevron.left" : "chevron.right", label: tr("الأسبوع السابق", "Previous week")) { changeWeek(-1) }
            Spacer(minLength: 0)
            VStack(spacing: 3) {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.onBg)
                Text(sub)
                    .font(.caption)
                    .foregroundColor(Theme.onBg.opacity(0.65))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            navButton(Lang.en ? "chevron.right" : "chevron.left", label: tr("الأسبوع التالي", "Next week")) { changeWeek(1) }
        }
    }

    private func navButton(_ icon: String, label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.onBg)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Theme.onBg.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Landscape: الحصص أعمدة والأيام صفوف

    private enum Col: Hashable { case period(Int), rest }

    /// هذا اليوم من الأسبوع الحالي إجازة رسمية.
    private func isHoliday(_ day: Int) -> Bool {
        SchoolCalendar.holiday(on: Weekdays.date(of: day, from: refDate)) != nil
    }

    private func landscape(size: CGSize, days: [Int], slots: [SchoolSettings.Slot], today: Int, now: Int) -> some View {
        let dayLabel: CGFloat = 62
        let restW: CGFloat = 24
        let n = slots.count
        let hasRest = store.settings.breakSlot() != nil && store.settings.breakAfter < n
        var cols: [Col] = []
        for p in 1...max(n, 1) {
            cols.append(.period(p))
            if hasRest && p == store.settings.breakAfter { cols.append(.rest) }
        }
        let gaps = spacing * CGFloat(cols.count)
        let cw = max((size.width - 32 - 24 - dayLabel - (hasRest ? restW : 0) - gaps) / CGFloat(max(n, 1)), 40)
        let headerH: CGFloat = 40
        let rows = CGFloat(max(days.count, 1))
        let ch = min(max((size.height - 24 - 16 - headerH - spacing * rows - 6 * rows) / rows, 34), cw)

        return ScrollView(.vertical, showsIndicators: false) {
            weekHeader
                .padding(.horizontal, 16)
                .padding(.top, 6)
            ZStack {
            VStack(spacing: spacing) {
                HStack(spacing: spacing) {
                    Color.clear.frame(width: dayLabel, height: 1)
                    ForEach(cols, id: \.self) { col in
                        switch col {
                        case .period(let p):
                            VStack(spacing: 1) {
                                Text(tr("الحصة \(Fmt.n(p))", "Period \(Fmt.n(p))"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(Theme.fg)
                                if p <= slots.count {
                                    Text(Fmt.range(slots[p - 1].start, slots[p - 1].end))
                                        .font(.caption2.weight(.medium).monospacedDigit())
                                        .foregroundColor(Color(UIColor(hex: 0x1D6B48)))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                }
                            }
                            .frame(width: cw, height: headerH)
                        case .rest:
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: 12))
                                .foregroundColor(Color(UIColor(hex: 0x1F4E8C)))
                                .frame(width: restW, height: headerH)
                        }
                    }
                }

                ForEach(days, id: \.self) { d in
                    let isToday = d == today
                    HStack(spacing: spacing) {
                        VStack(spacing: 3) {
                            Text(Weekdays.names[d])
                                .font(.caption.weight(.semibold))
                                .foregroundColor(Theme.fg)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Text(Fmt.dayNumber(Weekdays.date(of: d, from: refDate)))
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundColor(.white)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(Color(UIColor(hex: 0x7B1E3A))))
                        }
                        .frame(width: dayLabel)
                        ForEach(cols, id: \.self) { col in
                            switch col {
                            case .period(let p):
                                let slot = p <= slots.count ? slots[p - 1] : (start: 0, end: 0)
                                cell(day: d, period: p, w: cw, h: ch,
                                     isNow: isToday && slot.start <= now && now < slot.end)
                                    .opacity(isHoliday(d) ? 0.4 : 1)
                            case .rest:
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color(UIColor(hex: 0x1F4E8C)))
                                    .frame(width: restW, height: ch)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(isToday ? Theme.deepBrown.opacity(0.08) : Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(isToday ? Theme.deepBrown : Color.clear, lineWidth: 2)
                            )
                            .padding(.horizontal, -4)
                    )
                }
            }
            .padding(12)
            .card()
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .id(weekOffset)
            .transition(slide)
            }
        }
        .simultaneousGesture(swipe)
    }

    private func headerRow(days: [Int], today: Int, side: CGFloat) -> some View {
        HStack(spacing: spacing) {
            Color.clear.frame(width: labelWidth, height: 1)
            ForEach(days, id: \.self) { d in
                let isToday = d == today
                VStack(spacing: 3) {
                    Text(Weekdays.names[d])
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(Fmt.dayNumber(Weekdays.date(of: d, from: refDate)))
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundColor(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color(UIColor(hex: 0x7B1E3A))))
                    if isHoliday(d) {
                        Text(tr("إجازة", "Holiday"))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(isToday ? .white : Theme.orange)
                    }
                }
                .foregroundColor(isToday ? .white : Theme.fg)
                .frame(width: side)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isToday ? Theme.deepBrown : Color.clear)
                )
            }
        }
    }

    private func periodLabel(_ n: Int, _ slot: SchoolSettings.Slot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tr("الحصة \(Fmt.n(n))", "Period \(Fmt.n(n))"))
                .font(.caption.weight(.semibold))
                .foregroundColor(Theme.fg)
            Text(Fmt.range(slot.start, slot.end))
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundColor(Color(UIColor(hex: 0x1D6B48)))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: labelWidth, alignment: .leading)
    }

    /// صف الفسحة: اسمها ووقتها في عمود الحصص، وكوب قهوة في عمود اليوم الحالي فقط.
    private func breakLine(_ b: SchoolSettings.Slot, days: [Int], today: Int, side: CGFloat) -> some View {
        HStack(spacing: spacing) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("الفسحة", "Break"))
                    .font(.caption.weight(.semibold))
                    .foregroundColor(Theme.fg)
                Text(Fmt.range(b.start, b.end))
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundColor(Color(UIColor(hex: 0x1F4E8C)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: labelWidth, alignment: .leading)
            ForEach(days, id: \.self) { d in
                Group {
                    if d == today {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Color(UIColor(hex: 0x1F4E8C)))
                    } else {
                        Color.clear
                    }
                }
                .frame(width: side, height: 30)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// صفوف الحصص (رقم الحصة = الموضع + ١).
    private func periodRows(_ rows: [(offset: Int, element: SchoolSettings.Slot)], days: [Int], today: Int,
                            now: Int, side: CGFloat) -> some View {
        ForEach(rows, id: \.offset) { i, slot in
            HStack(spacing: spacing) {
                periodLabel(i + 1, slot)
                ForEach(days, id: \.self) { d in
                    cell(day: d, period: i + 1, w: side, h: side,
                         isNow: d == today && slot.start <= now && now < slot.end)
                        .opacity(isHoliday(d) ? 0.4 : 1)
                }
            }
        }
    }

    /// إطار عمود اليوم الحالي خلف مجموعة من الصفوف.
    @ViewBuilder
    private func todayBox(days: [Int], today: Int, side: CGFloat) -> some View {
        if let idx = days.firstIndex(of: today) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.deepBrown.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.deepBrown, lineWidth: 2)
                )
                .frame(width: side + 8)
                .frame(maxHeight: .infinity)
                .padding(.vertical, -5)
                .padding(.leading, labelWidth + spacing + CGFloat(idx) * (side + spacing) - 4)
        }
    }

    @ViewBuilder
    private func cell(day: Int, period: Int, w: CGFloat, h: CGFloat, isNow: Bool) -> some View {
        let item = store.item(day: day, period: period)
        if item == nil && period > store.settings.periodCount(on: day) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(UIColor(hex: 0xD8D5D0)))
                .frame(width: w, height: h)
                .accessibilityLabel(tr("\(Weekdays.names[day]) لا توجد حصة \(Fmt.n(period))", "\(Weekdays.names[day]) no lesson \(Fmt.n(period))"))
        } else {
        Button { onTap(day, period) } label: {
            ZStack {
                if let item = item {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(item.color.soft)
                    VStack(spacing: 2) {
                        Text(item.title)
                            .font(.system(.footnote, design: .rounded).weight(.bold))
                            .foregroundColor(item.color.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.6)
                        if item.className != nil && store.settings.subjects.count > 1 && store.settings.subjects.contains(item.subject) {
                            Text(item.subject)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(item.color.ink.opacity(0.8))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .padding(4)
                    // مكان شريط الحالة تحت الاسم.
                    .padding(.bottom, prepared(day, period) == nil ? 0 : 4)
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.line, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                }
            }
            .frame(width: w, height: h)
            .overlay(alignment: .bottom) {
                if item != nil, let p = prepared(day, period) {
                    (p ? Theme.green : Theme.orange).frame(height: 5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if item != nil, recorded(day, period) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.green)
                        .background(Circle().fill(Theme.surface).padding(1))
                        .offset(x: Lang.en ? 4 : -4, y: -4)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isNow ? Theme.orange : Color.clear, lineWidth: 2.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("\(Weekdays.names[day]) الحصة \(period)", "\(Weekdays.names[day]) period \(period)") + (item.map { " \($0.title)" } ?? "")
                            + (item == nil ? "" : prepared(day, period).map { $0 ? tr("، محضّرة", ", prepared") : tr("، غير محضّرة", ", not prepared") } ?? "")
                            + (item != nil && recorded(day, period) ? tr("، مرصودة", ", attendance taken") : ""))
        }
    }
}
