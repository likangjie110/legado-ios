import Foundation

#if os(iOS)
    import AVFoundation
#endif

/// 音频会话管理（TTS/后台播放）。
/// iOS 上设置为 playback 类别，支持锁屏/后台朗读，并把系统音频中断通知转成回调：
/// 是否暂停 / 恢复由 App 侧决定（恢复判定见 Core 的 `TtsAudioInterruptionPolicy`）。
public enum AudioSessionManager {
    /// 中断开始（来电 / 其他 App 抢占音频）回调；统一在主线程触发。
    public static var onInterruptionBegan: (() -> Void)?
    /// 中断结束回调；参数为系统建议是否恢复播放（`AVAudioSession.InterruptionOptions.shouldResume`），主线程触发。
    public static var onInterruptionEnded: ((Bool) -> Void)?

    private static var interruptionObserver: NSObjectProtocol?

    public static func configure() {
        #if os(iOS)
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
                try session.setActive(true)
            } catch {
                print("[Legado] 音频会话配置失败: \(error)")
            }
            installInterruptionObserver()
        #endif
    }

    #if os(iOS)
        /// 监听中断通知（回调统一切到主线程）；只注册一次。
        private static func installInterruptionObserver() {
            guard interruptionObserver == nil else { return }
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: nil,
                queue: .main
            ) { notification in
                guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                    let type = AVAudioSession.InterruptionType(rawValue: raw)
                else { return }
                switch type {
                case .began:
                    onInterruptionBegan?()
                case .ended:
                    let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
                    onInterruptionEnded?(options.contains(.shouldResume))
                @unknown default:
                    break
                }
            }
        }
    #endif
}
