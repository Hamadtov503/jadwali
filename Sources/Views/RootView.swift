import SwiftUI
import UniformTypeIdentifiers

enum ViewMode: String, CaseIterable, Identifiable {
    case day, week
    var id: String { rawValue }
    var title: String { self == .day ? tr("اليوم", "Today") : tr("الأسبوع", "Week") }
}

struct EditorTarget: Identifiable {
    let id = UUID()
    var item: ClassItem
    var isNew: Bool
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @State private var modeRaw: String = ViewMode.day.rawValue
    @State private var selectedDay = Weekdays.weekday(of: Date())
    @State private var editing: EditorTarget?
    @State private var showSettings = false
    @State private var assigning: AssignTarget?
    @State private var showProfile = false
    @State private var showCalendar = false
    @State private var showAttendance = false
    @State private var attendItem: ClassItem?
    /// من أزرار الإشعارات.
    @State private var attendAllPresent = false
    @State private var prepWeek: NoticeAction.Week?
    @State private var showWeCan = false
    @State private var confirmClear = false
    @State private var choosePrint = false
    @State private var printLandscape: Bool?
    @State private var exportItem: ExportItem?
    @State private var savedMessage: String?
    @AppStorage("userName") private var userName = ""
    @AppStorage(UserRole.key) private var roleRaw = ""
    @Namespace private var modeNS
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.scenePhase) private var scenePhase

    /// في صفحة الأسبوع بالعرض يُخفى الترحيب ليتسع الجدول.
    private var fullWeek: Bool { mode == .week && verticalSize == .compact }

    private var mode: ViewMode { ViewMode(rawValue: modeRaw) ?? .day }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                if !fullWeek {
                header
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                }

                if store.isExample && !fullWeek {
                    exampleBanner
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }

                ZStack {
                    if mode == .day {
                        DayView(selectedDay: $selectedDay, onCalendar: { showCalendar = true },
                                onAttendance: { prepWeek = nil; showAttendance = true },
                                onLesson: { attendAllPresent = false; attendItem = $0 },
                                onSendAbsences: { showWeCan = true })
                            .id("day-page")
                            .transition(.move(edge: .leading))
                    } else {
                        WeekView(onTap: { assign($0, $1) },
                                 onClear: { confirmClear = true },
                                 onPrint: { choosePrint = true },
                                 onMessage: { savedMessage = $0 })
                            .id("week-page")
                            .transition(.move(edge: .trailing))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }

            if choosePrint {
                PrintChoicePopup(onPick: { printLandscape = $0 },
                                 onDismissed: { choosePrint = false })
                    .zIndex(2)
            }

            if let landscape = printLandscape {
                SaveOptionsPopup(landscape: landscape,
                                 onImage: {
                                     TimetablePrinter.saveImage(store: store, landscape: landscape) {
                                         savedMessage = tr("تم حفظ الصورة في الصور", "Image saved to Photos")
                                     }
                                 },
                                 onPDF: {
                                     TimetablePrinter.makePDF(store: store, landscape: landscape) { exportItem = ExportItem(url: $0) }
                                 },
                                 onDismissed: { printLandscape = nil })
                    .zIndex(2)
            }

            if let m = savedMessage {
                MessagePopup(text: m) { savedMessage = nil }
                    .zIndex(3)
            }

            if confirmClear {
                ConfirmPopup(title: tr("إفراغ الجدول؟", "Clear the timetable?"),
                             onYes: {
                                 var t = Transaction()
                                 t.disablesAnimations = true
                                 withTransaction(t) { store.clearAll() }
                             },
                             onDismissed: { confirmClear = false })
                    .zIndex(2)
            }

            if let target = assigning {
                AssignPopup(target: target,
                            onClose: closePopup,
                            onSettings: { showSettings = true },
                            onDetails: { item in editing = EditorTarget(item: item, isNew: false) })
                    .zIndex(1)
            }
        }
        .task { warmUp() }
        .onChange(of: scenePhase) { if $0 == .active { warmUp() } }
        .onReceive(NoticeAction.shared.$request) { r in
            if let r = r { open(r) }
        }
        .onChange(of: modeRaw) { new in
            AppDelegate.setOrientation(new == ViewMode.week.rawValue ? .allButUpsideDown : .portrait)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(settings: store.settings)
                .environmentObject(store)
                .environment(\.locale, Fmt.locale)
                .accentColor(Theme.deepBrown)
        }
        .background(
            Color.clear.sheet(isPresented: $showProfile) {
                ProfileView()
                    .environment(\.locale, Fmt.locale)
                    .accentColor(Theme.deepBrown)
            }
        )
        .overlay(
            Color.clear.sheet(isPresented: $showCalendar) {
                SchoolCalendarView()
                    .environment(\.locale, Fmt.locale)
                    .accentColor(Theme.deepBrown)
            }
        )
        .background(
            Color.clear.sheet(item: $exportItem) { item in
                DocumentExporter(url: item.url)
            }
        )
        .background(
            Color.clear.fullScreenCover(isPresented: $showAttendance) {
                AttendanceSheet(week: prepWeek)
                    .environment(\.locale, Fmt.locale)
                    .accentColor(Theme.deepBrown)
            }
        )
        .background(
            Color.clear.fullScreenCover(item: $attendItem) { item in
                LessonAttendanceSheet(item: item, allPresent: attendAllPresent)
                    .environment(\.locale, Fmt.locale)
                    .accentColor(Theme.deepBrown)
            }
        )
        .background(
            Color.clear.fullScreenCover(isPresented: $showWeCan) {
                WeCanSendSheet()
                    .environment(\.locale, Fmt.locale)
                    .accentColor(Theme.deepBrown)
            }
        )
        .sheet(item: $editing) { target in
            EditorView(target: target)
                .environmentObject(store)
                .environment(\.locale, Fmt.locale)
                .accentColor(Theme.deepBrown)
        }
    }

    // MARK: - Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                TimelineView(.periodic(from: Date(), by: 60)) { context in
                    Text(greeting(at: context.date))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.onBg)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer()
                HStack(spacing: 10) {
                    Button { showProfile = true } label: {
                        AvatarView(name: userName, size: 42)
                            .overlay(Circle().stroke(Theme.onBg.opacity(0.25), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("الملف الشخصي", "Profile"))
                    circleButton("gearshape", label: tr("الإعدادات", "Settings")) { showSettings = true }
                }
            }

            HStack(spacing: 2) {
                ForEach(ViewMode.allCases) { m in
                    Button {
                        guard modeRaw != m.rawValue else { return }
                        withAnimation(.easeInOut(duration: 0.32)) { modeRaw = m.rawValue }
                    } label: {
                        Text(m.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(mode == m ? .white : Theme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                ZStack {
                                    if mode == m {
                                        Capsule()
                                            .fill(Theme.deepBrown)
                                            .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
                                            .matchedGeometryEffect(id: "mode", in: modeNS)
                                    }
                                }
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(mode == m ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Capsule().fill(Theme.surface2))
        }
    }

    private var exampleBanner: some View {
        HStack {
            Text(tr("جدول تجريبي", "Sample timetable"))
                .font(.subheadline.weight(.medium))
                .foregroundColor(SubjectColor.orange.ink)
            Spacer()
            Button(tr("مسح الأمثلة", "Clear samples")) { withAnimation { store.clearAll() } }
                .font(.footnote.weight(.semibold))
                .foregroundColor(Theme.fg)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.surface))
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(SubjectColor.orange.soft))
    }

    private func greeting(at date: Date) -> String {
        let h = Weekdays.calendar.component(.hour, from: date)
        let base = (4..<12).contains(h) ? tr("صباح الخير", "Good morning") : tr("مساء الخير", "Good evening")
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = UserRole(rawValue: roleRaw) == .student || Lang.en ? "" : "أ. "
        return name.isEmpty ? "\(base) 👋" : "\(base) 👋 \(title)\(name)"
    }

    private func circleButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Theme.fg)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Theme.surface2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Actions

    /// يفتح شاشة الإشعار بعد إغلاق أي نافذة مفتوحة (iOS لا يعرض نافذتين معًا).
    private func open(_ r: NoticeAction.Request) {
        showSettings = false; showProfile = false; showCalendar = false; showWeCan = false
        showAttendance = false; attendItem = nil; editing = nil; exportItem = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard NoticeAction.shared.request == r else { return }
            NoticeAction.shared.request = nil
            switch r {
            case .lesson(let id, let all):
                guard let item = store.classes(on: Weekdays.weekday(of: Date())).first(where: { $0.id == id }) else { return }
                attendAllPresent = all
                attendItem = item
            case .week(let w):
                prepWeek = w
                showAttendance = true
            }
        }
    }

    /// تجهيز مدرستي قبل الضغط على الحصة: للمعلم في يوم فيه حصص، ولا شاشة مدرستي مفتوحة.
    private func warmUp() {
        let now = Date()
        guard UserRole.current == .teacher, !store.isExample, !showAttendance, attendItem == nil, !showWeCan,
              SchoolCalendar.holiday(on: now) == nil, !store.settings.isRest(now),
              !store.classes(on: Weekdays.weekday(of: now)).isEmpty else { return }
        Madrasati.shared.warmUp()
    }

    private func assign(_ day: Int, _ period: Int) {
        assigning = AssignTarget(day: day, period: period)
    }

    private func closePopup() {
        assigning = nil
    }
}
