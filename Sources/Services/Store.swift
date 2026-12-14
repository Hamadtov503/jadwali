import Foundation

/// يحفظ الجدول والإعدادات في Application Support/classes.json على الجهاز.
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var items: [ClassItem] = []
    @Published private(set) var isExample = false
    @Published private(set) var settings = SchoolSettings()

    private struct Saved: Codable {
        var items: [ClassItem]
        var isExample: Bool
        var settings: SchoolSettings?
        var rev: Int?
        var userName: String?
    }

    private let url: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("classes.json")
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            items = saved.items
            isExample = saved.isExample
            settings = saved.settings ?? SchoolSettings()
            // الإصدار السابق كان يضع 5 دقائق بين الحصص افتراضيًا.
            if (saved.rev ?? 1) < 2 { settings.passing = 0 }
            // الأسماء المحفوظة بأرقام إنجليزية تُحوَّل إلى أرقام عربية.
            settings.subjects = settings.subjects.map(Fmt.ar)
            for i in settings.classes.indices { settings.classes[i].name = Fmt.ar(settings.classes[i].name) }
            for i in items.indices {
                items[i].subject = Fmt.ar(items[i].subject)
                items[i].room = Fmt.ar(items[i].room)
                items[i].className = items[i].className.map(Fmt.ar)
            }
            // الجدول التجريبي بلغة التطبيق الحالية.
            if isExample { items = ClassItem.examples }
        } else {
            items = ClassItem.examples
            isExample = true
        }
        reflow()
        save()
    }

    /// زر الغياب في صفحة اليوم: يجعل اليوم المعروض راحة (بلا تنبيهات)، أو يلغي ذلك.
    func toggleRest(on date: Date) {
        let cal = Weekdays.calendar
        let day = cal.startOfDay(for: date)
        let today = cal.startOfDay(for: Date())
        var new = settings
        new.restDays = new.restDays.filter { $0 >= today }
        if let i = new.restDays.firstIndex(of: day) { new.restDays.remove(at: i) } else { new.restDays.append(day) }
        updateSettings(new)
    }

    /// بعد تغيير اللغة: الجدول التجريبي والتنبيهات باللغة الجديدة.
    func languageChanged() {
        if isExample {
            items = ClassItem.examples
            reflow()
            save()
        }
        refreshNotifications()
        objectWillChange.send()
    }

    /// تُستدعى عند فتح التطبيق، لأن الإشعارات مجدولة لأيام محددة قادمة.
    func refreshNotifications() {
        Notifier.shared.reschedule(items: items, settings: settings, isExample: isExample)
    }

    // MARK: - Backup

    /// نسخة احتياطية من الجدول والإعدادات واسم المستخدم.
    func backupData() -> Data? {
        let saved = Saved(items: items, isExample: isExample, settings: settings, rev: 2,
                          userName: UserDefaults.standard.string(forKey: "userName"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        return try? encoder.encode(saved)
    }

    /// يستبدل البيانات الحالية بمحتوى نسخة احتياطية. يرجع false إن كان الملف غير صالح.
    func restore(from data: Data) -> Bool {
        guard let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return false }
        items = saved.items
        isExample = saved.isExample
        settings = saved.settings ?? SchoolSettings()
        if let name = saved.userName { UserDefaults.standard.set(name, forKey: "userName") }
        reflow()
        save()
        return true
    }

    private func save() {
        let saved = Saved(items: items, isExample: isExample, settings: settings, rev: 2, userName: nil)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: url, options: .atomic)
        Notifier.shared.reschedule(items: items, settings: settings, isExample: isExample)
    }

    /// يعيد حساب أوقات الحصص المرتبطة برقم حصة بعد تغيير الإعدادات.
    private func reflow() {
        let slots = settings.periods()
        for i in items.indices {
            guard let n = items[i].period else { continue }
            if n >= 1 && n <= slots.count {
                items[i].start = slots[n - 1].start
                items[i].end = slots[n - 1].end
            } else {
                items[i].period = nil
            }
        }
    }

    // MARK: - Queries

    func classes(on day: Int) -> [ClassItem] {
        items.filter { $0.weekday == day }.sorted { $0.start < $1.start }
    }

    /// أيام الدراسة، مع أي يوم آخر فيه حصص.
    var weekDays: [Int] {
        let days = Set(settings.schoolDays).union(items.map(\.weekday))
        return days.isEmpty ? [0, 1, 2, 3, 4] : days.sorted()
    }

    func isSchoolDay(_ day: Int) -> Bool {
        settings.schoolDays.contains(day)
    }

    var hourRange: (start: Int, end: Int) {
        var starts = items.map(\.start)
        var ends = items.map(\.end)
        if let first = settings.periods().first, let last = settings.periods().last {
            starts.append(first.start)
            ends.append(last.end)
        }
        guard let minStart = starts.min(), let maxEnd = ends.max() else {
            return (7 * 60, 14 * 60)
        }
        let s = minStart / 60 * 60
        var e = Int((Double(maxEnd) / 60).rounded(.up)) * 60
        if e - s < 4 * 60 { e = s + 4 * 60 }
        return (s, min(e, 24 * 60))
    }

    /// أول حصة فارغة في اليوم.
    func freePeriod(on day: Int) -> Int? {
        let taken = classes(on: day)
        for (i, slot) in settings.periods().enumerated() {
            let busy = taken.contains { $0.start < slot.end && slot.start < $0.end }
            if !busy { return i + 1 }
        }
        return nil
    }

    func suggestedStart(on day: Int) -> Int {
        if let last = classes(on: day).last { return min(last.end + settings.passing, 23 * 60) }
        return settings.dayStart
    }

    var nextColor: SubjectColor {
        SubjectColor.allCases[(isExample ? 0 : items.count) % SubjectColor.allCases.count]
    }

    func conflict(with item: ClassItem) -> ClassItem? {
        items.first { $0.id != item.id && $0.overlaps(item) }
    }

    // MARK: - Mutations

    func upsert(_ item: ClassItem) {
        if isExample {
            items = []
            isExample = false
        }
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i] = item
        } else {
            items.append(item)
        }
        save()
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        isExample = false
        save()
    }

    func clearAll() {
        items = []
        isExample = false
        save()
    }

    func updateSettings(_ new: SchoolSettings) {
        settings = new
        // تحديث اسم الفصل ولونه في الحصص المرتبطة به.
        for i in items.indices {
            guard let cid = items[i].classID else { continue }
            if let c = settings.schoolClass(cid) {
                items[i].className = c.name
                items[i].color = c.color
            } else {
                items[i].classID = nil
            }
        }
        reflow()
        save()
    }

    /// يستبدل الجدول بحصص مدرستي. الفصول والمواد الجديدة تُضاف للإعدادات (الفصل بلون جديد)،
    /// ووقت كل حصة من «توقيت الحصص» في الإعدادات حسب رقمها، وإلا فمن وقت مدرستي.
    /// يضبط أوقات التوقيت المختار (صيفي أو شتوي) من أوقات الحصص في مدرستي (StartTime/EndTime لكل حصة برقمها):
    /// مدة الحصة الأكثر تكرارًا، وما بين الحصص من أصغر فرق بين حصتين متتاليتين (حتى ١٠ دقائق)، والفسحة من أكبر فرق
    /// فوق ذلك، وبداية الدوام من أول حصة معروفة. ما لم يظهر في الحصص يبقى كما هو. يرجع true إن تغيّر شيء.
    @discardableResult
    func syncTimes(_ times: [(slot: Int, start: Int, end: Int)]) -> Bool {
        var bySlot: [Int: (start: Int, end: Int)] = [:]
        for t in times where t.slot >= 1 && t.slot <= 12 && t.end > t.start && bySlot[t.slot] == nil {
            bySlot[t.slot] = (t.start, t.end)
        }
        guard let first = bySlot.keys.min(), let firstSlot = bySlot[first] else { return false }
        var s = settings
        var t = s.timing
        var counts: [Int: Int] = [:]
        for v in bySlot.values { counts[v.end - v.start, default: 0] += 1 }
        if let len = counts.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) })?.key,
           (20...120).contains(len) {
            t.periodLength = len
        }
        var gaps: [(after: Int, gap: Int)] = []
        for n in bySlot.keys.sorted() {
            if let a = bySlot[n], let b = bySlot[n + 1] { gaps.append((n, b.start - a.end)) }
        }
        if let p = gaps.map(\.gap).filter({ (0...10).contains($0) }).min() { t.passing = p }
        if let big = gaps.filter({ $0.gap > 10 && $0.gap <= 60 }).max(by: { $0.gap < $1.gap }) {
            t.hasBreak = true
            t.breakAfter = big.after
            t.breakLength = big.gap
        }
        if let last = bySlot.keys.max(), last > s.periodsPerDay { s.periodsPerDay = last }
        var offset = 0
        for n in stride(from: 1, to: first, by: 1) {
            offset += t.periodLength + ((t.hasBreak && n == t.breakAfter) ? t.breakLength : t.passing)
        }
        let start = firstSlot.start - offset
        if (5 * 60...12 * 60).contains(start) { t.dayStart = start }
        if t.breakAfter >= s.periodsPerDay { t.hasBreak = false }
        guard t != s.timing || s.periodsPerDay != settings.periodsPerDay else { return false }
        s.timing = t
        updateSettings(s)
        return true
    }

    func importFromMadrasati(_ lessons: [Madrasati.WeekLesson]) {
        syncTimes(lessons.map { (slot: $0.slot, start: $0.start, end: $0.end) })
        var s = settings
        var imported: [ClassItem] = []
        for l in lessons.sorted(by: { ($0.weekday, $0.slot) < ($1.weekday, $1.slot) }) {
            let className = Fmt.ar(l.className)
            let subject = Self.subjectName(Fmt.ar(l.subject), known: s.subjects)
            var cls: SchoolClass? = nil
            if !className.isEmpty {
                if let c = s.classes.first(where: { $0.name == className }) {
                    cls = c
                } else {
                    let c = SchoolClass(name: className, color: s.nextClassColor)
                    s.classes.append(c)
                    cls = c
                }
            }
            if !subject.isEmpty && !s.subjects.contains(subject) { s.subjects.append(subject) }
            imported.append(ClassItem(subject: subject, weekday: l.weekday, start: l.start, end: l.end,
                                      color: cls?.color ?? .blue, period: l.slot,
                                      classID: cls?.id, className: cls?.name))
        }
        settings = s
        items = imported
        isExample = false
        reflow()
        save()
    }

    /// اسم المادة فقط من حقل مدرستي، دون اسم الدرس.
    /// إن كانت للمعلم مواد في الإعدادات تُستخدم هي (المطابقة، أو الوحيدة)؛ وإلا يؤخذ الجزء الأول قبل الفاصل.
    static func subjectName(_ raw: String, known: [String]) -> String {
        let r = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !r.isEmpty else { return "" }
        var base = r
        for sep in [" - ", " – ", " — ", "-", "–", ":", "(", "|", "/", "،"] {
            if let range = base.range(of: sep) {
                base = String(base[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
        }
        let lessonWords = ["الدرس", "درس", "الوحدة", "وحدة", "الفصل الدراسي"]
        if lessonWords.contains(where: { base.hasPrefix($0) }) { base = "" }
        let names = known.filter { !$0.isEmpty }
        if let k = names.first(where: { r.contains($0) || (!base.isEmpty && $0.contains(base)) }) { return k }
        if names.count == 1 { return names[0] }
        if !names.isEmpty { return "" }
        return base
    }

    /// الحصة الموجودة في رقم حصة معيّن من يوم معيّن.
    func item(day: Int, period: Int) -> ClassItem? {
        let slots = settings.periods()
        if let exact = items.first(where: { $0.weekday == day && $0.period == period }) { return exact }
        guard period >= 1 && period <= slots.count else { return nil }
        let slot = slots[period - 1]
        return items.first { $0.weekday == day && $0.start < slot.end && slot.start < $0.end }
    }

    /// يضع فصلًا (ومادة) في حصة من الجدول.
    func assign(day: Int, period: Int, subject: String, schoolClass: SchoolClass?) {
        let slots = settings.periods()
        guard period >= 1 && period <= slots.count else { return }
        var item = (isExample ? nil : item(day: day, period: period))
            ?? ClassItem(subject: "", weekday: day, start: 0, end: 0)
        item.subject = subject
        item.period = period
        item.start = slots[period - 1].start
        item.end = slots[period - 1].end
        item.classID = schoolClass?.id
        item.className = schoolClass?.name
        item.color = schoolClass?.color ?? nextColor
        upsert(item)
    }
}
