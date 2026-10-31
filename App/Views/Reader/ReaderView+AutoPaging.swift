import LegadoCore
import SwiftUI
import UIKit

/// 自动翻页生命周期与熄屏策略（从 ReaderView 抽出，控制主文件行数）。
extension ReaderView {
    func startAutoPage() {
        stopAutoPage()
        isAutoPaging = true
        // 自动翻页时保持常亮
        UIApplication.shared.isIdleTimerDisabled = true
        let interval = ReaderAutoPager.clampInterval(autoPageInterval)
        autoPageInterval = interval
        autoPageTask = Task { @MainActor in
            var lastFire: Date?
            while !Task.isCancelled, isAutoPaging {
                let now = Date()
                if ReaderAutoPager.shouldTurn(
                    now: now, lastFire: lastFire, intervalSeconds: interval,
                    isRunning: true, isPaused: false
                ) {
                    turnPage(forward: true)
                    lastFire = now
                }
                try? await Task.sleep(nanoseconds: 200_000_000)  // 200ms 轮询
            }
        }
        Haptics.success()
    }

    func stopAutoPage() {
        isAutoPaging = false
        autoPageTask?.cancel()
        autoPageTask = nil
        applyKeepAwake()
    }

    /// P2-F：按「阅读时保持屏幕常亮」设置应用/恢复熄屏策略
    func applyKeepAwake() {
        UIApplication.shared.isIdleTimerDisabled =
            UserDefaults.standard.bool(forKey: "reader_keep_awake")
    }
}
