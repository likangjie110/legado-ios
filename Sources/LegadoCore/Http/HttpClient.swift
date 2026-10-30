import Foundation

/// HTTP 响应（移植 Android `StrResponse`）。
public struct StrResponse {
    /// 响应最终 URL（重定向后为跳转目标；书源相对链接以它为 base）
    public let url: String
    public var body: String
    public var code: Int
    /// 连接耗时（毫秒）；负数表示错误码
    public var callTime: Int
    /// 响应头（键大小写保留服务端原样；空字典表示未提供）
    public var headers: [String: String]

    public init(url: String, body: String, code: Int = 200, callTime: Int = 0,
                headers: [String: String] = [:]) {
        self.url = url
        self.body = body
        self.code = code
        self.callTime = callTime
        self.headers = headers
    }
}

/// URLSession 认证委托：信任任意服务器证书 + 跳过主机名校验。
/// 对齐 Android `SSLHelper.unsafeTrustManager` + `unsafeHostnameVerifier` 的默认策略——
/// 书源站点证书常不规范（自签/链不完整/主机名不符），Android 端默认不校验。
public final class TrustAllURLSessionDelegate: NSObject, URLSessionDelegate {
    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

/// HTTP 客户端（URLSession 封装，支持注入 mock session）。
/// 默认会话信任任意证书（书源兼容策略）；备份/同步等敏感通道必须显式使用 `.standard`。
public final class HttpClient {
    /// TLS 策略：书源站点默认 `trustAll`（对齐 Android 不安全 TrustManager）；
    /// WebDAV 备份/同步等携带凭证的通道使用系统标准校验。
    public enum TLSPolicy: Equatable {
        case trustAll
        case standard
    }

    public let tlsPolicy: TLSPolicy
    private let session: URLSession
    /// 默认会话的 TLS 委托（URLSession 不持有 delegate，需强引用）
    private let tlsDelegate: TrustAllURLSessionDelegate?
    /// 全局 User-Agent 提供者（App 层注入，读 UserDefaults）。
    /// 仅当请求头未显式指定 “User-Agent” 时注入；书源规则自带 UA 时以源内为准。
    public var userAgentProvider: (() -> String?)?

    public init(session: URLSession? = nil, tlsPolicy: TLSPolicy = .trustAll) {
        self.tlsPolicy = tlsPolicy
        if let session {
            self.session = session
            self.tlsDelegate = nil
        } else if tlsPolicy == .trustAll {
            let delegate = TrustAllURLSessionDelegate()
            self.tlsDelegate = delegate
            let config = URLSessionConfiguration.default
            // 运行期自定义 Hosts：仅拦截命中 host 的请求（canInit false 时走默认路径）。
            config.protocolClasses = [CustomHostsURLProtocol.self]
            self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        } else {
            // 标准 TLS：不设置代理 delegate，由系统执行证书链/主机名校验。
            self.tlsDelegate = nil
            self.session = URLSession(configuration: URLSessionConfiguration.default)
        }
    }

    /// 设置运行期自定义 Hosts（写 `CustomHostsURLProtocol` 全局映射，线程安全）。
    /// 不注入 session（走默认会话）的请求会被 `CustomHostsURLProtocol` 拦截并改写。
    public static func setCustomHosts(_ hosts: CustomHosts) {
        CustomHostsURLProtocol.hosts = hosts
    }

    public enum Method: String {
        case get = "GET"
        case post = "POST"
        case head = "HEAD"
    }

    /// 发起请求
    /// - Parameters:
    ///   - url: 完整 URL
    ///   - method: GET/POST/HEAD
    ///   - headers: 请求头
    ///   - body: 请求体（POST 时使用；空则按表单处理）
    ///   - isForm: body 是否为表单（否则按 JSON 发送）
    ///   - charset: 响应解码字符集（如 "UTF-8"/"GBK"），nil 用 UTF-8
    ///   - timeout: 超时秒数
    public func request(
        url: String,
        method: Method = .get,
        headers: [String: String] = [:],
        body: String? = nil,
        isForm: Bool = false,
        charset: String? = nil,
        timeout: TimeInterval = 30
    ) async throws -> StrResponse {
        guard let u = makeURL(url) else {
            throw HttpError.invalidURL(url)
        }
        var request = URLRequest(url: u)
        request.httpMethod = method.rawValue
        request.timeoutInterval = timeout
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        applyUserAgentIfMissing(&request)
        if method == .post {
            if let body {
                if isForm {
                    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                    request.httpBody = body.data(using: .utf8)
                } else {
                    // 未指定 Content-Type 时按 JSON；显式指定则用指定类型
                    if request.value(forHTTPHeaderField: "Content-Type") == nil {
                        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
                    }
                    request.httpBody = body.data(using: .utf8)
                }
            } else {
                request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            }
        }

        let start = Date()
        let (data, response) = try await session.data(for: request)
        let elapsed = Int(Date().timeIntervalSince(start) * 1000)
        let http = response as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        let bodyText = decode(data, charset: charset)
        // 重定向后 response.url 是最终 URL；书源解析相对链接必须基于它（请求 URL 会让相对路径落错站点）
        let finalURL = response.url?.absoluteString ?? u.absoluteString
        let headers = (http?.allHeaderFields as? [String: String]) ?? [:]
        return StrResponse(url: finalURL, body: bodyText, code: code,
                           callTime: elapsed, headers: headers)
    }

    /// 发起请求返回原始字节（音频/图片等）
    public func rawData(
        url: String,
        headers: [String: String] = [:],
        timeout: TimeInterval = 30
    ) async throws -> (Data, Int) {
        guard let u = makeURL(url) else {
            throw HttpError.invalidURL(url)
        }
        var request = URLRequest(url: u)
        request.timeoutInterval = timeout
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        applyUserAgentIfMissing(&request)
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// 原始上传/方法请求（PUT/MKCOL/DELETE/PROPFIND 等）
    public func rawUpload(
        url: String,
        data: Data,
        method: String,
        headers: [String: String] = [:],
        timeout: TimeInterval = 30
    ) async throws -> (Data, Int) {
        guard let u = makeURL(url) else {
            throw HttpError.invalidURL(url)
        }
        var request = URLRequest(url: u)
        request.httpMethod = method
        request.httpBody = data
        request.timeoutInterval = timeout
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        applyUserAgentIfMissing(&request)
        let (respData, response) = try await session.data(for: request)
        return (respData, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// 请求缺省 UA：未显式指定 “User-Agent” 且提供者有非空值时注入。
    private func applyUserAgentIfMissing(_ request: inout URLRequest) {
        if request.value(forHTTPHeaderField: "User-Agent") == nil,
           let ua = userAgentProvider?(), !ua.isEmpty {
            request.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
    }

    /// 容忍非 ASCII URL（URL(string:) 失败时按 queryAllowed 编码，等价 OkHttp 自动编码）
    private func makeURL(_ urlString: String) -> URL? {
        if let u = URL(string: urlString) { return u }
        guard let encoded = urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        return URL(string: encoded)
    }

    /// 按字符集解码（GBK/GB2312/UTF-8 等）
    private func decode(_ data: Data, charset: String?) -> String {
        if let charset, !charset.isEmpty {
            let name = charset.lowercased()
            if name == "utf-8" || name == "utf8" {
                return String(data: data, encoding: .utf8) ?? ""
            }
            // 其他字符集（GBK/GB2312/GB18030/Big5…）经 CFStringEncoding 转换
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
            if cfEncoding != kCFStringEncodingInvalidId {
                let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
                if let s = String(data: data, encoding: encoding) { return s }
            }
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

public enum HttpError: Error, Equatable {
    case invalidURL(String)
}
