import SwiftUI
import PhotosUI
import UIKit

/// صورة الملف الشخصي، محفوظة في Application Support/avatar.jpg.
final class Avatar: ObservableObject {
    static let shared = Avatar()
    @Published private(set) var image: UIImage?
    private let url: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("avatar.jpg")
        if let data = try? Data(contentsOf: url) { image = UIImage(data: data) }
    }

    func set(_ new: UIImage) {
        let side: CGFloat = 600
        let scale = min(1, side / max(new.size.width, new.size.height))
        let size = CGSize(width: new.size.width * scale, height: new.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in new.draw(in: CGRect(origin: .zero, size: size)) }
        image = resized
        if let data = resized.jpegData(compressionQuality: 0.85) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func remove() {
        image = nil
        try? FileManager.default.removeItem(at: url)
    }
}

/// اختيار صورة من الصور (يعمل على iOS 15).
struct PhotoPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    var onPick: (UIImage) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ vc: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: PhotoPicker
        init(_ parent: PhotoPicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.isPresented = false
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else { return }
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                guard let image = object as? UIImage else { return }
                DispatchQueue.main.async { self.parent.onPick(image) }
            }
        }
    }
}

/// الصورة الدائرية للمستخدم.
struct AvatarView: View {
    @ObservedObject var avatar = Avatar.shared
    let name: String
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Theme.deepBrown)
            if let img = avatar.image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                // قبل أن يختار المستخدم صورته: أيقونة التطبيق.
                Image("AppIconImage")
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

struct ProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("userName") private var userName = ""
    @AppStorage(UserRole.key) private var roleRaw = ""
    @State private var role: UserRole = .teacher
    @AppStorage(Lang.key) private var langRaw = AppLanguage.ar.rawValue
    @State private var language: AppLanguage = .ar
    @State private var name = ""
    @State private var showPicker = false
    @ObservedObject private var avatar = Avatar.shared

    var body: some View {
        NavigationView {
            Form {
 Group {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 12) {
                            Button { showPicker = true } label: {
                                AvatarView(name: name, size: 104)
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: "camera.fill")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                            .frame(width: 32, height: 32)
                                            .background(Circle().fill(Theme.orange))
                                            .overlay(Circle().stroke(Theme.bg, lineWidth: 3))
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(tr("اختيار صورة", "Choose photo"))
                            if avatar.image != nil {
                                Button(tr("حذف الصورة", "Remove photo")) { avatar.remove() }
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(Theme.onBg)
                                    .buttonStyle(.plain)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }

                Section {
                    HStack(spacing: 12) {
                        SettingIcon(name: "person.fill", color: Theme.green)
                        TextField(tr("الاسم", "Name"), text: $name.arabicDigits)
                            .submitLabel(.done)
                    }
                }

                Section {
                    HStack(spacing: 14) {
                        ForEach([UserRole.student, .teacher], id: \.self) { r in
                            RoleCard(role: r, selected: role == r, compact: true) {
                                withAnimation(.easeInOut(duration: 0.18)) { role = r }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                Section {
                    HStack(spacing: 14) {
                        ForEach(AppLanguage.allCases, id: \.rawValue) { l in
                            LanguageCard(language: l, selected: language == l, compact: true) {
                                withAnimation(.easeInOut(duration: 0.18)) { language = l }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                }
            }
            .listRowBackground(Theme.surface)
            }
            .appFormBackground()
            .navigationTitle(tr("الملف الشخصي", "Profile"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("حفظ", "Save")) {
                        userName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        roleRaw = role.rawValue
                        let newLanguage = language
                        dismiss()
                        // بعد إغلاق الصفحة: تغيير اللغة يعيد بناء الشاشات.
                        if newLanguage != Lang.current {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                Lang.set(newLanguage)
                                langRaw = newLanguage.rawValue
                                Store.shared.languageChanged()
                            }
                        }
                    }
                    .font(.body.weight(.semibold))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("إلغاء", "Cancel")) { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { name = userName; role = UserRole.current; language = Lang.current }
        .sheet(isPresented: $showPicker) {
            PhotoPicker(isPresented: $showPicker) { avatar.set($0) }
                .ignoresSafeArea()
        }
    }
}
