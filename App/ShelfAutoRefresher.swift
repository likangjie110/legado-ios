import Foundation
import UIKit
import LegadoCore

/// 书架自动刷新执行器：每 `checkIntervalSeconds` 检查一次，到点刷新到期的网络书目录。
/// 默认关闭（`auto_refresh_shelf`）；失败静默，下周期重试。
/// 进程内轮询只在 App 活跃时执行；后台由系统 BGAppRefreshTask 显式调用 `runNow(allowInBackground: true)`。
@MainActor
final class ShelfAutoRefresher {
    private let container: AppContainer
    private let checkIntervalSeconds: UInt64
    private var task: Task<Void, Never>?

    init(container: AppContainer, checkIntervalSeconds: UInt64 = 60) {
        self.container = container
        self.checkIntervalSeconds = checkIntervalSeconds
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: checkIntervalSeconds * 1_000_000_000)
                await self?.runNow()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// 立即检查一次。默认仅在 App 活跃时执行；系统后台刷新传 `allowInBackground: true`。
    func runNow(allowInBackground: Bool = false) async {
        if !allowInBackground, UIApplication.shared.applicationState == .background { return }
        await runIfNeeded()
    }

    private func runIfNeeded() async {
        guard UserDefaults.standard.bool(forKey: "auto_refresh_shelf") else { return }
        let stored = UserDefaults.standard.integer(forKey: "auto_refresh_interval")
        let interval = stored > 0 ? stored : ShelfAutoRefreshPolicy.defaultIntervalMinutes
        // 书架全表读取移出主线程
        let booksRepo = container.books
        let books = await Task.detached(priority: .utility) {
            (try? booksRepo.allBooks()) ?? []
        }.value
        let due = books.filter {
            ShelfAutoRefreshPolicy.shouldRefresh(
                bookLastCheckTime: $0.lastCheckTime, now: Date(), intervalMinutes: interval)
        }
        guard !due.isEmpty else { return }
        // 后台静默刷新：结果不打断用户
        _ = await BookshelfRefresh.refreshAll(books: due, container: container)
    }
}
