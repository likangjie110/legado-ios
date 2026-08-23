import Foundation
import LegadoCore

/// 书架自动刷新执行器：每 `checkIntervalSeconds` 检查一次，到点刷新到期的网络书目录。
/// 默认关闭（`auto_refresh_shelf`）；失败静默，下周期重试。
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
                await self?.runIfNeeded()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func runIfNeeded() async {
        guard UserDefaults.standard.bool(forKey: "auto_refresh_shelf") else { return }
        let stored = UserDefaults.standard.integer(forKey: "auto_refresh_interval")
        let interval = stored > 0 ? stored : ShelfAutoRefreshPolicy.defaultIntervalMinutes
        let books = (try? container.books.allBooks()) ?? []
        let due = books.filter {
            ShelfAutoRefreshPolicy.shouldRefresh(
                bookLastCheckTime: $0.lastCheckTime, now: Date(), intervalMinutes: interval)
        }
        guard !due.isEmpty else { return }
        // 后台静默刷新：结果不打断用户
        _ = await BookshelfRefresh.refreshAll(books: due, container: container)
    }
}
