import SwiftUI
import UniformTypeIdentifiers

/// ملف النسخة الاحتياطية (JSON).
struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var s: SchoolSettings
    @State private var subjects: [SubjectRow]
    @State private var editingClass: ClassRef?
    @State private var exporting = false
    @State private var importing = false
    @State private var backupFile = BackupFile(data: Data())
    @State private var backupMessage: String?

    struct ClassRef: Identifiable { let id: UUID }
    struct SubjectRow: Identifiable { let id = UUID(); var name: String }
    @FocusState private var focused: UUID?


    init(settings: SchoolSettings) {
        var st = settings
        if st.classes.isEmpty { st.classes = [SchoolClass(name: "", color: st.nextClassColor)] }
        _s = State(initialValue: st)
        let rows = settings.subjects.map { SubjectRow(name: $0) }
        _subjects = State(initialValue: rows.isEmpty ? [SubjectRow(name: "")] : rows)
    }

    var body: some View {
        NavigationView {
            Form {
 Group {
                Section(header: titleWithAdd(tr("المواد الدراسية", "Subjects")) { addSubjectAtEnd() }) {
                    ForEach($subjects) { $row in
                        HStack(spacing: 12) {
                            SettingIcon(name: "book.fill", color: Theme.blue)
                            TextField(tr("مادة جديدة", "New subject"), text: $row.name.arabicDigits)
                                .focused($focused, equals: row.id)
                                .submitLabel(.next)
                                .onSubmit { insertSubject(after: row.id) }
                            dragHandle
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { deleteSubject(row.id) } label: {
                                Label(tr("حذف", "Delete"), systemImage: "trash")
                            }
                        }
                    }
                    .onMove { subjects.move(fromOffsets: $0, toOffset: $1) }
                }

                Section(header: titleWithAdd(tr("الفصول", "Classes")) { addClassAtEnd() }) {
                    ForEach($s.classes) { $c in
                        HStack(spacing: 12) {
                            Button { editingClass = ClassRef(id: c.id) } label: {
                                SettingIcon(name: "person.3.fill", color: c.color.main)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(tr("لون الفصل", "Class color"))
                            TextField(tr("فصل جديد", "New class"), text: $c.name.arabicDigits)
                                .focused($focused, equals: c.id)
                                .submitLabel(.next)
                                .onSubmit { insertClass(after: c.id) }
                            dragHandle
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { deleteClass(c.id) } label: {
                                Label(tr("حذف", "Delete"), systemImage: "trash")
                            }
                        }
                    }
                    .onMove { s.classes.move(fromOffsets: $0, toOffset: $1) }
                }

                Section(header: SectionTitle(tr("التوقيت", "Timing"))) {
                    SimpleGrid(items: SchoolSettings.Season.allCases, columns: 2) { season in
                        Chip(title: season.title, icon: season.icon, selected: s.season == season) {
                            withAnimation(.easeInOut(duration: 0.2)) { s.switchSeason(to: season) }
                        }
                    }
                    .padding(.vertical, 4)
                    Stepper(value: $s.dayStart, in: (5 * 60)...(12 * 60), step: 5) {
                        row(tr("بداية الدوام", "School day starts"), Fmt.time(s.dayStart), "sunrise.fill", Theme.orange)
                    }
                    Stepper(value: periodsBinding, in: 1...12) {
                        row(tr("عدد الحصص", "Periods"), Fmt.n(s.periodsPerDay), "list.number", Theme.green)
                    }
                    Stepper(value: $s.periodLength, in: 20...120, step: 5) {
                        row(tr("مدة الحصة", "Period length"), Fmt.duration(s.periodLength), "hourglass", Theme.blue)
                    }
                    Stepper(value: $s.passing, in: 0...30, step: 5) {
                        row(tr("بين الحصص", "Between periods"), s.passing == 0 ? tr("بدون", "None") : Fmt.duration(s.passing),
                            "arrow.left.arrow.right", SubjectColor.teal.main)
                    }
                    if s.periodsPerDay > 1 {
                        Toggle(isOn: $s.hasBreak) {
                            label(tr("فسحة", "Break"), "cup.and.saucer.fill", Theme.orange)
                        }
                        if s.hasBreak {
                            Stepper(value: $s.breakAfter, in: 1...(s.periodsPerDay - 1)) {
                                row(tr("بعد الحصة", "After period"), ordinal(s.breakAfter), "arrow.turn.down.left", SubjectColor.purple.main)
                            }
                            Stepper(value: $s.breakLength, in: 5...60, step: 5) {
                                row(tr("مدة الفسحة", "Break length"), Fmt.duration(s.breakLength), "timer", SubjectColor.pink.main)
                            }
                        }
                    }
                }

                Section(header: SectionTitle(tr("توقيت الحصص", "Period times"))) {
                    let slots = s.periods()
                    ForEach(Array(slots.enumerated()), id: \.offset) { i, slot in
                        row(tr("الحصة \(Fmt.n(i + 1))", "Period \(Fmt.n(i + 1))"), Fmt.range(slot.start, slot.end), "bell.fill", Theme.blue)
                        if let b = s.breakSlot(), i + 1 == s.breakAfter {
                            row(tr("الفسحة", "Break"), Fmt.range(b.start, b.end), "cup.and.saucer.fill", Theme.orange)
                        }
                    }
                    if slots.count < s.periodsPerDay {
                        Text(tr("تتجاوز بعض الحصص منتصف الليل.", "Some periods go past midnight."))
                            .foregroundColor(.red)
                    }
                }

                Section(header: SectionTitle(tr("عدد الحصص في كل يوم", "Periods per day"))) {
                    ForEach(s.schoolDays, id: \.self) { d in
                        Stepper(value: dayPeriodsBinding(d), in: 1...max(s.periodsPerDay, 1)) {
                            row(Weekdays.names[d], Fmt.n(s.periodCount(on: d)), "list.number", Theme.green)
                        }
                    }
                }

                Section(header: SectionTitle(tr("التنبيهات", "Alerts"))) {
                    Toggle(isOn: notifyBinding(\.notifyStart)) {
                        label(tr("قبل بدء الحصة بـ٥ دقائق", "5 minutes before a lesson starts"), "bell.badge.fill", Theme.orange)
                    }
                    Toggle(isOn: notifyBinding(\.notifyEnd)) {
                        label(tr("قبل انتهاء الحصة بـ٥ دقائق", "5 minutes before a lesson ends"), "hourglass.bottomhalf.filled", SubjectColor.purple.main)
                    }
                    if UserRole.current == .teacher {
                        Toggle(isOn: notifyBinding(\.notifyAttendance)) {
                            label(tr("أخذ الغياب بعد بدء الحصة بدقيقة", "Take attendance 1 minute into a lesson"), "person.crop.circle.badge.checkmark", Theme.green)
                        }
                    }
                }

                Section(header: SectionTitle(tr("النسخ الاحتياطي", "Backup"))) {
                    // بطاقتان بشكل بطاقتي «طالب» و«معلم».
                    HStack(spacing: 14) {
                        BackupCard(icon: "square.and.arrow.up.fill", title: tr("تصدير", "Export")) {
                            guard let data = store.backupData() else { return }
                            backupFile = BackupFile(data: data)
                            exporting = true
                        }
                        BackupCard(icon: "square.and.arrow.down.fill", title: tr("استيراد", "Import")) { importing = true }
                    }
                    .padding(.vertical, 6)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                    .fileExporter(isPresented: $exporting, document: backupFile,
                                  contentType: .json, defaultFilename: tr("نسخة جدولي", "Jadwali backup")) { result in
                        if case .success = result { backupMessage = tr("تم تصدير النسخة الاحتياطية.", "Backup exported.") }
                    }
                    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                        guard case .success(let url) = result else { return }
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        if let data = try? Data(contentsOf: url), store.restore(from: data) {
                            s = store.settings
                            if s.classes.isEmpty { s.classes = [SchoolClass(name: "", color: s.nextClassColor)] }
                            let rows = s.subjects.map { SubjectRow(name: $0) }
                            subjects = rows.isEmpty ? [SubjectRow(name: "")] : rows
                            backupMessage = tr("تم استيراد النسخة الاحتياطية.", "Backup imported.")
                        } else {
                            backupMessage = tr("الملف ليس نسخة احتياطية صالحة.", "The file isn't a valid backup.")
                        }
                    }
                }

                Section {
                    Text(tr("جدولي — الإصدار ", "Jadwali — version ") + Fmt.ar(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                        .font(.footnote)
                        .foregroundColor(Theme.muted)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
            .listRowBackground(Theme.surface)
            }
            .appFormBackground()
            .sheet(item: $editingClass) { ref in
                ClassDetailView(schoolClass: classBinding(ref.id)) {
                    s.classes.removeAll { $0.id == ref.id }
                }
                    .accentColor(Theme.deepBrown)
            }
            .navigationTitle(tr("الإعدادات", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("حفظ", "Save")) {
                        var names: [String] = []
                        for r in subjects {
                            let n = trimmed(r.name)
                            if !n.isEmpty && !names.contains(n) { names.append(n) }
                        }
                        s.subjects = names
                        for i in s.classes.indices { s.classes[i].name = trimmed(s.classes[i].name) }
                        s.classes.removeAll { $0.name.isEmpty }
                        store.updateSettings(s)
                        dismiss()
                    }
                    .font(.body.weight(.semibold))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("إلغاء", "Cancel")) { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .overlay(alignment: .center) {
            if let m = backupMessage {
                MessagePopup(text: m) { backupMessage = nil }
            }
        }
    }

    // MARK: - Helpers

    private func classBinding(_ id: UUID) -> Binding<SchoolClass> {
        Binding(
            get: { s.classes.first { $0.id == id } ?? SchoolClass(id: id, name: "", color: .blue) },
            set: { new in
                if let i = s.classes.firstIndex(where: { $0.id == id }) { s.classes[i] = new }
            }
        )
    }

    private func trimmed(_ t: String) -> String {
        t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Rows

    /// مقبض الترتيب: اضغط مطولًا على السطر واسحبه لتغيير مكانه.
    private var dragHandle: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(Theme.muted)
            .frame(width: 36, height: 30)   // بعرض زر الزائد في عنوان القسم ليقعا على خط واحد
            .accessibilityLabel(tr("اسحب للترتيب", "Drag to reorder"))
    }

    /// عنوان القسم وعلى طرفه الآخر علامة الزائد.
    private func titleWithAdd(_ title: String, _ action: @escaping () -> Void) -> some View {
        HStack {
            SectionTitle(title)
            Spacer()

            Button(action: action) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(Theme.deepBrown)
                    .frame(width: 36, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(tr("إضافة \(title)", "Add \(title)"))
        }
    }

    /// يضيف سطرًا فارغًا في آخر القائمة، أو يفتح السطر الأخير إن كان فارغًا.
    private func addSubjectAtEnd() {
        guard let last = subjects.last else { return }
        if trimmed(last.name).isEmpty { focused = last.id } else { insertSubject(after: last.id) }
    }

    private func addClassAtEnd() {
        guard let last = s.classes.last else { return }
        if trimmed(last.name).isEmpty { focused = last.id } else { insertClass(after: last.id) }
    }

    private func addButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 22))
                .foregroundColor(Theme.deepBrown)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(tr("إضافة", "Add"))
    }

    /// زر الإدخال في آخر سطر يفتح سطرًا جديدًا تحته.
    private func insertSubject(after id: UUID) {
        guard let i = subjects.firstIndex(where: { $0.id == id }),
              !trimmed(subjects[i].name).isEmpty else { focused = nil; return }
        let row = SubjectRow(name: "")
        withAnimation(.easeInOut(duration: 0.2)) { subjects.insert(row, at: i + 1) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = row.id }
    }

    private func deleteSubject(_ id: UUID) {
        focused = nil
        subjects.removeAll { $0.id == id }
        if subjects.isEmpty { subjects = [SubjectRow(name: "")] }
    }

    private func insertClass(after id: UUID) {
        guard let i = s.classes.firstIndex(where: { $0.id == id }),
              !trimmed(s.classes[i].name).isEmpty else { focused = nil; return }
        let c = SchoolClass(name: "", color: s.nextClassColor)
        withAnimation(.easeInOut(duration: 0.2)) { s.classes.insert(c, at: i + 1) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = c.id }
    }

    private func deleteClass(_ id: UUID) {
        focused = nil
        s.classes.removeAll { $0.id == id }
        if s.classes.isEmpty { s.classes = [SchoolClass(name: "", color: s.nextClassColor)] }
    }

    private func label(_ title: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            SettingIcon(name: icon, color: color)
            Text(title)
        }
    }

    private func row(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            SettingIcon(name: icon, color: color)
            Text(title)
            Spacer()
            Text(value)
                .font(.body.monospacedDigit())
                .foregroundColor(Theme.muted)
        }
    }

    private func ordinal(_ n: Int) -> String {
        if Lang.en { return "\(n)" }
        let names = ["الأولى", "الثانية", "الثالثة", "الرابعة", "الخامسة", "السادسة",
                     "السابعة", "الثامنة", "التاسعة", "العاشرة", "الحادية عشرة", "الثانية عشرة"]
        return n >= 1 && n <= names.count ? names[n - 1] : Fmt.n(n)
    }

    private var dayStartBinding: Binding<Date> {
        Binding(
            get: {
                Weekdays.calendar.date(bySettingHour: s.dayStart / 60, minute: s.dayStart % 60,
                                       second: 0, of: Date()) ?? Date()
            },
            set: { s.dayStart = Weekdays.minutes(of: $0) }
        )
    }

    private var periodsBinding: Binding<Int> {
        Binding(
            get: { s.periodsPerDay },
            set: { n in
                s.periodsPerDay = n
                if s.breakAfter >= n { s.breakAfter = max(1, n - 1) }
            }
        )
    }

    /// تشغيل الإشعار يطلب الإذن أول مرة، وإن رُفض يرجع المفتاح مغلقًا.
    private func notifyBinding(_ key: WritableKeyPath<SchoolSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { s[keyPath: key] },
            set: { on in
                s[keyPath: key] = on
                guard on else { return }
                Notifier.shared.requestPermission { granted in
                    if !granted {
                        s[keyPath: key] = false
                        backupMessage = tr("اسمح لتطبيق جدولي بالإشعارات من إعدادات الجهاز.", "Allow notifications for Jadwali in the device Settings.")
                    }
                }
            }
        )
    }

    private func dayPeriodsBinding(_ d: Int) -> Binding<Int> {
        Binding(
            get: { s.periodCount(on: d) },
            set: { v in
                if v >= s.periodsPerDay { s.dayPeriods[String(d)] = nil } else { s.dayPeriods[String(d)] = v }
            }
        )
    }

}

struct ClassDetailView: View {
    @Binding var schoolClass: SchoolClass
    var onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool

    var body: some View {
        NavigationView {
            Form {
                Group {
                    Section {
                        HStack(spacing: 12) {
                            SettingIcon(name: "person.3.fill", color: schoolClass.color.main)
                            TextField(tr("اسم الفصل", "Class name"), text: $schoolClass.name.arabicDigits)
                                .focused($nameFocused)
                        }
                    }
                    Section(header: SectionTitle(tr("اللون", "Color"))) {
                        ColorGrid(selection: $schoolClass.color)
                    }
                    Section {
                        Button(role: .destructive) {
                            dismiss()
                            onDelete()
                        } label: {
                            HStack(spacing: 12) {
                                SettingIcon(name: "trash.fill", color: .red)
                                Text(tr("حذف الفصل", "Delete class"))
                            }
                        }
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .appFormBackground()
            .navigationTitle(schoolClass.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("تم", "Done")) { dismiss() }
                        .font(.body.weight(.semibold))
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

/// أيقونة ملونة قبل كل خيار في الإعدادات.
struct SettingIcon: View {
    let name: String
    let color: Color

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 30, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color))
    }
}

/// بطاقة «تصدير» / «استيراد» بشكل بطاقتي «طالب» و«معلم» في الملف الشخصي.
private struct BackupCard: View {
    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(Theme.deepBrown)
                    .frame(height: 30)
                Text(title)
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .foregroundColor(Theme.fg)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 96)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
