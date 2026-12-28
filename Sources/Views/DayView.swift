import SwiftUI

struct DayView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var madrasati = Madrasati.shared
    @Binding var selectedDay: Int
    var onCalendar: () -> Void = {}
    var onAttendance: () -> Void = {}
    /// الضغط على حصة اليوم: تحضيرها في مدرستي.
    var onLesson: (ClassItem) -> Void = { _ in }
    /// زر بعد آخر حصة اليوم: إرسال الغياب إلى WE CAN.
    var onSendAbsences: () -> Void = {}
    @State private var forward = true
    /// الطالب لا يرى شيئًا من مدرستي ولا WE CAN.
    @AppStorage(UserRole.key) private var roleRaw = ""
    private var isTeacher: Bool { UserRole(rawValue: roleRaw) != .student }
    @State private var weekOffset = 0

    /// تاريخ مرجعي داخل الأسبوع المعروض.
    private var refDate: Date {
        Weekdays.calendar.date(byAdding: .day, value: 7 * weekOffset, to: Date()) ?? Date()
    }

    /// السحب لليمين يأتي بالأسبوع التالي، ولليسار بالسابق (مثل صفحة الأسبوع).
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
            withAnimation(Self.slide) { weekOffset += delta }
        }
    }

    private func backToThisWeek() {
        forward = weekOffset < 0
        DispatchQueue.main.async {
            withAnimation(Self.slide) {
                weekOffset = 0
                selectedDay = Weekdays.weekday(of: Date())
            }
        }
    }

    private static let slide = Animation.spring(response: 0.45, dampingFraction: 0.88)

    /// يغيّر اليوم بحركة انزلاق في اتجاه اليوم الجديد.
    private var dayBinding: Binding<Int> {
        Binding(
            get: { selectedDay },
            set: { new in
                guard new != selectedDay else { return }
                forward = new > selectedDay
                DispatchQueue.main.async {
                    withAnimation(Self.slide) { selectedDay = new }
                }
            }
        )
    }

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 30)) { context in
            // اليوم الحالي يُميَّز فقط في الأسبوع الحالي.
            let today = weekOffset == 0 ? Weekdays.weekday(of: context.date) : -1
            let now = Weekdays.minutes(of: context.date)
            let items = store.classes(on: selectedDay)
            let isToday = selectedDay == today
            let shownDate = Weekdays.date(of: selectedDay, from: refDate)
            let holiday = SchoolCalendar.holiday(on: shownDate)
            // يوم غياب المعلم: راحة بلا تنبيهات.
            let resting = store.settings.isRest(shownDate)
            // الغياب يُختار لليوم المعروض إن كان يوم دراسة اليوم أو بعده.
            let canRest = resting || (holiday == nil && store.isSchoolDay(selectedDay)
                && Weekdays.calendar.startOfDay(for: shownDate) >= Weekdays.calendar.startOfDay(for: context.date))

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: 10) {
                        WeekCaption(date: Weekdays.date(of: selectedDay, from: refDate))
                        Button(action: onCalendar) {
                            Image(systemName: "calendar")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(Theme.fg)
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(Theme.surface2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("التقويم الدراسي", "School calendar"))
                        if isTeacher {
                        Button(action: onAttendance) {
                            // الشعار بخلفية شفافة، على دائرة بلون الزرين بجانبه.
                            Image("MadrasatiLogo")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 32, height: 32)
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(Theme.surface2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("مدرستي", "Madrasati"))
                        }
                        Button { withAnimation(.easeInOut(duration: 0.2)) { store.toggleRest(on: shownDate) } } label: {
                            Image(systemName: resting ? "bell.slash.fill" : "bell.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(resting ? .white : Theme.fg)
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(resting ? Color.red : Theme.surface2))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canRest)
                        .opacity(canRest ? 1 : 0.4)
                        .accessibilityLabel(resting ? tr("إلغاء الغياب", "Cancel absence") : tr("غياب هذا اليوم", "Absent this day"))
                    }
                    ZStack {
                        DayStrip(selectedDay: dayBinding, today: today, ref: refDate)
                            .id(weekOffset)
                            .transition(.asymmetric(
                                insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
                    }

                    ZStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 16) {
                    if isToday && holiday == nil && !resting {
                        AlertBanners(items: items, now: now)
                    }
                    if resting && holiday == nil && store.isSchoolDay(selectedDay) {
                        VStack(spacing: 10) {
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: 38))
                                .foregroundColor(Theme.orange)
                            Text(isToday ? tr("راحة اليوم", "Day off today") : tr("راحة", "Day off"))
                                .font(.system(.title3, design: .rounded).weight(.semibold))
                                .foregroundColor(Theme.fg)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .card()
                    } else if let h = holiday {
                        VStack(spacing: 10) {
                            Image(systemName: "beach.umbrella.fill")
                                .font(.system(size: 38))
                                .foregroundColor(Theme.orange)
                            Text(h.name)
                                .font(.system(.title3, design: .rounded).weight(.semibold))
                                .foregroundColor(Theme.fg)
                            Text(SchoolCalendar.rangeText(h))
                                .font(.subheadline)
                                .foregroundColor(Theme.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .card()
                    } else if items.isEmpty && !store.isSchoolDay(selectedDay) {
                        VStack(spacing: 12) {
                            Image(systemName: "sun.max.fill")
                                .font(.system(size: 40))
                                .foregroundColor(Theme.orange)
                            Text(tr("إجازة نهاية الأسبوع", "Weekend"))
                                .font(.system(.title3, design: .rounded).weight(.semibold))
                                .foregroundColor(Theme.fg)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .card()
                    } else {
                    SummaryCard(items: items, isToday: isToday, now: now, day: selectedDay)

                    if items.isEmpty {
                        Text(isToday ? tr("لا توجد حصص اليوم", "No lessons today") : tr("لا توجد حصص يوم \(Weekdays.names[selectedDay])", "No lessons on \(Weekdays.names[selectedDay])"))
                            .font(.system(.headline, design: .rounded))
                            .foregroundColor(Theme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                            .card()
                    } else {
                        VStack(spacing: 8) {
                            ForEach(items) { item in
                                let row = ClassRow(item: item,
                                                   state: rowState(start: item.start, end: item.end, isToday: isToday, now: now),
                                                   now: now,
                                                   done: isTeacher && !store.isExample
                                                       && (item.period.map { madrasati.isRecorded(Weekdays.date(of: selectedDay, from: refDate), $0) } == true
                                                           || (isToday && madrasati.todaysLesson(for: item).map { madrasati.isRecorded($0) } == true)),
                                                   prepared: isTeacher && !store.isExample
                                                       ? madrasati.isPrepared(Weekdays.date(of: selectedDay, from: refDate), item.period) : nil)
                                if isToday && isTeacher && !store.isExample {
                                    Button { onLesson(item) } label: { row }
                                        .buttonStyle(.plain)
                                        .accessibilityHint(tr("تحضير الحصة في مدرستي", "Take attendance in Madrasati"))
                                } else {
                                    row
                                }
                            }
                            if isToday && isTeacher && !store.isExample, let last = items.map(\.end).max(), now >= last {
                                Button(action: onSendAbsences) {
                                    Label(WeCan.sentToday() ? tr("تم إرسال الغياب · إعادة الإرسال", "Absences sent · Send again") : tr("إرسال الغياب إلى WE CAN", "Send absences to WE CAN"),
                                          systemImage: WeCan.sentToday() ? "checkmark.circle.fill" : "paperplane.fill")
                                        .font(.system(.headline, design: .rounded))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 54)
                                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .fill(WeCan.sentToday() ? Theme.green : Theme.deepBrown))
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 6)
                            }
                        }
                    }
                    }
                    }
                    .id("\(weekOffset)-\(selectedDay)")
                    .transition(.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .simultaneousGesture(swipe)
        }
    }

    private func rowState(start: Int, end: Int, isToday: Bool, now: Int) -> ClassRow.RowState {
        guard isToday else { return .upcoming }
        if now >= end { return .past }
        if now >= start { return .now }
        return .upcoming
    }
}

// MARK: - Day strip

struct DayStrip: View {
    @EnvironmentObject var store: Store
    @Binding var selectedDay: Int
    let today: Int
    var ref: Date = Date()
    @Namespace private var ns

    private var days: [Int] {
        Array(0..<7)
    }

    var body: some View {
        HStack(spacing: 5) {
            ForEach(days, id: \.self) { d in
                let selected = d == selectedDay
                let colors = store.classes(on: d).prefix(4).map(\.color)
                Button {
                    selectedDay = d
                } label: {
                    VStack(spacing: 3) {
                        Text(Weekdays.names[d])
                            .font(.caption.weight(d == today ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .foregroundColor(selected ? Color.white.opacity(0.85) : (d == today ? SubjectColor.orange.ink : Theme.muted))
                        Text(Fmt.dayNumber(Weekdays.date(of: d, from: ref)))
                            .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundColor(selected ? .white : Theme.fg)
                        HStack(spacing: 3) {
                            ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                                Circle()
                                    .fill(selected ? Color.white.opacity(0.9) : c.main)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .frame(height: 6)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.surface)
                            if selected {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Theme.deepBrown)
                                    .matchedGeometryEffect(id: "selectedDay", in: ns)
                            }
                        }
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Summary

struct SummaryCard: View {
    let items: [ClassItem]
    let isToday: Bool
    let now: Int
    let day: Int

    private var lines: (label: String, title: String, detail: String) {
        guard let first = items.first, let last = items.last else {
            return (isToday ? tr("اليوم", "Today") : Weekdays.names[day], tr("لا توجد حصص", "No lessons"), "")
        }
        guard isToday else {
            return (Weekdays.names[day], tr("الحصة الأولى: \(first.title)", "First lesson: \(first.title)"),
                    tr("من \(Fmt.time(first.start)) إلى \(Fmt.time(last.end))", "From \(Fmt.time(first.start)) to \(Fmt.time(last.end))"))
        }
        let current = items.first { $0.start <= now && now < $0.end }
        let next = items.first { $0.start > now }
        if let c = current {
            var detail = tr("تنتهي بعد \(Fmt.duration(c.end - now))", "Ends in \(Fmt.duration(c.end - now))")
            if let n = next { detail += tr(" · تليها \(n.title)", " · then \(n.title)") }
            return (tr("الحصة الحالية", "Current lesson"), c.title, detail)
        }
        if let n = next {
            var detail = tr("تبدأ بعد \(Fmt.duration(n.start - now)) · \(Fmt.time(n.start))", "Starts in \(Fmt.duration(n.start - now)) · \(Fmt.time(n.start))")
            if !n.room.isEmpty { detail += " · \(n.room)" }
            return (tr("الحصة التالية", "Next lesson"), n.title, detail)
        }
        return (tr("اليوم", "Today"), tr("انتهت حصص اليوم", "Today's lessons are over"), tr("انتهت آخر حصة الساعة \(Fmt.time(last.end))", "The last lesson ended at \(Fmt.time(last.end))"))
    }

    var body: some View {
        let l = lines
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(l.label)
                    .font(.caption)
                    .foregroundColor(Theme.muted)
                Text(l.title)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundColor(Theme.fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !l.detail.isEmpty {
                    Text(l.detail)
                        .font(.subheadline)
                        .foregroundColor(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle().fill(Theme.line).frame(width: 1, height: 44)

            VStack(spacing: 2) {
                Text(Fmt.n(items.count))
                    .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundColor(Theme.fg)
                Text(items.count == 1 ? tr("حصة", "lesson") : tr("حصص", "lessons"))
                    .font(.caption)
                    .foregroundColor(Theme.muted)
            }
            .frame(width: 64)
        }
        .padding(16)
        .card()
    }
}

// MARK: - Rows

/// شكل موحّد لكل صف: رقم الحصة، ثم المحتوى، ثم الوقت.
struct RowLayout<Badge: View, Content: View>: View {
    let start: Int
    let end: Int
    var timeColor: Color = Theme.muted
    var height: CGFloat = 64
    @ViewBuilder var badge: Badge
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 12) {
            badge
                .frame(width: 36, height: 36)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(Fmt.range(start, end))
                .font(.footnote.weight(.medium).monospacedDigit())
                .foregroundColor(timeColor)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: height)
    }
}

struct NowTag: View {
    var body: some View {
        Text(tr("الآن", "Now"))
            .font(.caption2.weight(.bold))
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(Theme.orange))
    }
}

struct ClassRow: View {
    enum RowState { case past, now, upcoming }

    let item: ClassItem
    let state: RowState
    let now: Int
    /// حُضّرت في مدرستي اليوم.
    var done = false
    /// الدرس مُعدّ في مدرستي (nil: غير معروف).
    var prepared: Bool? = nil

    var body: some View {
        Group {
            VStack(spacing: 0) {
                RowLayout(start: item.start, end: item.end, timeColor: state == .now ? item.color.ink : Theme.muted) {
                    Group {
                        if let p = item.period {
                            Text(Fmt.n(p))
                                .font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit())
                        } else {
                            Image(systemName: "clock")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .foregroundColor(state == .now ? .white : item.color.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(state == .now ? item.color.main : item.color.soft)
                    )
                } content: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.title)
                                .font(.system(.headline, design: .rounded))
                                .foregroundColor(Theme.fg)
                                .lineLimit(1)
                            if state == .now { NowTag() }
                            if done {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(Theme.green)
                                    .accessibilityLabel(tr("تم التحضير", "Attendance taken"))
                            }
                            if let p = prepared {
                                Image(systemName: "doc.text.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(p ? Theme.green : Theme.orange)
                                    .accessibilityLabel(p ? tr("الدرس محضّر", "Lesson prepared") : tr("الدرس غير محضّر", "Lesson not prepared"))
                            }
                        }
                        let meta = item.meta(knownSubjects: Store.shared.settings.subjects)
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.caption)
                                .foregroundColor(Theme.muted)
                                .lineLimit(1)
                        }
                    }
                }
                if state == .now {
                    let progress = CGFloat(now - item.start) / CGFloat(max(item.duration, 1))
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.surface2)
                            Capsule().fill(item.color.main)
                                .frame(width: geo.size.width * min(max(progress, 0), 1))
                        }
                    }
                    .frame(height: 4)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                }
            }
            .background(state == .now ? item.color.soft : Theme.surface)
            .overlay(alignment: .leading) {
                Rectangle().fill(item.color.main).frame(width: 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .shadow(color: Color.black.opacity(state == .past ? 0 : 0.05), radius: 10, x: 0, y: 4)
        }
        .opacity(state == .past ? 0.55 : 1)
    }
}

// MARK: - Banners

/// تنبيهات قبل نهاية الحصة الحالية أو بداية الحصة القادمة بـ٥ دقائق.
struct AlertBanners: View {
    let items: [ClassItem]
    let now: Int

    var body: some View {
        let current = items.first { $0.start <= now && now < $0.end }
        let next = items.first { $0.start > now }
        let ending = current.flatMap { c in c.end - now <= 5 ? c : nil }
        let starting = next.flatMap { n in n.start - now <= 5 ? n : nil }

        if ending != nil || starting != nil {
            VStack(spacing: 8) {
                if let c = ending {
                    banner(icon: "hourglass.bottomhalf.filled",
                           text: tr("تنتهي حصتك مع \(c.title) بعد \(Self.minutes(c.end - now))", "Your \(c.title) lesson ends in \(Self.minutes(c.end - now))"),
                           color: c.color)
                }
                if let n = starting {
                    banner(icon: "bell.fill",
                           text: tr("تبدأ حصتك مع \(n.title) بعد \(Self.minutes(n.start - now))", "Your \(n.title) lesson starts in \(Self.minutes(n.start - now))"),
                           color: n.color)
                }
            }
        }
    }

    private func banner(icon: String, text: String, color: SubjectColor) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.white.opacity(0.22)))
            Text(text)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .card(color.main)
    }

    static func minutes(_ m: Int) -> String {
        switch m {
        case ...0: return tr("أقل من دقيقة", "less than a minute")
        case 1: return tr("دقيقة", "1 minute")
        case 2: return tr("دقيقتين", "2 minutes")
        case 3...10: return tr("\(Fmt.n(m)) دقائق", "\(Fmt.n(m)) minutes")
        default: return tr("\(Fmt.n(m)) دقيقة", "\(Fmt.n(m)) minutes")
        }
    }
}

/// «الأسبوع ١٣» وتحته الفصل وتاريخ الأسبوع، مثل رأس صفحة الأسبوع.
struct WeekCaption: View {
    let date: Date

    var body: some View {
        let (title, sub) = SchoolCalendar.weekTitle(for: date)
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(.headline, design: .rounded))
                .foregroundColor(Theme.onBg)
            Text(sub)
                .font(.caption)
                .foregroundColor(Theme.onBg.opacity(0.65))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
