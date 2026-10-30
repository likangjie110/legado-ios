import Foundation
import UIKit
import LegadoCore

/// 规则订阅自动更新执行器：每 `checkIntervalSeconds` 检查一次，到点更新开启自动更新的规则订阅。
/// 默认关闭（`rulesub_auto_update`）；失败静默，下周期重试。
/// 进程内轮询只在 App 活跃时执行；后台由系统 BGAppRefreshTask 显式调用 `runNow(allowInBackground: true)`。
@MainActor
final class RuleSubAutoRefresher {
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
        guard UserDefaults.standard.bool(forKey: "rulesub_auto_update") else { return }
        let subs = (try? container.system.allRuleSubs()) ?? []
        for sub in subs {
            guard sub.autoUpdate, let id = sub.id else { continue }
            let interval = sub.updateInterval > 0 ? Int(sub.updateInterval) : 24
            let lastUpdateMs = Int64(UserDefaults.standard.double(forKey: "rulesub_lastupdate_\(id)"))
            guard RuleSubAutoUpdatePolicy.shouldUpdate(lastUpdateMs: lastUpdateMs, now: Date(), intervalHours: interval) else { continue }
            let result = await container.applyRuleSub(url: sub.url, type: sub.type)
            // 失败静默：不写上次更新时间，下周期重试。
            // 抓取成功但解析出 0 条（applied==0）也不写时间：不推迟重试子。
            if result.error == nil && result.applied > 0 {
                UserDefaults.standard.set(Date().timeIntervalSince1970 * 1000, forKey: "rulesub_lastupdate_\(id)")
            }
        }
    }
}
