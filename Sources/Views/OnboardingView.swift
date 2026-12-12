import SwiftUI

/// نوع المستخدم: الطالب لا يرى شيئًا من مدرستي (التحضير والحضور وإرسال الغياب).
enum UserRole: String {
    case student, teacher

    static let key = "userRole"

    /// الحالي من الإعدادات؛ الافتراضي معلم (المستخدمون قبل صفحات الترحيب كانوا معلمين).
    static var current: UserRole { UserRole(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .teacher }

    var title: String { self == .student ? "طالب" : "معلم" }
    var icon: String { self == .student ? "graduationcap.fill" : "rectangle.inset.filled.and.person.filled" }

    /// أول تشغيل بعد التحديث: من عنده اسم أو جدول حقيقي لا تظهر له صفحات الترحيب، ويبقى معلمًا.
    static func migrateExistingUser() {
        let d = UserDefaults.standard
        guard d.string(forKey: key) == nil else { return }
        let name = (d.string(forKey: "userName") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty || !Store.shared.isExample { d.set(UserRole.teacher.rawValue, forKey: key) }
    }
}

/// صفحات الترحيب بعد شاشة البداية: الاسم ثم طالب أو معلم.
struct OnboardingView: View {
    var onDone: () -> Void
    @AppStorage("userName") private var userName = ""
    @AppStorage(UserRole.key) private var roleRaw = ""
    @State private var page = 0
    @State private var forward = true
    @State private var name = ""
    @State private var role: UserRole?
    @FocusState private var nameFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                ZStack {
                    if page == 0 { namePage.transition(slide) } else { rolePage.transition(slide) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                bottomButton
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
            }
        }
        .onAppear { name = userName }
    }

    private var slide: AnyTransition {
        .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    // MARK: - Pieces

    private var topBar: some View {
        HStack {
            if page > 0 {
                Button { go(to: 0) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Theme.fg)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Theme.surface2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("رجوع")
            } else {
                Color.clear.frame(width: 42, height: 42)
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { i in
                    Capsule()
                        .fill(i == page ? Theme.deepBrown : Theme.surface2)
                        .frame(width: i == page ? 22 : 8, height: 8)
                }
            }
            Spacer()
            Color.clear.frame(width: 42, height: 42)
        }
    }

    private var namePage: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 20)
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: 92, height: 92)
                .padding(18)
                .background(Circle().fill(Theme.deepBrown))
            Text("أهلًا بك في جدولي")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundColor(Theme.onBg)
            Text("اسمك:")
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .foregroundColor(Theme.muted)
            HStack(spacing: 12) {
                Image(systemName: "person.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.muted)
                TextField("الاسم", text: $name)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.fg)
                    .focused($nameFocused)
                    .submitLabel(.next)
                    .onSubmit { next() }
            }
            .padding(.horizontal, 18)
            .frame(height: 60)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(nameFocused ? Theme.deepBrown : Color.clear, lineWidth: 1.5))
            .padding(.horizontal, 20)
            Spacer()
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture { nameFocused = false }
    }

    private var rolePage: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 20)
            Text("وظيفتك:")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundColor(Theme.onBg)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 20)
            HStack(spacing: 14) {
                roleCard(.student)
                roleCard(.teacher)
            }
            .padding(.horizontal, 20)
            Spacer()
            Spacer()
        }
    }

    private func roleCard(_ r: UserRole) -> some View {
        RoleCard(role: r, selected: role == r) {
            withAnimation(.easeInOut(duration: 0.18)) { role = r }
        }
    }

    private var bottomButton: some View {
        let enabled = page == 0 ? !trimmedName.isEmpty : role != nil
        return Button(action: next) {
            HStack(spacing: 8) {
                Text(page == 0 ? "التالي" : "ابدأ")
                Image(systemName: page == 0 ? "chevron.left" : "checkmark")
            }
            .font(.system(.headline, design: .rounded))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(enabled ? Theme.deepBrown : Theme.muted.opacity(0.45)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: - Actions

    private func go(to p: Int) {
        nameFocused = false
        forward = p > page
        withAnimation(.easeInOut(duration: 0.3)) { page = p }
    }

    private func next() {
        if page == 0 {
            guard !trimmedName.isEmpty else { return }
            go(to: 1)
        } else if let r = role {
            userName = trimmedName
            roleRaw = r.rawValue
            onDone()
        }
    }
}

/// بطاقة «طالب» / «معلم» الكبيرة: في صفحات الترحيب وفي الملف الشخصي بنفس الشكل والحجم.
struct RoleCard: View {
    let role: UserRole
    let selected: Bool
    /// أصغر في «الملف الشخصي»، وبالحجم الكامل في صفحة الترحيب.
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: compact ? 8 : 14) {
                Image(systemName: role.icon)
                    .font(.system(size: compact ? 24 : 40, weight: .semibold))
                    .foregroundColor(selected ? .white : Theme.deepBrown)
                    .frame(height: compact ? 30 : 50)
                Text(role.title)
                    .font(.system(compact ? .headline : .title3, design: .rounded).weight(.bold))
                    .foregroundColor(selected ? .white : Theme.fg)
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 96 : 170)
            .background(RoundedRectangle(cornerRadius: compact ? 16 : 22, style: .continuous)
                .fill(selected ? Theme.deepBrown : Theme.surface))
            .overlay(alignment: .topLeading) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: compact ? 16 : 22))
                        .foregroundColor(.white)
                        .padding(compact ? 8 : 12)
                }
            }
            .shadow(color: Color.black.opacity(selected ? 0.14 : 0.05), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(role.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
