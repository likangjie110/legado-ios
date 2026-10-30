import Foundation

/// WebDAV 自动备份配置（持久化于 UserDefaults）。
public struct WebDavBackupConfig: Equatable {
    public var enabled: Bool
    public var intervalHours: Int
    public var keepLatest: Int

    public init(enabled: Bool = false, intervalHours: Int = 24, keepLatest: Int = 5) {
        self.enabled = enabled
        self.intervalHours = intervalHours
        self.keepLatest = keepLatest
    }
}

/// WebDAV 自动备份调度（纯逻辑可测：间隔判断 + 保留策略 + 时间记录）。
/// 实际上传/清理由 App 层执行器调用 WebDavClient 完成。
@MainActor
public final class WebDavBackupScheduler {
    private let defaults: UserDefaults
    private let clock: () -> Date

    public init(defaults: UserDefaults = .standard, clock: @escaping () -> Date = { Date() }) {
        self.defaults = defaults
        self.clock = clock
    }

    public var config: WebDavBackupConfig {
        get {
            let interval = defaults.integer(forKey: Self.intervalKey)
            let keep = defaults.integer(forKey: Self.keepKey)
            return WebDavBackupConfig(
                enabled: defaults.bool(forKey: Self.enabledKey),
                intervalHours: interval > 0 ? interval : 24,
                keepLatest: keep > 0 ? keep : 5
            )
        }
        set {
            defaults.set(newValue.enabled, forKey: Self.enabledKey)
            defaults.set(newValue.intervalHours, forKey: Self.intervalKey)
            defaults.set(newValue.keepLatest, forKey: Self.keepKey)
        }
    }

    /// 是否到点应备份：启用 + 距上次备份 ≥ 间隔；启用后从未备份则立即。
    public func shouldRun(now: Date? = nil) -> Bool {
        let cfg = config
        guard cfg.enabled, cfg.intervalHours > 0 else { return false }
        let current = now ?? clock()
        let last = defaults.double(forKey: Self.lastRunKey)
        guard last > 0 else { return true }
        return current.timeIntervalSince1970 - last >= Double(cfg.intervalHours) * 3600
    }

    /// 备份成功后记录时间。
    public func markRun(now: Date? = nil) {
        defaults.set((now ?? clock()).timeIntervalSince1970, forKey: Self.lastRunKey)
    }

    /// 保留策略：按文件名内时间戳降序（新在前），返回应删除的旧文件（保留最新 keepLatest 份）。
    /// 仅清理 `legado-<epochMillis>.json`；进度文件及其他文件永不参与保留计数或删除。
    public static func pruneFiles(_ names: [String], keepLatest: Int) -> [String] {
        let backups = Set(names).filter { $0.range(of: #"^legado-[0-9]+\.json$"#, options: .regularExpression) != nil }
        guard keepLatest > 0, backups.count > keepLatest else { return [] }
        let sorted = backups.sorted {
            let left = timestamp($0), right = timestamp($1)
            return left == right ? $0 > $1 : left > right
        }
        return Array(sorted.dropFirst(keepLatest))
    }

    /// 提取文件名内数字时间戳（毫秒）。
    static func timestamp(_ name: String) -> Int64 {
        let digits = name.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
        return Int64(digits) ?? 0
    }

    private static let enabledKey = "webdav_auto_backup_enabled"
    private static let intervalKey = "webdav_auto_backup_interval"
    private static let keepKey = "webdav_auto_backup_keep"
    private static let lastRunKey = "webdav_auto_backup_last_run"
}
