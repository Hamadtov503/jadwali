import Foundation
import UserNotifications

/// أزرار الإشعارات: «نعم، الجميع حاضر» و«تحديد الغائبين» في إشعار الحصة، و«نعم» و«مراجعة الدروس» في إشعار مساء الخميس.
/// كلها تفتح التطبيق (iOS لا يُبقي صفحة مدرستي تعمل والتطبيق مغلق)، ولا يُحفظ شيء بلا ضغطة من المعلم.
@MainActor
final class NoticeAction: ObservableObject {
    static let shared = NoticeAction()
    nonisolated static let attendance = "attendance"
    nonisolated static let weekPrep = "weekPrep"
    private nonisolated static let yes = "yes"
    private nonisolated static let review = "review"

    struct Week: Equatable {
        let sunday: Date
        /// يبدأ التحضير مباشرة («نعم»)، أو تُعرض الدروس للمراجعة.
        let run: Bool
    }

    enum Request: Equatable {
        case lesson(UUID, allPresent: Bool)
        case week(Week)
    }

    /// ما ضغطه المعلم، تأخذه `RootView` وتفتح شاشته.
    @Published var request: Request?

    nonisolated static func registerButtons(_ center: UNUserNotificationCenter) {
        func button(_ id: String, _ title: String) -> UNNotificationAction {
            UNNotificationAction(identifier: id, title: title, options: [.foreground])
        }
        center.setNotificationCategories([
            UNNotificationCategory(identifier: attendance,
                                   actions: [button(yes, tr("نعم، احفظ الجميع حاضرين", "Yes, save everyone as present")),
                                             button(review, tr("تحديد الغائبين", "Mark absentees"))],
                                   intentIdentifiers: []),
            UNNotificationCategory(identifier: weekPrep,
                                   actions: [button(yes, tr("نعم، حضّر واحفظ", "Yes, prepare and save")),
                                             button(review, tr("مراجعة الدروس", "Review lessons"))],
                                   intentIdentifiers: []),
        ])
    }

    /// الضغط على الإشعار نفسه = المراجعة. إشعار حصة من يوم سابق لا يفتح شيئًا.
    func handle(category: String, action: String, info: [AnyHashable: Any]) {
        guard UserRole.current == .teacher, action != UNNotificationDismissActionIdentifier,
              let t = info["day"] as? Double else { return }
        let day = Date(timeIntervalSince1970: t)
        if category == Self.attendance, Weekdays.calendar.isDateInToday(day),
           let id = (info["item"] as? String).flatMap(UUID.init) {
            if action == Self.yes { BackgroundWork.shared.hold(120) }
            request = .lesson(id, allPresent: action == Self.yes)
        } else if category == Self.weekPrep, day.addingTimeInterval(5 * 86400) > Date() {
            if action == Self.yes { BackgroundWork.shared.hold(120) }
            request = .week(Week(sunday: day, run: action == Self.yes))
        }
    }
}
