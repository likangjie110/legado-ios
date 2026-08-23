import Foundation
import LegadoCore

/// WebDAV 自动备份执行器：每分钟检查调度，到点导出 JSON 上传到 /legado-backup/，
/// 并按保留策略清理旧备份。失败静默（下周期重试，避免频繁重试）。
@MainActor
final class WebDavAutoBackup {
    private let container: AppContainer
    private let scheduler: WebDavBackupScheduler
    private var task: Task<Void, Never>?

    init(container: AppContainer, scheduler: WebDavBackupScheduler? = nil) {
        self.container = container
        // 默认参数表达式在非隔离上下文求值，不能直接调 @MainActor init，故在 init 体内构造
        self.scheduler = scheduler ?? WebDavBackupScheduler()
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000) // 每分钟检查
                await self?.runIfNeeded()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func runIfNeeded() async {
        guard scheduler.shouldRun() else { return }
        let cfg = scheduler.config
        guard let base = UserDefaults.standard.string(forKey: "webdav_url"), !base.isEmpty else { return }
        let user = UserDefaults.standard.string(forKey: "webdav_user") ?? ""
        let pass = UserDefaults.standard.string(forKey: "webdav_pass") ?? ""
        do {
            let data = try BackupManager.export(database: container.database)
            let client = WebDavClient(
                config: WebDavConfig(baseURL: base, username: user, password: pass),
                client: container.httpClient)
            try await client.mkdir("/legado-backup/")
            let ts = Int64(Date().timeIntervalSince1970 * 1000)
            try await client.put("/legado-backup/legado-\(ts).json", data: data)
            // 备份成功后追加上传阅读进度。读取书籍或编码失败则跳过本次上传，
            // 避免把空数组写到远端覆盖已有进度；失败静默，不阻断备份清理与 markRun。
            do {
                let books = try container.books.allBooks()
                let progressData = try JSONEncoder().encode(ProgressSync.entries(from: books))
                try await client.put("/legado-backup/legado-progress.json", data: progressData)
            } catch {
                // 静默：跳过本次进度上传
            }
            // 保留策略：清理旧备份
            let items = try await client.list("/legado-backup/")
            let names = items.filter { !$0.isDirectory }.compactMap { item in
                item.href.split(separator: "/").last.map(String.init)
            }
            let toDelete = WebDavBackupScheduler.pruneFiles(names, keepLatest: cfg.keepLatest)
            for name in toDelete {
                try? await client.delete("/legado-backup/\(name)")
            }
            scheduler.markRun()
        } catch {
            // 失败静默：下周期重试
        }
    }
}
