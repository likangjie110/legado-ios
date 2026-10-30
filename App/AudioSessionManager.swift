import Foundation
#if os(iOS)
import AVFoundation
#endif

/// 音频会话管理（TTS/后台播放）。
/// iOS 上设置为 playback 类别，支持锁屏/后台朗读。
public enum AudioSessionManager {
    public static func configure() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            print("[Legado] 音频会话配置失败: \(error)")
        }
        #endif
    }
}
