import Foundation
import UserNotifications

/// يجدول إشعارات قبل بداية الحصة ونهايتها بـ٥ دقائق، وتذكير المعلم بأخذ الغياب بعد بدئها بدقيقة،
/// لأيام الدراسة الفعلية فقط.
final class Notifier {
    static let shared = Notifier()
    private let center = UNUserNotificationCenter.current()
    private let lead = 5
    /// النظام لا يحتفظ بأكثر من 64 إشعارًا مجدولًا.
    private let limit = 60

    func requestPermission(_ done: @escaping (Bool) -> Void) {
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { done(granted) }
        }
    }

    private struct Event {
        let weekday: Int   // 0 = الأحد
        let minute: Int    // دقائق منذ منتصف الليل
        let title: String
        let body: String
        /// حصة تذكير الغياب (لأزرار الإشعار).
        var item: ClassItem? = nil
        /// سؤال ثانٍ بعد ٥ دقائق للحصة التي لم تُرصد.
        var late = false
    }

    private static let doneKey = "attendanceDone"

    private func lateID(_ item: ClassItem, _ day: Date) -> String {
        "late-\(item.id.uuidString)-\(Int(day.timeIntervalSince1970))"
    }

    /// رُصدت حصة اليوم: يُلغى السؤال الثاني عنها ولا يُجدول من جديد.
    func attendanceDone(_ item: ClassItem) {
        let id = lateID(item, Weekdays.calendar.startOfDay(for: Date()))
        var done = UserDefaults.standard.stringArray(forKey: Self.doneKey) ?? []
        if !done.contains(id) { done.append(id) }
        UserDefaults.standard.set(Array(done.suffix(20)), forKey: Self.doneKey)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    func reschedule(items: [ClassItem], settings: SchoolSettings, isExample: Bool) {
        center.removeAllPendingNotificationRequests()
        NoticeAction.registerButtons(center)
        let teacher = UserRole.current == .teacher
        let attendance = settings.notifyAttendance && teacher
        if !isExample, teacher, settings.notifyWeekPrep { scheduleWeekPrep() }
        guard !isExample, settings.notifyStart || settings.notifyEnd || attendance else { return }

        var events: [Event] = []
        let byDay = Dictionary(grouping: items, by: \.weekday)
        for (day, list) in byDay {
            let sorted = list.sorted { $0.start < $1.start }
            for (i, item) in sorted.enumerated() {
                let next = i + 1 < sorted.count ? sorted[i + 1] : nil
                // نهاية حصة تليها حصة مباشرة: إشعار واحد يجمع الاثنين.
                let backToBack = next.map { $0.start == item.end } ?? false

                if settings.notifyStart {
                    let prevEndsHere = i > 0 && sorted[i - 1].end == item.start
                    if !(prevEndsHere && settings.notifyEnd) {
                        events.append(Event(weekday: day, minute: item.start - lead,
                                            title: tr("تبدأ حصتك بعد \(Fmt.n(lead)) دقائق", "Your lesson starts in \(Fmt.n(lead)) minutes"),
                                            body: describe(item)))
                    }
                }
                if attendance {
                    events.append(Event(weekday: day, minute: item.start + 1,
                                        title: tr("هل الجميع حاضر؟", "Is everyone present?"),
                                        body: describe(item), item: item))
                    events.append(Event(weekday: day, minute: item.start + 6,
                                        title: tr("لم يُرصد حضور الحصة بعد. هل الجميع حاضر؟", "Attendance isn't taken yet. Is everyone present?"),
                                        body: describe(item), item: item, late: true))
                }
                if settings.notifyEnd {
                    if backToBack, let n = next, settings.notifyStart {
                        events.append(Event(weekday: day, minute: item.end - lead,
                                            title: tr("تنتهي حصتك بعد \(Fmt.n(lead)) دقائق", "Your lesson ends in \(Fmt.n(lead)) minutes"),
                                            body: tr("\(item.title)، وتليها \(describe(n))", "\(item.title), followed by \(describe(n))")))
                    } else {
                        events.append(Event(weekday: day, minute: item.end - lead,
                                            title: tr("تنتهي حصتك بعد \(Fmt.n(lead)) دقائق", "Your lesson ends in \(Fmt.n(lead)) minutes"),
                                            body: item.title))
                    }
                }
            }
        }

        // إشعارات بتاريخ محدد للأيام القادمة، تتخطى الإجازات الرسمية وما بعد نهاية العام.
        // تُعاد جدولتها عند كل فتح للتطبيق أو حفظ.
        let cal = Weekdays.calendar
        let now = Date()
        let today = cal.startOfDay(for: now)
        var count = 0
        let done = Set(UserDefaults.standard.stringArray(forKey: Self.doneKey) ?? [])
        outer: for offset in 0..<21 {
            guard let date = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            guard SchoolCalendar.isStudyDay(date) else { continue }
            if settings.isRest(date) { continue }
            let wd = Weekdays.weekday(of: date)
            for e in events.filter({ $0.weekday == wd && $0.minute >= 0 }).sorted(by: { $0.minute < $1.minute }) {
                guard let fire = cal.date(byAdding: .minute, value: e.minute, to: date), fire > now else { continue }
                var id = "class-\(count)"
                if e.late, let item = e.item {
                    // لليوم وغدٍ فقط، حتى يتسع حد iOS لبقية الأيام.
                    id = lateID(item, date)
                    if offset > 1 || done.contains(id) { continue }
                }
                let content = UNMutableNotificationContent()
                content.title = e.title
                content.body = e.body
                content.sound = .default
                if let item = e.item {
                    content.categoryIdentifier = NoticeAction.attendance
                    content.userInfo = ["item": item.id.uuidString, "day": date.timeIntervalSince1970]
                }
                let dc = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                let trigger = UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                count += 1
                if count >= limit { break outer }
            }
        }
    }

    /// مساء كل خميس (٧:٠٠) في الأسابيع الثلاثة القادمة، إن كان الأسبوع الذي يليه فيه دراسة.
    private func scheduleWeekPrep() {
        let cal = Weekdays.calendar
        for n in 0..<3 {
            guard let ref = cal.date(byAdding: .day, value: 7 * n, to: Date()),
                  let fire = cal.date(byAdding: .hour, value: 19, to: Weekdays.date(of: 4, from: ref)), fire > Date(),
                  let sunday = cal.date(byAdding: .day, value: 7, to: Weekdays.date(of: 0, from: ref)),
                  (0..<5).contains(where: { cal.date(byAdding: .day, value: $0, to: sunday).map(SchoolCalendar.isStudyDay) == true })
            else { continue }
            let content = UNMutableNotificationContent()
            content.title = tr("تحضير الأسبوع القادم في مدرستي؟", "Prepare next week in Madrasati?")
            content.body = SchoolCalendar.weekTitle(for: sunday).title + " · " + SchoolCalendar.weekTitle(for: sunday).sub
            content.sound = .default
            content.categoryIdentifier = NoticeAction.weekPrep
            content.userInfo = ["day": sunday.timeIntervalSince1970]
            let dc = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            center.add(UNNotificationRequest(identifier: "week-\(n)", content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)))
        }
    }

    private func describe(_ item: ClassItem) -> String {
        var parts = [item.title]
        if let p = item.period { parts.append(tr("الحصة \(Fmt.n(p))", "Period \(Fmt.n(p))")) }
        if !item.room.isEmpty { parts.append(item.room) }
        return parts.joined(separator: " · ")
    }
}
