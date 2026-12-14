import SwiftUI

/// إرسال غياب اليوم إلى WE CAN: يقرأ الغائبين من مدرستي، ويطابقهم مع فصول الموقع وطلابه،
/// ويعرض الملخص، ثم يرسل بعد تأكيد المعلم.
struct WeCanSendSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var m = Madrasati.shared
    @ObservedObject private var w = WeCan.shared
    @State private var step: Step = .working(tr("أقرأ الغياب من مدرستي", "Reading absences from Madrasati"))
    @State private var notRecorded: [String] = []
    @State private var confirm = false
    @State private var message: String?

    enum Step {
        case working(String)
        case problem(String, Login?)
        case login(Login)
        case review([WeCan.ClassPlan])
    }

    enum Login { case madrasati, weCan }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                SheetTopBar(title: tr("إرسال الغياب إلى WE CAN", "Send absences to WE CAN"),
                            back: isLogin ? { Task { await run() } } : nil,
                            close: { dismiss() },
                            info: nil)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                content
            }

            if confirm, case .review(let plans) = step {
                ConfirmPopup(title: tr("إرسال الغياب إلى WE CAN؟", "Send absences to WE CAN?"), icon: "paperplane.fill",
                             onYes: { Task { await send(plans) } },
                             onDismissed: { confirm = false })
                    .zIndex(3)
            }

            if let t = message {
                MessagePopup(text: t) { message = nil; dismiss() }
                    .zIndex(4)
            }
        }
        .task { await run() }
    }

    private var isLogin: Bool {
        if case .login = step { return true }
        return false
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .working(let t):
            VStack(spacing: 14) {
                Spacer()
                ProgressView()
                Text(t).font(.subheadline).foregroundColor(Theme.muted)
                Spacer()
            }
        case .problem(let t, let login):
            VStack(spacing: 16) {
                Spacer()
                Text(t)
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.muted)
                    .multilineTextAlignment(.center)
                if let l = login {
                    wideButton(l == .madrasati ? tr("الدخول إلى مدرستي", "Sign in to Madrasati") : tr("الدخول إلى WE CAN", "Sign in to WE CAN"), icon: "person.badge.key.fill") {
                        step = .login(l)
                    }
                }
                Spacer()
            }
            .padding(24)
        case .login(let l):
            if l == .madrasati { MadrasatiLoginView() } else { WeCanWebView() }
        case .review(let plans):
            review(plans)
        }
    }

    private func review(_ plans: [WeCan.ClassPlan]) -> some View {
        let total = plans.filter { !$0.skipped }.reduce(0) { $0 + $1.studentIds.count }
        return ZStack {
            ScrollView {
                VStack(spacing: 10) {
                    if !notRecorded.isEmpty {
                        note("لم يُرصد الحضور في مدرستي بعد: " + notRecorded.joined(separator: "، "), color: .red)
                    }
                    ForEach(plans) { p in planRow(p) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 110)
            }
            VStack {
                Spacer()
                Button { confirm = true } label: {
                    Label(total == 0 ? tr("لا يوجد غياب للإرسال", "No absences to send") : tr("إرسال \(Fmt.n(total)) غائب", "Send \(Fmt.n(total)) absent"),
                          systemImage: "paperplane.fill")
                        .font(.system(.headline, design: .rounded))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.deepBrown))
                }
                .buttonStyle(.plain)
                .disabled(total == 0)
                .opacity(total == 0 ? 0.5 : 1)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }

    private func planRow(_ p: WeCan.ClassPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(Fmt.ar(p.madrasatiName))
                    .font(.system(.headline, design: .rounded))
                    .foregroundColor(Theme.fg)
                if !p.weCanName.isEmpty {
                    Text("(\(p.weCanName))").font(.subheadline).foregroundColor(Theme.muted)
                }
                Spacer()
                if p.skipped {
                    Text(tr("لا يُرسل", "Not sent")).font(.subheadline).foregroundColor(Theme.muted)
                } else if p.weCanClassId == nil {
                    Text(tr("غير موجود في الموقع", "Not on the site")).font(.subheadline).foregroundColor(.red)
                } else {
                    Text(p.studentIds.isEmpty ? tr("لا غياب", "No absences") : tr("\(Fmt.n(p.studentIds.count)) غائب", "\(Fmt.n(p.studentIds.count)) absent"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(p.studentIds.isEmpty ? Theme.green : .red)
                }
            }
            if !p.skipped && !p.unmatched.isEmpty {
                Text(tr("لم أجدهم في الموقع: ", "Not found on the site:") + p.unmatched.joined(separator: "، "))
                    .font(.caption)
                    .foregroundColor(Theme.orange)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func note(_ t: String, color: Color) -> some View {
        Text(t)
            .font(.subheadline)
            .foregroundColor(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .card()
    }

    private func wideButton(_ title: String, icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(.headline, design: .rounded))
                .foregroundColor(.white)
                .padding(.horizontal, 22)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.deepBrown))
        }
        .buttonStyle(.plain)
    }

    private func run() async {
        step = .working(tr("أقرأ الغياب من مدرستي", "Reading absences from Madrasati"))
        guard let absences = await m.todaysAbsences() else {
            let notLogged = m.lastError == MadrasatiError.notLoggedIn.errorDescription || !m.isOnSchoolSite
            step = .problem(m.lastError ?? tr("تعذّرت القراءة من مدرستي.", "Couldn't read from Madrasati."), notLogged ? .madrasati : nil)
            return
        }
        notRecorded = absences.notRecorded
        if absences.byClass.isEmpty {
            step = .problem(tr("لا توجد حصص اليوم في مدرستي.", "No lessons today in Madrasati."), nil)
            return
        }
        step = .working(tr("أطابق الطلاب مع WE CAN", "Matching students with WE CAN"))
        do {
            step = .review(try await w.prepare(absences))
        } catch WeCan.Failure.notLoggedIn {
            step = .problem(WeCan.Failure.notLoggedIn.errorDescription ?? "", .weCan)
        } catch {
            step = .problem((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, nil)
        }
    }

    private func send(_ plans: [WeCan.ClassPlan]) async {
        step = .working(tr("أرسل الغياب", "Sending absences"))
        do {
            let n = try await w.send(plans)
            message = tr("تم إرسال \(Fmt.n(n)) غائب إلى WE CAN", "Sent \(Fmt.n(n)) absent to WE CAN")
            step = .review(plans)
        } catch WeCan.Failure.notLoggedIn {
            step = .problem(WeCan.Failure.notLoggedIn.errorDescription ?? "", .weCan)
        } catch {
            step = .problem((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, nil)
        }
    }
}
