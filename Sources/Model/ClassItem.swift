import Foundation

enum SubjectColor: String, Codable, CaseIterable, Identifiable {
    case green, orange, blue, purple, pink, teal, red, yellow
    case indigo, brown, mint, lime, navy, maroon, sky, gray
    var id: String { rawValue }
    var title: String {
        switch self {
        case .green: return tr("أخضر", "Green")
        case .orange: return tr("برتقالي", "Orange")
        case .blue: return tr("أزرق", "Blue")
        case .purple: return tr("بنفسجي", "Purple")
        case .pink: return tr("وردي", "Pink")
        case .teal: return tr("فيروزي", "Turquoise")
        case .red: return tr("أحمر", "Red")
        case .yellow: return tr("ذهبي", "Gold")
        case .indigo: return tr("نيلي", "Indigo")
        case .brown: return tr("بني", "Brown")
        case .mint: return tr("نعناعي", "Mint")
        case .lime: return tr("ليموني", "Lime")
        case .navy: return tr("كحلي", "Navy")
        case .maroon: return tr("عنابي", "Maroon")
        case .sky: return tr("سماوي", "Sky")
        case .gray: return tr("رمادي", "Gray")
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SubjectColor(rawValue: raw) ?? .blue
    }
}

/// فصل يدرّسه المعلم، وله لون.
struct SchoolClass: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var color: SubjectColor
}

/// حصة أسبوعية متكررة.
struct ClassItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var subject: String
    /// 0 = الأحد … 6 = السبت
    var weekday: Int
    /// دقائق منذ منتصف الليل
    var start: Int
    var end: Int
    var room: String = ""
    var teacher: String = ""
    var color: SubjectColor = .blue
    /// رقم الحصة (يبدأ من 1). nil = وقت مخصص.
    var period: Int? = nil
    /// الفصل المرتبط بالحصة.
    var classID: UUID? = nil
    var className: String? = nil

    var duration: Int { end - start }
    /// العنوان الرئيسي: اسم الفصل إن وُجد، وإلا المادة.
    var title: String {
        if let c = className, !c.isEmpty { return c }
        return subject
    }
    /// السطر الثاني: المادة (إن كان العنوان فصلًا) ثم القاعة والمعلم.
    var meta: String { meta(knownSubjects: nil) }

    /// مثل `meta`، لكن المادة تظهر فقط إن كانت من مواد الإعدادات (لا أسماء الدروس من مدرستي).
    func meta(knownSubjects: [String]?) -> String {
        let hasClass = !(className ?? "").isEmpty
        let showSubject = hasClass && (knownSubjects?.contains(subject) ?? true)
        return [showSubject ? subject : "", room, teacher].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    func overlaps(_ other: ClassItem) -> Bool {
        weekday == other.weekday && start < other.end && other.start < end
    }
}

/// إعدادات اليوم الدراسي.
struct SchoolSettings: Codable, Equatable {
    var dayStart = 7 * 60
    var periodsPerDay = 7
    var periodLength = 45
    var passing = 0
    var hasBreak = true
    var breakAfter = 3
    var breakLength = 25
    var schoolDays: [Int] = [0, 1, 2, 3, 4]
    var subjects: [String] = []
    var classes: [SchoolClass] = []
    /// عدد الحصص في يوم معيّن إن كان أقل من العدد العام (المفتاح: رقم اليوم).
    var dayPeriods: [String: Int] = [:]
    var notifyStart = false
    var notifyEnd = false
    /// تذكير المعلم بأخذ الغياب بعد بدء الحصة بدقيقة.
    var notifyAttendance = false
    /// سؤال المعلم مساء الخميس عن تحضير الأسبوع القادم في مدرستي.
    var notifyWeekPrep = false
    /// أيام غياب المعلم (بداية كل يوم): راحة في صفحة اليوم وبلا تنبيهات. تُحذف الأيام الماضية.
    var restDays: [Date] = []
    /// التوقيت المختار. القيم أعلاه (بداية الدوام ومدة الحصة وما بين الحصص والفسحة) هي توقيته،
    /// والتوقيت الآخر محفوظ في `summer` أو `winter` حتى يُختار.
    var season: Season = .summer
    var summer: Timing? = nil
    var winter: Timing? = nil

    /// هذا اليوم يوم غياب (راحة).
    func isRest(_ date: Date) -> Bool {
        restDays.contains(Weekdays.calendar.startOfDay(for: date))
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case dayStart, periodsPerDay, periodLength, passing, hasBreak, breakAfter, breakLength
        case schoolDays, subjects, classes, dayPeriods, notifyStart, notifyEnd, notifyAttendance, notifyWeekPrep, restDays
        case season, summer, winter
    }
    /// حقل قديم: الإشعارات موقوفة حتى نهاية يوم (كان زر الغياب يعمل على اليوم الحالي فقط).
    private enum LegacyKeys: String, CodingKey { case pausedUntil }

    /// يقرأ الإعدادات القديمة التي لا تحوي الحقول الجديدة.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SchoolSettings()
        dayStart = try c.decodeIfPresent(Int.self, forKey: .dayStart) ?? d.dayStart
        periodsPerDay = try c.decodeIfPresent(Int.self, forKey: .periodsPerDay) ?? d.periodsPerDay
        periodLength = try c.decodeIfPresent(Int.self, forKey: .periodLength) ?? d.periodLength
        passing = try c.decodeIfPresent(Int.self, forKey: .passing) ?? d.passing
        hasBreak = try c.decodeIfPresent(Bool.self, forKey: .hasBreak) ?? d.hasBreak
        breakAfter = try c.decodeIfPresent(Int.self, forKey: .breakAfter) ?? d.breakAfter
        breakLength = try c.decodeIfPresent(Int.self, forKey: .breakLength) ?? d.breakLength
        // أيام الدراسة ثابتة: الأحد إلى الخميس (الجمعة والسبت إجازة)، ولا تُغيَّر من الإعدادات.
        schoolDays = d.schoolDays
        subjects = try c.decodeIfPresent([String].self, forKey: .subjects) ?? []
        classes = try c.decodeIfPresent([SchoolClass].self, forKey: .classes) ?? []
        dayPeriods = try c.decodeIfPresent([String: Int].self, forKey: .dayPeriods) ?? [:]
        notifyStart = try c.decodeIfPresent(Bool.self, forKey: .notifyStart) ?? false
        notifyEnd = try c.decodeIfPresent(Bool.self, forKey: .notifyEnd) ?? false
        notifyAttendance = try c.decodeIfPresent(Bool.self, forKey: .notifyAttendance) ?? false
        // أول مرة: مفعّل لمن فعّل تنبيه الغياب.
        notifyWeekPrep = try c.decodeIfPresent(Bool.self, forKey: .notifyWeekPrep) ?? notifyAttendance
        let cal = Weekdays.calendar
        let today = cal.startOfDay(for: Date())
        var rest = try c.decodeIfPresent([Date].self, forKey: .restDays) ?? []
        if let p = try decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Date.self, forKey: .pausedUntil),
           cal.startOfDay(for: p) >= today, !rest.contains(cal.startOfDay(for: p)) {
            rest.append(cal.startOfDay(for: p))
        }
        restDays = rest.filter { $0 >= today }
        season = try c.decodeIfPresent(Season.self, forKey: .season) ?? .summer
        summer = try c.decodeIfPresent(Timing.self, forKey: .summer)
        winter = try c.decodeIfPresent(Timing.self, forKey: .winter)
    }

    enum Season: String, Codable, CaseIterable, Hashable {
        case summer, winter
        var title: String { self == .summer ? tr("الصيفي", "Summer") : tr("الشتوي", "Winter") }
        var icon: String { self == .summer ? "sun.max.fill" : "snowflake" }
        /// بداية الدوام الافتراضية: الصيفي ٧:٠٠ والشتوي ٧:١٥.
        var defaultStart: Int { self == .summer ? 7 * 60 : 7 * 60 + 15 }
    }

    /// أوقات الدوام لتوقيت واحد (صيفي أو شتوي).
    struct Timing: Codable, Equatable {
        var dayStart: Int
        var periodLength: Int
        var passing: Int
        var hasBreak: Bool
        var breakAfter: Int
        var breakLength: Int
    }

    /// أوقات التوقيت المختار.
    var timing: Timing {
        get { Timing(dayStart: dayStart, periodLength: periodLength, passing: passing,
                     hasBreak: hasBreak, breakAfter: breakAfter, breakLength: breakLength) }
        set {
            dayStart = newValue.dayStart; periodLength = newValue.periodLength; passing = newValue.passing
            hasBreak = newValue.hasBreak; breakAfter = newValue.breakAfter; breakLength = newValue.breakLength
        }
    }

    /// ينتقل إلى التوقيت الآخر: يحفظ أوقات الحالي، ويأخذ أوقات الجديد المحفوظة، أو أوقات الحالي
    /// ببداية الدوام الافتراضية للجديد إن لم يُضبط من قبل.
    mutating func switchSeason(to new: Season) {
        guard new != season else { return }
        if season == .summer { summer = timing } else { winter = timing }
        if let saved = new == .summer ? summer : winter {
            timing = saved
        } else {
            dayStart = new.defaultStart
        }
        season = new
    }

    /// عدد حصص يوم معيّن.
    func periodCount(on day: Int) -> Int {
        min(dayPeriods[String(day)] ?? periodsPerDay, periodsPerDay)
    }

    func schoolClass(_ id: UUID?) -> SchoolClass? {
        guard let id = id else { return nil }
        return classes.first { $0.id == id }
    }

    /// أول لون لم يُستخدم لفصل بعد.
    var nextClassColor: SubjectColor {
        let used = Set(classes.map(\.color))
        return SubjectColor.allCases.first { !used.contains($0) }
            ?? SubjectColor.allCases[classes.count % SubjectColor.allCases.count]
    }

    typealias Slot = (start: Int, end: Int)

    func periods() -> [Slot] {
        var out: [Slot] = []
        var t = dayStart
        let count = max(periodsPerDay, 1)
        for i in 1...count {
            let end = t + periodLength
            if end > 24 * 60 { break }
            out.append((start: t, end: end))
            t = end
            if i < count {
                t += (hasBreak && i == breakAfter) ? breakLength : passing
            }
        }
        return out
    }

    /// موعد الفسحة إن وُجدت.
    func breakSlot() -> Slot? {
        let p = periods()
        guard hasBreak, breakAfter >= 1, breakAfter < p.count else { return nil }
        return (start: p[breakAfter - 1].end, end: p[breakAfter].start)
    }
}

extension ClassItem {
    static var examples: [ClassItem] {
        let rows: [(String, Int, Int, String, String, SubjectColor)] = [
            (tr("رياضيات", "Math"), 0, 1, tr("قاعة 12", "Room 12"), tr("أ. سالم", "Mr. Salem"), .blue),
            (tr("فيزياء", "Physics"), 0, 2, tr("مختبر 2", "Lab 2"), tr("أ. خالد", "Mr. Khalid"), .green),
            (tr("لغة عربية", "Arabic"), 0, 3, tr("قاعة 12", "Room 12"), tr("أ. ناصر", "Mr. Nasser"), .orange),
            (tr("لغة إنجليزية", "English"), 0, 4, tr("قاعة 7", "Room 7"), tr("أ. فهد", "Mr. Fahad"), .blue),
            (tr("كيمياء", "Chemistry"), 1, 1, tr("مختبر 1", "Lab 1"), tr("أ. عبدالله", "Mr. Abdullah"), .green),
            (tr("رياضيات", "Math"), 1, 2, tr("قاعة 12", "Room 12"), tr("أ. سالم", "Mr. Salem"), .blue),
            (tr("حاسب آلي", "Computer"), 1, 4, tr("معمل الحاسب", "Computer lab"), tr("أ. ماجد", "Mr. Majed"), .orange),
            (tr("أحياء", "Biology"), 2, 1, tr("مختبر 3", "Lab 3"), tr("أ. يوسف", "Mr. Yousef"), .green),
            (tr("لغة عربية", "Arabic"), 2, 2, tr("قاعة 12", "Room 12"), tr("أ. ناصر", "Mr. Nasser"), .orange),
            (tr("رياضيات", "Math"), 2, 4, tr("قاعة 12", "Room 12"), tr("أ. سالم", "Mr. Salem"), .blue),
            (tr("فيزياء", "Physics"), 3, 1, tr("مختبر 2", "Lab 2"), tr("أ. خالد", "Mr. Khalid"), .green),
            (tr("لغة إنجليزية", "English"), 3, 2, tr("قاعة 7", "Room 7"), tr("أ. فهد", "Mr. Fahad"), .blue),
            (tr("تربية بدنية", "P.E."), 3, 3, tr("الصالة", "Gym"), tr("أ. سعد", "Mr. Saad"), .orange),
            (tr("كيمياء", "Chemistry"), 4, 1, tr("مختبر 1", "Lab 1"), tr("أ. عبدالله", "Mr. Abdullah"), .green),
            (tr("لغة عربية", "Arabic"), 4, 2, tr("قاعة 12", "Room 12"), tr("أ. ناصر", "Mr. Nasser"), .orange),
            (tr("رياضيات", "Math"), 4, 4, tr("قاعة 12", "Room 12"), tr("أ. سالم", "Mr. Salem"), .blue),
        ]
        return rows.map {
            ClassItem(subject: $0.0, weekday: $0.1, start: 0, end: 0,
                      room: $0.3, teacher: $0.4, color: $0.5, period: $0.2)
        }
    }
}

enum Weekdays {
    static var names: [String] {
        Lang.en ? ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
                : ["الأحد", "الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]
    }
    static let calendar = Calendar(identifier: .gregorian)

    static func weekday(of date: Date) -> Int {
        calendar.component(.weekday, from: date) - 1
    }

    static func minutes(of date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// تاريخ اليوم المطلوب داخل الأسبوع الحالي (يبدأ الأسبوع بالأحد).
    static func date(of day: Int, from ref: Date = Date()) -> Date {
        let today = calendar.startOfDay(for: ref)
        let offset = day - weekday(of: today)
        return calendar.date(byAdding: .day, value: offset, to: today) ?? today
    }
}
