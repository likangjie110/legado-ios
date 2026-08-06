import Foundation
import LegadoCore

/// 轻量依赖容器（对齐 Android 手写单例 `App`/`appDb` 风格）。
/// 数据库文件位于 Application Support/legado.db。
@MainActor
final class AppContainer: ObservableObject {
    static let shared = AppContainer()

    let database: AppDatabase
    let httpClient: HttpClient

    // 数据访问层
    let books: BookRepository
    let sources: BookSourceRepository
    let search: SearchRepository
    let bookmarks: BookmarkRepository
    let rss: RssRepository
    let cache: CacheRepository
    let system: SystemRepository

    // 章节内容存储（本地书/缓存）
    let contentStore: ChapterContentStore

    // TTS
    let tts: TtsViewModel

    private init() {
        do {
            let dir = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let dbURL = dir.appendingPathComponent("legado.db")
            database = try AppDatabase.open(at: dbURL.path)
        } catch {
            assertionFailure("数据库打开失败: \(error)")
            database = (try? AppDatabase.inMemory()) ?? { fatalError("无法创建数据库") }()
        }

        let queue = database.dbQueue
        books = BookRepository(db: queue)
        sources = BookSourceRepository(db: queue)
        search = SearchRepository(db: queue)
        bookmarks = BookmarkRepository(db: queue)
        rss = RssRepository(db: queue)
        cache = CacheRepository(db: queue)
        system = SystemRepository(db: queue)
        httpClient = HttpClient()
        contentStore = ChapterContentStore()
        tts = TtsViewModel()
        // 首次启动安装默认书源（搜索可用）
        try? DefaultData.installDefaultSources(into: sources)
    }

    /// WebBook 调用上下文
    func webBookContext() -> WebBook.Context {
        WebBook.Context(client: httpClient)
    }
}

/// TTS 的 SwiftUI 桥接（TtsController 为纯逻辑类）
@MainActor
final class TtsViewModel: ObservableObject {
    @Published private(set) var state: TtsController.State = .idle
    @Published private(set) var currentIndex = 0
    @Published var rate: Float = UserDefaults.standard.object(forKey: "tts_rate") as? Float ?? 0.5
    @Published var pitch: Float = UserDefaults.standard.object(forKey: "tts_pitch") as? Float ?? 1.0
    /// 朗读队列自然结束回调（用于阅读器自动切章）
    var onFinished: (() -> Void)?

    private var controller: TtsController
    private var texts: [String] = []

    init(engine: (any TtsEngine)? = nil) {
        if let engine {
            controller = TtsController(engine: engine)
        } else {
            controller = TtsController(engine: AVSpeechTtsEngine())
        }
        controller.rate = UserDefaults.standard.object(forKey: "tts_rate") as? Float ?? 0.5
        controller.pitch = UserDefaults.standard.object(forKey: "tts_pitch") as? Float ?? 1.0
        controller.onStateChange = { [weak self] state, index in
            guard let self else { return }
            let prev = self.state
            self.state = state
            self.currentIndex = index
            if prev == .playing && state == .idle {
                self.onFinished?()
            }
        }
    }

    /// 切换 TTS 引擎（如 HTTP TTS 配置）
    func setEngine(_ engine: any TtsEngine) {
        let wasActive = controller.isActive
        controller.stop()
        controller = TtsController(engine: engine)
        controller.rate = rate
        controller.pitch = pitch
        controller.onStateChange = { [weak self] state, index in
            guard let self else { return }
            let prev = self.state
            self.state = state
            self.currentIndex = index
            if prev == .playing && state == .idle {
                self.onFinished?()
            }
        }
        if wasActive, !texts.isEmpty {
            controller.start(texts)
        }
    }

    /// 朗读文本（按段落分段）
    func speak(_ text: String) {
        let paragraphs = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return }
        texts = paragraphs
        controller.rate = rate
        controller.pitch = pitch
        controller.start(texts)
    }

    func toggle() {
        switch controller.state {
        case .idle:
            guard !texts.isEmpty else { return }
            controller.start(texts)
        case .playing:
            controller.pause()
        case .paused:
            controller.resume()
        }
    }

    func stop() {
        controller.stop()
    }

    var isActive: Bool { controller.isActive }
}
