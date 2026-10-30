import Foundation
import UIKit
import LegadoCore

/// WebDAV 自动备份执行器：每分钟检查调度，到点导出 JSON 上传到 /legado-backup/，
/// 并按保留策略清理旧备份。失败静默（下周期重试，避免频繁重试）。
/// 进程内轮询只在 App 活跃时执行；后台由系统 BGAppRefreshTask 显式调用 `runNow(allowInBackground: true)`。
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
                await self?.runNow()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// 立即检查一次。默认仅在 App 活跃时执行（挂起后进程内轮询不可靠）；
    /// 系统后台刷新（BGAppRefreshTask）传 `allowInBackground: true`。
    func runNow(allowInBackground: Bool = false) async {
        if !allowInBackground, UIApplication.shared.applicationState == .background { return }
        await runIfNeeded()
    }

    private func runIfNeeded() async {
        guard scheduler.shouldRun() else { return }
        let cfg = scheduler.config
        guard let base = UserDefaults.standard.string(forKey: "webdav_url"), !base.isEmpty else { return }
        let user = UserDefaults.standard.string(forKey: "webdav_user") ?? ""
        let pass = UserDefaults.standard.string(forKey: "webdav_pass") ?? ""
        do {
            // 全库读取 + JSON 编码是同步重活：移出主线程
            let database = container.database
            let data = try await Task.detached(priority: .utility) {
                try BackupManager.export(database: database)
            }.value
            // 备份/同步使用独立标准 TLS 客户端（不复用书源 trustAll 会话）；
            // 明文 HTTP 默认拒绝，仅当用户显式开启时才允许。
            let client = WebDavClient(
                config: WebDavConfig(
                    baseURL: base, username: user, password: pass,
                    allowInsecureHTTP: UserDefaults.standard.bool(forKey: "webdav_allow_insecure")))
            try await client.mkdir("/legado-backup/")
            let ts = Int64(Date().timeIntervalSince1970 * 1000)
            try await client.put("/legado-backup/legado-\(ts).json", data: data)
            // 备份成功后追加上传阅读进度。读取书籍或编码失败则跳过本次上传，
            // 避免把空数组写到远端覆盖已有进度；失败静默，不阻断备份清理与 markRun。
            do {
                let booksRepo = container.books
                let progressData = try await Task.detached(priority: .utility) {
                    let books = try booksRepo.allBooks()
                    return try JSONEncoder().encode(ProgressSync.entries(from: books))
                }.value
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
