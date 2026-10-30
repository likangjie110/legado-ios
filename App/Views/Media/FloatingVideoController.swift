import SwiftUI
import AVFoundation
import AVKit

/// 共享视频播放器控制器（B15-b 视频悬浮窗）。
///
/// 将 AVPlayer 从 `VideoBookPlayerView` 的局部 `@State` 提升为 App 级共享单例：
/// 视频页与悬浮小窗（`FloatingVideoMiniView`，挂在 RootTabView overlay）共用同一个 player，
/// 实现「离开视频页后继续播放」。弹幕所需的时间观察与 KVO 播放状态随之一起上移到此控制器。
@MainActor
final class FloatingVideoController: ObservableObject {
    static let shared = FloatingVideoController()

    /// 当前 AVPlayer（视频页与悬浮小窗共用）。
    @Published var player: AVPlayer?
    /// 是否展示悬浮小窗。
    @Published var isPresented = false
    /// 当前集标题（悬浮小窗可展示）。
    @Published var title = ""
    /// 当前视频地址。
    private(set) var videoURL: URL?
    /// 播放状态（KVO 驱动，供视频页弹幕冻结判断）。
    @Published private(set) var isPlaying = false
    /// 当前播放时间（秒，周期观察驱动，供弹幕触发）。
    @Published private(set) var currentTime = 0.0

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?

    private init() {}

    /// 播放指定地址。首次调用创建 player 并挂载观察者，后续复用同一 player 仅 replaceCurrentItem（换集）。
    /// 设置 item 后统一 `play()`：否则 AVPlayer 停在 paused，视频书进页/切章后无法开始播放。
    func play(url: URL, title: String) {
        self.title = title
        self.videoURL = url
        if let player {
            player.pause()
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
        } else {
            let newPlayer = AVPlayer(url: url)
            player = newPlayer
            attachObservers(to: newPlayer)
        }
        player?.play()
    }

    /// 暂停。
    func pause() { player?.pause() }

    /// 恢复播放。
    func resume() { player?.play() }

    /// 暂停/恢复切换（悬浮小窗点按）。
    func togglePlayPause() {
        guard let player else { return }
        if player.timeControlStatus == .playing {
            player.pause()
        } else {
            player.play()
        }
    }

    /// 停止并清理播放器（真正离开 / 关闭悬浮窗时调用）。
    func stop() {
        player?.pause()
        detachObservers()
        player = nil
        videoURL = nil
        title = ""
        isPlaying = false
        currentTime = 0
    }

    /// 展示悬浮小窗。
    func present() { isPresented = true }

    /// 隐藏悬浮小窗（仅收起 UI，不停止播放）。
    func dismiss() { isPresented = false }

    private func attachObservers(to player: AVPlayer) {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor in self?.currentTime = seconds }
        }
        statusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let playing = player.timeControlStatus == .playing
            Task { @MainActor in self?.isPlaying = playing }
        }
    }

    private func detachObservers() {
        if let token = timeObserver {
            player?.removeTimeObserver(token)
            timeObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
    }
}

/// 悬浮小窗（B15-b）：App 内可拖动小窗；点击视频区域暂停/恢复，右上角「关闭」停止播放并收起。
/// 默认定位在 RootTabView 右下，通过 DragGesture 自由拖动（无边界钳制）。
struct FloatingVideoMiniView: View {
    @ObservedObject var controller: FloatingVideoController
    /// 拖动偏移（相对默认右下停靠位）。
    @State private var offset = CGSize.zero

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let player = controller.player {
                VideoPlayer(player: player)
                    .frame(width: 160, height: 90)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .contentShape(RoundedRectangle(cornerRadius: 12))
                    .onTapGesture { controller.togglePlayPause() }
                    .overlay {
                        if !controller.isPlaying {
                            Image(systemName: "play.fill")
                                .font(.title2)
                                .foregroundStyle(.white.opacity(0.85))
                                .allowsHitTesting(false)
                        }
                    }
            }
            Button {
                controller.stop()
                controller.dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(Color.black.opacity(0.6), in: Circle())
            }
            .padding(4)
            .accessibilityLabel("关闭悬浮窗")
        }
        .padding(12)
        .offset(offset)
        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
        .gesture(
            DragGesture()
                .onChanged { value in offset = value.translation }
                .onEnded { value in offset = value.translation }
        )
    }
}
