import UIKit

/// 动态界面方向 AppDelegate（B8 横竖屏锁定）。
/// SwiftUI 通过 `@UIApplicationDelegateAdaptor` 使用；按 `LegadoOrientation.current` 决定支持的界面方向。
final class LegadoAppDelegate: NSObject, UIApplicationDelegate {
    /// S4 i18n：按 `app_language`（system/zh/en）写入 `AppleLanguages`。
    /// 写入后下次启动即按新语言解析（`Text`/`String(localized:)`），v1 采用重启生效。
    static func applyAppLanguage(_ value: String) {
        switch value {
        case "zh":
            UserDefaults.standard.set(["zh-Hans"], forKey: "AppleLanguages")
        case "en":
            UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
        default: // system：移除 App 内覆盖，回退系统语言
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
    }

    func application(
        _ application: UIApplication,
        willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // 启动即按持久化的 app_language 应用语言；defaults 已由 picker onChange 写入，此处兜底同步
        Self.applyAppLanguage(UserDefaults.standard.string(forKey: "app_language") ?? "system")
        // BGTaskScheduler 要求在 App 完成启动前注册（identifier 与 Info.plist 一致）
        BackgroundTasksCoordinator.register()
        return true
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        LegadoOrientation.current
    }
}
