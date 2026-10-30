import Foundation
#if os(iOS)
import MediaPlayer
#endif

/// 锁屏/控制中心 Now Playing 媒体信息最小接线（B15）。
///
/// - 远程命令（播放/暂停/上一首/下一首）的闭包由当前播放视图的 ViewModel 注入；
/// - `update(title:isPlaying:rate:)` 刷新锁屏上显示的曲目与倍速；
/// - 配合 `AudioSessionManager.configure()` 的 `.playback` 类别实现后台/锁屏控制。
final class AudioNowPlayingManager {
    static let shared = AudioNowPlayingManager()

    /// 远程命令回调（由当前播放控制方设置）
    var onPlay: (() -> Void)?
    var onPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?

    private init() {
        #if os(iOS)
        configureRemoteCommands()
        #endif
    }

    /// 刷新锁屏/控制中心媒体信息。
    func update(title: String, isPlaying: Bool, rate: Float) {
        #if os(iOS)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? String(localized: "音频书") : title
        ]
        // 暂停时倍速置 0，播放时用当前倍速
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(rate) : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        #endif
    }

    #if os(iOS)
    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            self?.onPlay?()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.onPause?()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.onNext?()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.onPrevious?()
            return .success
        }
    }
    #endif
}
