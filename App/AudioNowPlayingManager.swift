import Foundation
import LegadoCore

#if os(iOS)
    import MediaPlayer
#endif

/// 远程播放命令回调集合（锁屏 / 控制中心 / 耳机键）。
struct RemoteCommandHandlers {
    var play: (() -> Void)?
    var pause: (() -> Void)?
    var next: (() -> Void)?
    var previous: (() -> Void)?
}

/// 锁屏/控制中心 Now Playing 媒体信息与远程命令接线（B15）。
///
/// - 远程命令的归属由「控制者」决定：音频书与朗读各自 `claim` 一份回调，后登记者接管，
///   释放后回退到上一个仍登记的控制者，保证两者不会同时占用远程命令、也不会互相覆盖回调。
/// - `update(title:isPlaying:rate:)` 刷新锁屏上显示的曲目与倍速（仅音频书调用）。
/// - 配合 `AudioSessionManager.configure()` 的 `.playback` 类别实现后台/锁屏控制。
final class AudioNowPlayingManager {
    static let shared = AudioNowPlayingManager()

    private var ownership = AudioCommandOwnership()
    private var handlers: [AudioCommandOwner: RemoteCommandHandlers] = [:]
    /// 远程命令可能来自任意线程，读写控制权与回调集合都要加锁。
    private let lock = NSLock()

    private init() {
        #if os(iOS)
            configureRemoteCommands()
        #endif
    }

    /// 登记控制者并接管远程命令；重复登记会刷新该控制者的回调并回到栈顶。
    func claim(_ owner: AudioCommandOwner, handlers newHandlers: RemoteCommandHandlers) {
        lock.lock()
        defer { lock.unlock() }
        handlers[owner] = newHandlers
        ownership.claim(owner)
    }

    /// 释放控制权：只移除该控制者自身的登记与回调（其他控制者不受影响）。
    func release(_ owner: AudioCommandOwner) {
        lock.lock()
        defer { lock.unlock() }
        ownership.release(owner)
        handlers[owner] = nil
    }

    /// 当前生效的控制者（nil 表示无人接管；音频书据此决定初始化时是否先登记）。
    var activeOwner: AudioCommandOwner? {
        lock.lock()
        defer { lock.unlock() }
        return ownership.active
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
                self?.perform { $0.play } ?? .noSuchContent
            }
            center.pauseCommand.addTarget { [weak self] _ in
                self?.perform { $0.pause } ?? .noSuchContent
            }
            center.nextTrackCommand.addTarget { [weak self] _ in
                self?.perform { $0.next } ?? .noSuchContent
            }
            center.previousTrackCommand.addTarget { [weak self] _ in
                self?.perform { $0.previous } ?? .noSuchContent
            }
        }

        /// 取当前控制者的指定回调（加锁快照后立即释放锁，回调内部可能再次 claim/release）。
        private func activeHandler(_ select: (RemoteCommandHandlers) -> (() -> Void)?) -> (() -> Void)? {
            lock.lock()
            defer { lock.unlock() }
            guard let owner = ownership.active, let entry = handlers[owner] else { return nil }
            return select(entry)
        }

        /// 在主线程执行当前控制者的回调；无控制者或无对应回调时返回 `.noSuchContent`。
        private func perform(_ select: (RemoteCommandHandlers) -> (() -> Void)?) -> MPRemoteCommandHandlerStatus {
            guard let action = activeHandler(select) else { return .noSuchContent }
            DispatchQueue.main.async(execute: action)
            return .success
        }
    #endif
}
