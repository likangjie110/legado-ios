import Foundation
import AVFoundation

/// 音频播放器抽象（可替换：AVPlayer / 测试 Fake）
public protocol AudioPlayer: AnyObject {
    func play(url: URL)
    func pause()
    func resume()
    func stop()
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

    public var isPlaying: Bool { player.rate > 0 }

    @objc private func didEnd() {
        onFinished?()
    }
}

/// 音频播放列表控制器（等价 Android AudioPlayService 队列逻辑，纯逻辑可测）。
public final class AudioPlaylistController {
    public private(set) var items: [String] = []
    public private(set) var currentIndex = 0
    public private(set) var isPlaying = false
    /// 状态变化（index, isPlaying）
    public var onStateChange: ((Int, Bool) -> Void)?

    private let player: any AudioPlayer

    public init(player: any AudioPlayer) {
        self.player = player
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

    private func playNext() {
        guard !items.isEmpty else { return }
        currentIndex = (currentIndex + 1) % items.count
        play()
    }

    private func notify() {
        onStateChange?(currentIndex, isPlaying)
    }
}
