import SwiftUI

struct EditorView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var item: ClassItem
    private let isNew: Bool
    @State private var errorText: String?
    @State private var confirmDelete = false
    @FocusState private var subjectFocused: Bool
    @FocusState private var roomFocused: Bool

    init(target: EditorTarget) {
        _item = State(initialValue: target.item)
        isNew = target.isNew
    }

    var body: some View {
        NavigationView {
            Form {
 Group {
                Section(header: SectionTitle(tr("المادة", "Subject"))) {
                    if !store.settings.subjects.isEmpty {
                        SimpleGrid(items: store.settings.subjects, columns: 2) { name in
                            Chip(title: name, selected: item.subject == name) { item.subject = name }
                        }
                        .padding(.vertical, 6)
                    }
                    TextField(tr("المادة", "Subject"), text: $item.subject.arabicDigits)
                        .focused($subjectFocused)
                }

                if !store.settings.classes.isEmpty {
                    Section(header: SectionTitle(tr("الفصل", "Class"))) {
                        SimpleGrid(items: store.settings.classes, columns: 3) { c in
                                Chip(title: c.name, color: c.color, selected: item.classID == c.id) {
                                    if item.classID == c.id {
                                        item.classID = nil
                                        item.className = nil
                                    } else {
                                        item.classID = c.id
                                        item.className = c.name
                                        item.color = c.color
                                    }
                                }
                        }
                        .padding(.vertical, 6)
                    }
                }

                Section(header: SectionTitle(tr("اليوم", "Today"))) {
                    SimpleGrid(items: dayChoices, columns: 4) { d in
                        Chip(title: Weekdays.names[d], selected: item.weekday == d) {
                            item.weekday = d
                            errorText = nil
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section(header: SectionTitle(tr("الحصة", "Period"))) {
                    SimpleGrid(items: Array(1...max(slots.count, 1)) + [0], columns: 2) { n in
                        if n == 0 {
                            Chip(title: tr("وقت مخصص", "Custom time"), selected: item.period == nil) { setPeriod(0) }
                        } else if n <= slots.count {
                            Chip(title: "\(Fmt.n(n)) · \(Fmt.range(slots[n - 1].start, slots[n - 1].end))",
                                 selected: item.period == n) { setPeriod(n) }
                        }
                    }
                    .padding(.vertical, 6)
                    if item.period == nil {
                        Stepper(value: startMinutes, in: 0...(23 * 60 + 55), step: 5) {
                            HStack { Text(tr("من", "From")); Spacer(); Text(Fmt.time(item.start)).foregroundColor(Theme.muted) }
                        }
                        Stepper(value: endMinutes, in: 5...(23 * 60 + 59), step: 5) {
                            HStack { Text(tr("إلى", "To")); Spacer(); Text(Fmt.time(item.end)).foregroundColor(Theme.muted) }
                        }
                    }
                }

                Section {
                    TextField(tr("القاعة", "Room"), text: $item.room.arabicDigits)
                        .focused($roomFocused)
                }

                if item.classID == nil {
                    Section(header: SectionTitle(tr("اللون", "Color"))) {
                        ColorGrid(selection: $item.color)
                    }
                }

                if let e = errorText {
                    Section {
                        Text(e).foregroundColor(.red)
                    }
                }

                if !isNew {
                    Section {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Text(tr("حذف الحصة", "Delete lesson"))
                        }
                    }
                }
            }
            .listRowBackground(Theme.surface)
            }
            .appFormBackground()
            .navigationTitle(isNew ? tr("حصة جديدة", "New lesson") : tr("تعديل الحصة", "Edit lesson"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("حفظ", "Save"), action: save)
                        .font(.body.weight(.semibold))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("إلغاء", "Cancel")) { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .overlay(alignment: .center) {
            if confirmDelete {
                ConfirmPopup(title: tr("حذف الحصة؟", "Delete the lesson?"),
                             onYes: {
                                 store.delete(item.id)
                                 dismiss()
                             },
                             onDismissed: { confirmDelete = false })
            }
        }
        .onAppear {
            if isNew && store.settings.subjects.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { subjectFocused = true }
            }
        }
    }

    // MARK: - Helpers

    private func grid(_ n: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: n)
    }

    private var dayChoices: [Int] {
        Array(Set(store.weekDays).union([item.weekday])).sorted()
    }

    // MARK: - Time bindings

    private var slots: [SchoolSettings.Slot] { store.settings.periods() }

    private func setPeriod(_ n: Int) {
        let s = slots
        if n >= 1 && n <= s.count {
            item.period = n
            item.start = s[n - 1].start
            item.end = s[n - 1].end
        } else {
            item.period = nil
        }
        errorText = nil
    }

    private func date(_ m: Int) -> Date {
        Weekdays.calendar.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
    }

    private var startMinutes: Binding<Int> {
        Binding(
            get: { item.start },
            set: { v in
                let length = max(item.duration, 5)
                item.start = v
                item.end = min(v + length, 23 * 60 + 59)
                errorText = nil
            }
        )
    }

    private var endMinutes: Binding<Int> {
        Binding(get: { item.end }, set: { item.end = $0; errorText = nil })
    }

    private var startBinding: Binding<Date> {
        Binding(
            get: { date(item.start) },
            set: { newValue in
                let length = max(item.duration, 5)
                item.start = Weekdays.minutes(of: newValue)
                item.end = min(item.start + length, 23 * 60 + 59)
                errorText = nil
            }
        )
    }

    private var endBinding: Binding<Date> {
        Binding(
            get: { date(item.end) },
            set: { newValue in
                item.end = Weekdays.minutes(of: newValue)
                errorText = nil
            }
        )
    }

    // MARK: - Save

    private func save() {
        item.subject = item.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        item.room = item.room.trimmingCharacters(in: .whitespacesAndNewlines)
        item.teacher = item.teacher.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !item.subject.isEmpty || item.classID != nil else {
            errorText = tr("اكتب اسم المادة.", "Enter the subject name.")
            subjectFocused = true
            return
        }
        guard item.end > item.start else {
            errorText = tr("يجب أن يكون وقت النهاية بعد وقت البداية.", "The end time must be after the start time.")
            return
        }
        if !store.isExample, let other = store.conflict(with: item) {
            errorText = tr("يتعارض هذا الوقت مع حصة \(other.title) (\(Fmt.range(other.start, other.end))).", "This time overlaps \(other.title) (\(Fmt.range(other.start, other.end))).")
            return
        }
        store.upsert(item)
        dismiss()
    }
}
