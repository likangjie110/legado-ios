import Foundation

/// 阅读时长统计（等价 Android 阅读记录计时：按书累计 `readTime` + 刷新 `lastRead`）。
///
/// 用法：进入阅读器 `start(bookName:)`；切章/离开/定时调用 `flush()` 结算；离开 `stop()`。
/// 主线程使用（@MainActor）；时钟可注入以便测试。
@MainActor
public final class ReadRecordTracker {
    private let repo: SystemRepository
    /// 设备标识（UserDefaults 持久化 UUID，等价 Android deviceId）
    public let deviceId: String
    private let now: () -> Date

    private var bookName: String?
    private var active = false
    private var lastFlush = Date()

    public init(repo: SystemRepository, now: @escaping () -> Date = { Date() }) {
        self.repo = repo
        self.now = now
        if let existing = UserDefaults.standard.string(forKey: Self.deviceIdKey) {
            deviceId = existing
        } else {
            let id = UUID().uuidString
            UserDefaults.standard.set(id, forKey: Self.deviceIdKey)
            deviceId = id
        }
    }

    /// 进入阅读：开始累计（同书记录已存在则续计）
    public func start(bookName: String) {
        self.bookName = bookName
        active = true
        lastFlush = now()
    }

    /// 结算自上次 flush 起的时长并写库（不足 1 秒不写）。
    public func flush() {
        guard active, let bookName else { return }
        let current = now()
        let elapsed = Int64(current.timeIntervalSince(lastFlush))
        lastFlush = current
        guard elapsed >= 1 else { return }
        var record = (try? repo.readRecord(deviceId: deviceId, bookName: bookName))
            ?? ReadRecord(deviceId: deviceId, bookName: bookName)
        record.readTime += elapsed
        record.lastRead = Int64(current.timeIntervalSince1970 * 1000)
        try? repo.saveReadRecord(record)
    }

    /// 停止计时（离开阅读器）
    public func stop() {
        flush()
        active = false
        bookName = nil
    }

    private static let deviceIdKey = "legado_device_id"
}
