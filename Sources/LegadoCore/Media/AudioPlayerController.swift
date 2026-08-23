import Foundation
import AVFoundation

/// 音频播放器抽象（可替换：AVPlayer / 测试 Fake）
public protocol AudioPlayer: AnyObject {
    func play(url: URL)
    func pause()
    func resume()
    func stop()
    /// 播放倍速（0.25...2.0）
    func setRate(_ rate: Float)
    var isPlaying: Bool { get }
    /// 当前项播完回调
    var onFinished: (() -> Void)? { get set }
}

/// AVPlayer 实现
public final class AVFoundationAudioPlayer: NSObject, AudioPlayer {
    private let player = AVPlayer()
    public var onFinished: (() -> Void)?

    public override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(didEnd),
            name: .AVPlayerItemDidPlayToEndTime, object: nil
        )
    }

    public func play(url: URL) {
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        player.play()
    }

    public func pause() { player.pause() }
    public func resume() { player.play() }
    public func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    /// 设置倍速：`defaultRate` 供下次 `play()` 使用（换曲/远程播放/暂停恢复后仍保持）。
    /// 仅在非暂停态设 `player.rate`，避免暂停态因 `rate > 0` 非零起播。
    public func setRate(_ rate: Float) {
        player.defaultRate = rate
        if player.timeControlStatus != .paused {
            player.rate = rate
        }
    }

    public var isPlaying: Bool { player.rate > 0 }

    @objc private func didEnd() {
        onFinished?()
    }
}

/// 音频播放列表控制器（等价 Android AudioPlayService 队列逻辑，纯逻辑可测）。
public final class AudioPlaylistController {
    /// 播放模式（B15）：顺序 / 单曲循环 / 随机
    public enum PlayMode: Int, CaseIterable {
        case order = 0
        case single = 1
        case shuffle = 2
    }

    public private(set) var items: [String] = []
    public private(set) var currentIndex = 0
    public private(set) var playMode: PlayMode = .order
    public private(set) var isPlaying = false
    /// 当前播放倍速（0.25...2.0，B15）
    public private(set) var rate: Float = 1.0
    /// 状态变化（index, isPlaying）
    public var onStateChange: ((Int, Bool) -> Void)?

    private let player: any AudioPlayer
    private let clock: () -> Date
    /// 定时停止截止时刻（nil 未开启）
    public private(set) var timerDeadline: Date?

    public init(player: any AudioPlayer, clock: @escaping () -> Date = { Date() }) {
        self.player = player
        self.clock = clock
        player.onFinished = { [weak self] in
            self?.playNext()
        }
    }

    public func setItems(_ urls: [String], start index: Int = 0) {
        items = urls
        currentIndex = min(max(index, 0), max(urls.count - 1, 0))
        stop()
    }

    public func play() {
        guard !items.isEmpty else { return }
        if let url = URL(string: items[currentIndex]) {
            player.play(url: url)
            isPlaying = true
            notify()
        }
    }

    public func playPause() {
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.resume()
            isPlaying = true
        }
        notify()
    }

    /// 设置倍速（clamp 到 0.25...2.0），并转发给底层播放器。
    public func setRate(_ rate: Float) {
        let clamped = min(max(rate, 0.25), 2.0)
        player.setRate(clamped)
        self.rate = clamped
    }

    public func stop() {
        player.stop()
        isPlaying = false
        notify()
    }

    public func next() {
        guard !items.isEmpty else { return }
        currentIndex = (currentIndex + 1) % items.count
        play()
    }

    public func previous() {
        guard !items.isEmpty else { return }
        currentIndex = (currentIndex - 1 + items.count) % items.count
        play()
    }

    /// 设置播放模式（B15）：顺序 / 单曲循环 / 随机。
    public func setPlayMode(_ mode: PlayMode) {
        playMode = mode
    }

    /// 播完自动切下一首：按 `playMode` 决定前进/重播/随机。
    /// 与手动 `next()`（始终前进）区分：`.single` 仅自动循环时重播当前。
    private func playNext() {
        guard !items.isEmpty else { return }
        switch playMode {
        case .order:
            currentIndex = (currentIndex + 1) % items.count
        case .single:
            // 重播当前：不改 index，`play()` 重新加载
            break
        case .shuffle:
            // 随机选一个不同 index；仅一项时保持当前
            guard items.count > 1 else { break }
            var next = currentIndex
            while next == currentIndex {
                next = Int.random(in: 0..<items.count)
            }
            currentIndex = next
        }
        play()
    }

    private func notify() {
        onStateChange?(currentIndex, isPlaying)
    }

    // MARK: - 定时停止（B15）

    /// 开启定时停止：从当前时刻起 `seconds` 秒后自动停止（≤0 视为取消）。
    public func startTimer(_ seconds: Int) {
        timerDeadline = seconds > 0 ? clock().addingTimeInterval(TimeInterval(seconds)) : nil
    }

    public func cancelTimer() {
        timerDeadline = nil
    }

    /// 检查定时（App 层每秒调用）；到点自动停止并清除定时。
    public func tick(now: Date? = nil) {
        guard let deadline = timerDeadline else { return }
        let current = now ?? clock()
        guard current >= deadline else { return }
        timerDeadline = nil
        stop()
    }
}
