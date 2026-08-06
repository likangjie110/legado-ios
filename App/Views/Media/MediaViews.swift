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
        // 演示：音频书章节（实际由书源目录/播放列表驱动）
        let urls = [
            "https://example.com/audio/1.mp3",
            "https://example.com/audio/2.mp3",
            "https://example.com/audio/3.mp3",
        ]
        title = "演示音频书"
        titles = ["第一章", "第二章", "第三章"]
        items = urls
        controller.setItems(urls)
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
        VideoPlayer(player: AVPlayer(url: URL(string: url)!))
            .ignoresSafeArea()
    }
}

/// 漫画阅读（webtoon 纵向滚动，等价 Android ReadMangaActivity）
struct MangaReaderView: View {
    let imageURLs: [String]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(imageURLs.enumerated()), id: \.offset) { _, url in
                    AsyncImage(url: URL(string: url)) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                        case .failure:
                            Color.gray.frame(height: 120)
                                .overlay(Image(systemName: "photo").foregroundStyle(.white))
                        default:
                            ProgressView().frame(height: 120)
                        }
                    }
                }
            }
        }
        .background(Color.black)
        .navigationTitle("漫画")
        .navigationBarTitleDisplayMode(.inline)
    }
}
