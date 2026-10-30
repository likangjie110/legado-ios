import Foundation
import BackgroundTasks
import UIKit

/// 系统后台刷新（BGAppRefreshTask）协调器。
///
/// 进程内 60s 轮询只在 App 活跃时执行（各 AutoRefresher 的 `runNow` 会检查
/// `applicationState`）；App 进入后台后由系统择机唤醒本任务，执行同一批自动任务
/// （WebDAV 自动备份 / 书架自动刷新 / 规则订阅自动更新）。
/// `register()` 必须在 App 完成启动前调用（见 `LegadoAppDelegate.willFinishLaunching`），
/// 且 identifier 必须与 Info.plist 的 `BGTaskSchedulerPermittedIdentifiers` 一致。
enum BackgroundTasksCoordinator {
    static let refreshIdentifier = "io.legado.app.autobackup"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshIdentifier, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(task)
        }
    }

    /// 提交下一次后台刷新。重复提交由系统合并；失败静默（模拟器/未授权环境常见）。
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: refreshIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        // 先排下一次，避免本次失败后不再被调度
        schedule()
        let work = Task { @MainActor in
            do {
                let container = try AppContainer.load()
                guard !Task.isCancelled else {
                    task.setTaskCompleted(success: false)
                    return
                }
                await container.runAutoTasksNow(allowInBackground: true)
                task.setTaskCompleted(success: !Task.isCancelled)
            } catch {
                task.setTaskCompleted(success: false)
            }
        }
        // 系统到期回收：取消工作；网络请求会抛 CancellationError，已上传部分不受影响
        task.expirationHandler = { work.cancel() }
    }
}
