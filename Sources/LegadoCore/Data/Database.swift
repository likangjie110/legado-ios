import Foundation
import GRDB

/// 应用数据库入口（等价 Android 的 `AppDb` 全局单例 + Room databaseBuilder）。
///
/// - 使用 GRDB `DatabaseQueue`（SQLite）。
/// - 迁移由 `AppDatabase.migrator` 管理（v1 直接建全部表，对齐 Android Room schema v89）。
/// - 线程安全：读写通过 `dbQueue.read` / `dbQueue.write`。
public final class AppDatabase: @unchecked Sendable {
    public let dbQueue: DatabaseQueue

    /// 打开（或创建）位于指定路径的数据库，并执行迁移。
    /// 使用 WAL 模式 + busy timeout：主 App 与 Widget 跨进程共享同一库文件。
    /// 注意：journal_mode 不能在事务内修改，须用 inDatabase（无隐式事务）。
    public static func open(at path: String) throws -> AppDatabase {
        var config = Configuration()
        config.foreignKeysEnabled = true // 等价 Room 默认外键约束
        let dbQueue = try DatabaseQueue(path: path, configuration: config)
        try dbQueue.inDatabase { db in
            _ = try Row.fetchOne(db, sql: "PRAGMA journal_mode=WAL")
            try db.execute(sql: "PRAGMA busy_timeout=5000")
        }
        return try AppDatabase(dbQueue)
    }

    /// 内存数据库（测试用）。
    public static func inMemory() throws -> AppDatabase {
        var config = Configuration()
        config.foreignKeysEnabled = true
        let dbQueue = try DatabaseQueue(configuration: config)
        return try AppDatabase(dbQueue)
    }

    public init(_ dbQueue: DatabaseQueue) throws {
        self.dbQueue = dbQueue
        try Self.migrator.migrate(dbQueue)
    }
}

extension DatabaseQueue {
    /// 把 GRDB `ValueObservation` 包装为 `AsyncStream`，等价 Android Room 的 `Flow<List<…>>`。
    public func stream<T>(_ tracking: @escaping (Database) throws -> T) -> AsyncStream<T> {
        AsyncStream { continuation in
            let observation = ValueObservation.tracking(tracking)
            let cancellable = observation.start(
                in: self,
                onError: { _ in continuation.finish() },
                onChange: { value in continuation.yield(value) }
            )
            continuation.onTermination = { _ in cancellable.cancel() }
        }
    }
}
