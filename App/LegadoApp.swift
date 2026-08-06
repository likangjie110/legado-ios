import SwiftUI
import LegadoCore

@main
struct LegadoApp: App {
    /// 应用级依赖容器（打开数据库、提供 Repository）
    @StateObject private var container: AppContainer

    init() {
        AudioSessionManager.configure()
        _container = StateObject(wrappedValue: AppContainer.shared)
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(container)
        }
    }
}
