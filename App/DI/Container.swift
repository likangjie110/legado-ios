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

    private let controller = TtsController(engine: AVSpeechTtsEngine())
    private var texts: [String] = []

    init() {
        controller.onStateChange = { [weak self] state, index in
            guard let self else { return }
            self.state = state
            self.currentIndex = index
        }
    }

    /// 朗读文本（按段落分段）
    func speak(_ text: String) {
        let paragraphs = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return }
        texts = paragraphs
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
