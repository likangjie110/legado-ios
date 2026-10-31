import LegadoCore

/// 非隔离的登录 Cookie 读取盒：网络线程从 cookies 表按书源 URL 读取 Cookie。
/// （GRDB DatabaseQueue 线程安全；避免 @MainActor AppContainer 被跨线程访问）
final class CookieProviderBox {
    private let repo: CacheRepository

    init(repo: CacheRepository) {
        self.repo = repo
    }

    func cookie(for url: String) -> String? {
        try? repo.getCookie(url: url)
    }
}
