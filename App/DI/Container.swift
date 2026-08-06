import Foundation
import LegadoCore

/// 轻量依赖容器（对齐 Android 手写单例 `App`/`appDb` 风格）。
/// 数据库文件位于 Application Support/legado.db。
@MainActor
final class AppContainer: ObservableObject {
    static let shared = AppContainer()

    let database: AppDatabase

    // 数据访问层
    let books: BookRepository
    let sources: BookSourceRepository
    let search: SearchRepository
    let bookmarks: BookmarkRepository
    let rss: RssRepository
    let cache: CacheRepository
    let system: SystemRepository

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
            // 数据库打开失败属致命错误；此处先记录并回退到内存库，避免 UI 崩溃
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
    }
}
