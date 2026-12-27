import AVFoundation
import UIKit
import UserNotifications

/// يُبقي التطبيق يعمل بعد الخروج منه أو قفل الشاشة إلى أن ينتهي حفظ بدأه المعلم: iOS يوقف التطبيق بعد نحو
/// ٣٠ ثانية إلا إن كان يشغّل صوتًا، فيُشغَّل صوت صامت أثناء العمل فقط (لا يقطع صوت التطبيقات الأخرى).
@MainActor
final class BackgroundWork {
    static let shared = BackgroundWork()
    private var player: AVAudioPlayer?
    private var task = UIBackgroundTaskIdentifier.invalid
    private var deadline = Date.distantPast

    /// يبدأ أو يمدّد العمل في الخلفية حتى `seconds` من الآن، ويتوقف وحده بعدها.
    func hold(_ seconds: TimeInterval) {
        let running = deadline > Date()
        deadline = max(deadline, Date().addingTimeInterval(seconds))
        if running { return }
        task = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.endTask() }
        }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: .mixWithOthers)
        try? session.setActive(true)
        player = try? AVAudioPlayer(data: Self.silence)
        player?.numberOfLoops = -1
        player?.play()
        Task {
            while deadline > Date() { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            release()
        }
    }

    func release() {
        deadline = .distantPast
        guard player != nil || task != .invalid else { return }
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        endTask()
    }

    private func endTask() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }

    /// قبل بدء حصة جديدة: إن كان iOS سيوقف التطبيق قريبًا ننتظر عودة المعلم، فلا ينقطع حفظ في منتصفه.
    func waitUntilSafe() async {
        var told = false
        while UIApplication.shared.applicationState == .background, UIApplication.shared.backgroundTimeRemaining < 25 {
            if !told {
                told = true
                tell(tr("توقف التحضير مؤقتًا. افتح التطبيق ليكمل.", "Preparation is paused. Open the app to continue."))
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    /// النتيجة بإشعار إن لم يكن التطبيق مفتوحًا أمام المعلم.
    func tell(_ text: String) {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = tr("مدرستي", "Madrasati")
        content.body = text
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// ثانية صامتة (WAV، ‏٨ كيلوهرتز، ١٦ بت).
    private static let silence: Data = {
        let samples = Data(count: 16000)
        func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        var d = Data("RIFF".utf8) + le(UInt32(36 + samples.count)) + Data("WAVEfmt ".utf8)
        d += le(UInt32(16)) + le(UInt16(1)) + le(UInt16(1)) + le(UInt32(8000)) + le(UInt32(16000))
        d += le(UInt16(2)) + le(UInt16(16)) + Data("data".utf8) + le(UInt32(samples.count))
        return d + samples
    }()
}
