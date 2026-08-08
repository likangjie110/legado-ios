import SwiftUI
import AVKit
import LegadoCore

/// 音频书播放视图（等价 Android AudioPlayActivity）
struct AudioBookView: View {
    @StateObject private var model = AudioBookViewModel()

    var body: some View {
        VStack(spacing: 20) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.accentColor.opacity(0.15))
                .frame(width: 120, height: 160)
                .overlay(Image(systemName: "headphones").font(.system(size: 48)).foregroundStyle(Color.accentColor))
            Text(model.title.isEmpty ? "音频书" : model.title)
                .font(.headline)
            Text(model.currentTitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 40) {
                Button { model.previous() } label: { Image(systemName: "backward.fill").font(.title2) }
                Button { model.playPause() } label: {
                    Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 56))
                }
                Button { model.next() } label: { Image(systemName: "forward.fill").font(.title2) }
            }
            List(model.items, id: \.self) { url in
                Button {
                    model.playIndex(url)
                } label: {
                    HStack {
                        Text(URL(string: url)?.lastPathComponent ?? url)
                            .lineLimit(1)
                        Spacer()
                        if model.currentURL == url { Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.accentColor) }
                    }
                }
            }
            .listStyle(.plain)
            // P2-14：明确标注演示数据，避免误以为功能损坏
            Text("当前为演示数据，真实音频书源接线待完善")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding()
        .navigationTitle("音频播放")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.loadDemo() }
    }
}

/// 音频书 ViewModel（桥接 AudioPlaylistController）
@MainActor
final class AudioBookViewModel: ObservableObject {
    @Published var items: [String] = []
    @Published var isPlaying = false
    @Published var currentIndex = 0
    @Published var currentURL: String?
    @Published var title = ""
    @Published var currentTitle = ""

    private let controller = AudioPlaylistController(player: AVFoundationAudioPlayer())
    private var titles: [String] = []

    init() {
        controller.onStateChange = { [weak self] index, playing in
            guard let self else { return }
            self.currentIndex = index
            self.isPlaying = playing
            self.currentURL = index < self.items.count ? self.items[index] : nil
            self.currentTitle = index < self.titles.count ? self.titles[index] : ""
        }
    }

    func loadDemo() {
        // 演示：音频书章节
        load(items: [
            "https://example.com/audio/1.mp3",
            "https://example.com/audio/2.mp3",
            "https://example.com/audio/3.mp3",
        ], titles: ["第一章", "第二章", "第三章"], title: "演示音频书")
    }

    /// 以书籍章节加载播放列表（媒体书源接线）
    func load(items: [String], titles: [String], title: String) {
        self.title = title
        self.titles = titles
        self.items = items
        controller.setItems(items)
    }

    func playPause() { controller.playPause() }
    func next() { controller.next() }
    func previous() { controller.previous() }
    func playIndex(_ url: String) {
        if let i = items.firstIndex(of: url) {
            controller.setItems(items, start: i)
            controller.play()
        }
    }
}

/// 视频播放视图（等价 Android VideoPlayerActivity）
struct VideoPlayerView: View {
    let url: String

    var body: some View {
        if let videoURL = URL(string: url) {
            VideoPlayer(player: AVPlayer(url: videoURL))
                .ignoresSafeArea()
        } else {
            // 无效地址：展示占位而非强解包崩溃（P0-4）
            VStack(spacing: 8) {
                Image(systemName: "play.slash")
                    .font(.title)
                    .foregroundStyle(.secondary)
                Text("无效的视频地址")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 漫画阅读（webtoon 纵向滚动，等价 Android ReadMangaActivity）
struct MangaReaderView: View {
    let imageURLs: [String]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(imageURLs.enumerated()), id: \.offset) { _, url in
                    if let u = URL(string: url) {
                        // P2-13：带缓存加载，避免翻页时重复请求
                        CachedRemoteImage(url: u) { phase, _ in
                            switch phase {
                            case .success(let ui):
                                Image(uiImage: ui).resizable().scaledToFit()
                            case .failure:
                                Color.gray.frame(height: 120)
                                    .overlay(Image(systemName: "photo").foregroundStyle(.white))
                            case .empty:
                                ProgressView().frame(height: 120)
                            }
                        }
                    } else {
                        Color.gray.frame(height: 120)
                            .overlay(Image(systemName: "photo").foregroundStyle(.white))
                    }
                }
            }
        }
        .background(Color.black)
        .navigationTitle("漫画")
        .navigationBarTitleDisplayMode(.inline)
    }
}
