import Foundation

/// 运行期自定义 Hosts（S5，HTTP 内网打通）。
///
/// 以 `URLProtocol` 拦截命中规则的请求：把主机改写为自定义 IP 并携带原始 Host 头，
/// 从而让 `192.168.x.y some.internal.host` 这类内网映射可被 `HttpClient` 直接请求
/// （免改系统 DNS / 免 root）。仅当 `canInit` 命中且尚未被本协议处理时介入；命中时经
/// `canonicalRequest` 改写，未命中则走原 URLSession 默认路径，不影响普通请求。
final class CustomHostsURLProtocol: URLProtocol {
    /// 当前生效的 hosts 映射（全局，App 层经 `HttpClient.setCustomHosts` 注入）。
    /// 读写用 `NSLock` 保护：`CustomHosts` 为值类型，替换是原子指针写，加锁兜底并发读。
    private static let lock = NSLock()
    private static var _hosts = CustomHosts("")
    static var hosts: CustomHosts {
        get { lock.lock(); defer { lock.unlock() }; return _hosts }
        set { lock.lock(); defer { lock.unlock() }; _hosts = newValue }
    }

    /// 防重入标记：请求已被本协议改写，避免 canonical 改写后经 `URLSession.shared` 复入时无限递归。
    private static let handledKey = "LegadoCustomHostsHandled"

    /// 内层网络会话：信任任意服务器证书（自签/主机名不符），使 HTTPS 内网 host 可直连。
    /// 用 `ephemeral`（无磁盘缓存/持久存储），且独立于上层 `HttpClient`，避免与主会话复用配置；
    /// 不注册 `CustomHostsURLProtocol`，改写后的请求经此会话直接发网，天然不再被本协议重复拦截。
    /// `URLSession` 不持有 delegate（需强引用保活），故用 `static let tlsDelegate` 持有的强引用。
    private static let tlsDelegate = TrustAllURLSessionDelegate()
    static func makeSession() -> URLSession {
        URLSession(configuration: .ephemeral, delegate: tlsDelegate, delegateQueue: nil)
    }
    private static let session: URLSession = makeSession()

    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url, Self.hosts.resolve(url: url) != nil else { return false }
        return URLProtocol.property(forKey: Self.handledKey, in: request) == nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        guard let url = request.url, let resolved = Self.hosts.resolve(url: url) else { return request }
        let req = NSMutableURLRequest(url: resolved.url)
        req.httpMethod = request.httpMethod ?? "GET"
        req.allHTTPHeaderFields = request.allHTTPHeaderFields
        req.setValue(resolved.hostHeader, forHTTPHeaderField: "Host")
        req.timeoutInterval = request.timeoutInterval
        req.httpBody = request.httpBody
        // 标记已处理：即便改写后的 host 命中另一条规则也不再次拦截（防重入）。
        URLProtocol.setProperty(true, forKey: Self.handledKey, in: req)
        return req as URLRequest
    }

    override func startLoading() {
        // `request` 已是 canonical（系统会先调用 canonicalRequest 再进入 startLoading）。
        // 经专属会话发网：信任任意服务器证书，HTTPS 自签/主机名不符的内网 host 也可直连。
        dataTask = Self.session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                self.client?.urlProtocol(self, didFailWithError: error)
                return
            }
            if let response {
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            if let data {
                self.client?.urlProtocol(self, didLoad: data)
            }
            self.client?.urlProtocolDidFinishLoading(self)
        }
        dataTask?.resume()
    }

    override func stopLoading() {
        dataTask?.cancel()
        dataTask = nil
    }

    private var dataTask: URLSessionDataTask?
}
