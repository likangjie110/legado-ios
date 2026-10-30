import SwiftUI

/// 初始化失败时不装配任何业务页面或自动任务；重试只重新打开持久数据。
@MainActor
final class AppStartup: ObservableObject {
    enum State {
        case loading
        case ready(AppContainer, AppRouter)
        case failed(String)
    }

    @Published private(set) var state: State = .loading

    init() { retry() }

    func retry() {
        do {
            let container = try AppContainer.load()
            state = .ready(container, AppRouter(container: container))
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
