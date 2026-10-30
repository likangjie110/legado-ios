import Foundation

/// URL 规则解析与 HTTP 请求（移植 Android `AnalyzeUrl.kt`）。
///
/// 支持：
/// - `@js:`/`<js>` 前缀 JS 求值、`@result` 占位
/// - `{{js}}` 内嵌 JS 表达式、`<1,2,3>` 页码替换
/// - `url,{json}` 选项：method/charset/headers/body/type/retry/webView/webJs/dnsIp/js/bodyJs/serverID
/// - POST 表单/JSON、HEAD、自定义 Content-Type
public final class AnalyzeUrl {
    public enum RequestMethod {
        case get, post, head
    }

    private let mUrl: String
    private let key: String?
    private let page: Int?
    private let baseUrl: String?
    private let source: (any JavaSourceBridge)?
    private let variables: [String: String]
    private let engine: (any JSScriptExecutor)?
    private let client: HttpClient
    /// webJs 执行器（nil 时 webView/webJs 选项返回错误响应）
    private let webJsExecutor: (any WebJsExecutor)?

    /// 当前处理的规则 URL（JS/页码替换后）
    public private(set) var ruleUrl = ""
    /// 最终完整 URL
    public private(set) var url = ""
    /// 去掉 query 的 URL
    public private(set) var urlNoQuery = ""

    private var method: RequestMethod = .get
    private var headerMap: [String: String] = [:]
    private var body: String?
    private var charset: String?
    private var retry = 0
    private var encodedForm: String?
    private var encodedQuery: String?
    private var type: String?
    private var webJs: String?
    private var bodyJs: String?
    private var js: String?
    private var useWebView = false
    private var webViewDelayTime: Int = 0

    public init(
        mUrl: String,
        key: String? = nil,
        page: Int? = nil,
        baseUrl: String? = nil,
        source: (any JavaSourceBridge)? = nil,
        variables: [String: String] = [:],
        engine: (any JSScriptExecutor)? = nil,
        client: HttpClient = HttpClient(),
        webJsExecutor: (any WebJsExecutor)? = nil
    ) {
        self.mUrl = mUrl
        self.key = key
        self.page = page
        self.baseUrl = baseUrl
        self.source = source
        self.variables = variables
        self.engine = engine
        self.client = client
        self.webJsExecutor = webJsExecutor
    }

    // MARK: - 初始化

    public func initUrl() {
        ruleUrl = mUrl
        analyzeJs()
        replaceKeyPageJs()
        analyzeUrl()
    }

    /// 执行 @js:/<js></js>
    private func analyzeJs() {
        let jsPattern = try! NSRegularExpression(pattern: "<js>([\\w\\W]*?)</js>|@js:([\\w\\W]*)", options: [.caseInsensitive])
        var start = 0
        var result = ruleUrl
        let ns = ruleUrl as NSString
        for m in jsPattern.matches(in: ruleUrl, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > start {
                let tmp = ns.substring(with: NSRange(location: start, length: m.range.location - start))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !tmp.isEmpty {
                    result = tmp.replacingOccurrences(of: "@result", with: result)
                }
            }
            let jsContent = m.range(at: 2).location != NSNotFound
                ? ns.substring(with: m.range(at: 2))
                : ns.substring(with: m.range(at: 1))
            result = "\(evalJS(jsContent, result: result) ?? "")"
            start = m.range.location + m.range.length
        }
        if ruleUrl.count > start {
            let tmp = ns.substring(from: start).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tmp.isEmpty {
                result = tmp.replacingOccurrences(of: "@result", with: result)
            }
        }
        ruleUrl = result
    }

    /// 替换关键字/页数/JS（先内嵌规则再页数规则）
    private func replaceKeyPageJs() {
        if ruleUrl.contains("{{") && ruleUrl.contains("}}") {
            let analyzer = RuleAnalyzer(data: ruleUrl)
            let url = analyzer.innerRule(startStr: "{{", endStr: "}}") { js in
                guard let jsEval = evalJS(js, result: nil) else { return "" }
                if let s = jsEval as? String { return s }
                if let d = jsEval as? Double, d.truncatingRemainder(dividingBy: 1) == 0 {
                    return String(format: "%.0f", d)
                }
                return "\(jsEval)"
            }
            if !url.isEmpty { ruleUrl = url }
        }
        if let page {
            let pagePattern = try! NSRegularExpression(pattern: "<(.*?)>")
            let ns = ruleUrl as NSString
            let matches = pagePattern.matches(in: ruleUrl, range: NSRange(location: 0, length: ns.length))
            for m in matches.reversed() {
                let group = ns.substring(with: m.range(at: 1))
                let pages = group.components(separatedBy: ",")
                let replacement: String
                if page < pages.count {
                    replacement = pages[page - 1].trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    replacement = pages.last!.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                ruleUrl = (ruleUrl as NSString).replacingCharacters(in: m.range, with: replacement)
            }
        }
    }

    /// 解析 URL 与选项
    private func analyzeUrl() {
        let paramPattern = try! NSRegularExpression(pattern: "\\s*,\\s*(?=\\{)")
        let ns = ruleUrl as NSString
        let urlNoOption: String
        var optionStart = -1
        var optionEnd = -1
        if let m = paramPattern.firstMatch(in: ruleUrl, range: NSRange(location: 0, length: ns.length)) {
            urlNoOption = ns.substring(with: NSRange(location: 0, length: m.range.location))
            optionStart = m.range.location + m.range.length
            optionEnd = ns.length
        } else {
            urlNoOption = ruleUrl
        }
        url = absoluteURL(urlNoOption)
        if let base = baseUrlOf(url) {
            self.baseUrlCurrent = base
        }
        if optionStart != -1 {
            let optionStr = ns.substring(with: NSRange(location: optionStart, length: optionEnd - optionStart))
            if let option = parseUrlOption(optionStr) {
                if let m = option["method"] as? String {
                    method = switch m.uppercased() {
                    case "POST": .post
                    case "HEAD": .head
                    default: .get
                    }
                }
                if let h = option["headers"] as? [String: Any] {
                    for (k, v) in h { headerMap[k] = "\(v)" }
                } else if let h = option["headers"] as? String, let data = h.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    for (k, v) in obj { headerMap[k] = "\(v)" }
                }
                if let b = option["body"] {
                    body = stringifyJSON(b)
                }
                if let c = option["charset"] as? String { charset = c }
                if let r = option["retry"] { retry = Int("\(r)") ?? 0 }
                if let t = option["type"] as? String { type = t }
                if let w = option["webView"] { useWebView = !(w is NSNull) && "\(w)".lowercased() != "false" && !"\(w)".isEmpty }
                if let wj = option["webJs"] as? String { webJs = wj }
                if let bj = option["bodyJs"] as? String { bodyJs = bj }
                if let jsStr = option["js"] as? String {
                    js = jsStr
                    if let v = evalJS(jsStr, result: url) { url = "\(v)" }
                }
            }
        }
        urlNoQuery = url
        switch method {
        case .post:
            if let body, !isJSONLike(body), !body.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("<?xml"),
               headerMap["Content-Type"] == nil {
                encodedForm = encodeParams(body, charset: charset, isQuery: false)
            }
        default:
            if let pos = url.firstIndex(of: "?") {
                let query = String(url[url.index(after: pos)...])
                encodedQuery = encodeParams(query, charset: charset, isQuery: true)
                urlNoQuery = String(url[..<pos])
            }
        }
    }

    // MARK: - 编码

    /// 编码表单/查询参数（charset 为空视为已编码原样返回）
    private func encodeParams(_ params: String, charset: String?, isQuery: Bool) -> String {
        guard let charset, !charset.isEmpty else { return params }
        if isQuery && params.contains("%") { return params } // 已编码
        var parts: [String] = []
        for pair in params.components(separatedBy: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(kv[0])
            let encodedKey = percentEncode(key)
            if kv.count > 1 {
                parts.append("\(encodedKey)=\(percentEncode(String(kv[1])))")
            } else {
                parts.append(encodedKey)
            }
        }
        return parts.joined(separator: "&")
    }

    private func percentEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    // MARK: - JS / 变量

    public func evalJS(_ jsStr: String, result: Any? = nil) -> Any? {
        guard let engine else { return nil }
        var bindings: [String: Any] = [:]
        if let source { bindings["java"] = source }
        if let source { bindings["source"] = source }
        bindings["result"] = result ?? [:]
        // 对齐 Android：baseUrl 恒注入。初始为构造参数（书源地址），analyzeUrl() 后用最终 URL base 覆盖。
        // @js:/<js> 前缀在 analyzeUrl() 之前求值，必须回退到构造 baseUrl，否则引用 baseUrl 的书源抛 ReferenceError。
        if let base = baseUrlCurrent ?? baseUrl { bindings["baseUrl"] = base }
        if let page { bindings["page"] = page }
        if let key { bindings["key"] = key }
        return engine.evaluate(jsStr, bindings: bindings)
    }

    public func put(_ key: String, _ value: String) -> String {
        _ = source?.put(key, value)
        return value
    }

    /// 追加请求头（登录 Cookie 注入等；覆盖同名已有值）。
    public func addHeader(_ field: String, _ value: String) {
        headerMap[field] = value
    }

    public func get(_ key: String) -> String {
        if let v = variables[key], !v.isEmpty { return v }
        return source?.get(key) ?? ""
    }

    // MARK: - 请求

    /// 发起请求返回 StrResponse（webView/webJs 类型：先网络请求，再经 WebJsExecutor 二次处理）
    public func getStrResponse() async throws -> StrResponse {
        let response: StrResponse
        switch method {
        case .post:
            if let encodedForm, !encodedForm.isEmpty {
                response = try await client.request(
                    url: urlNoQuery, method: .post, headers: headerMap,
                    body: encodedForm, isForm: true, charset: charset)
            } else if let body {
                let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
                let isJson = trimmed.hasPrefix("{") || trimmed.hasPrefix("[")
                let hasContentType = headerMap["Content-Type"] != nil
                response = try await client.request(
                    url: urlNoQuery, method: .post, headers: headerMap,
                    body: body, isForm: !isJson && !hasContentType, charset: charset)
            } else {
                response = try await client.request(
                    url: urlNoQuery, method: .post, headers: headerMap,
                    body: "", isForm: true, charset: charset)
            }
        case .head:
            let finalURL = encodedQuery.map { "\(urlNoQuery)?\($0)" } ?? url
            response = try await client.request(url: finalURL, method: .head, headers: headerMap, charset: charset)
        case .get:
            let finalURL = encodedQuery.map { "\(urlNoQuery)?\($0)" } ?? url
            response = try await client.request(url: finalURL, method: .get, headers: headerMap, charset: charset)
        }
        // webView/webJs 二次处理
        if useWebView || webJs != nil {
            guard let executor = webJsExecutor else {
                var r = response
                r.body = ""
                r.code = -7
                return r
            }
            let js = webJs ?? ""
            let processed = try await executor.execute(html: response.body, url: response.url, js: js, headers: headerMap)
            var r = response
            r.body = processed
            return r
        }
        if let bodyJs, let v = evalJS(bodyJs, result: response.body) {
            var r = response
            r.body = "\(v)"
            return r
        }
        return response
    }

    // MARK: - 工具

    private var baseUrlCurrent: String?

    /// 绝对 URL
    private func absoluteURL(_ urlString: String) -> String {
        if urlString.hasPrefix("data:") { return urlString }
        if urlString.hasPrefix("http://") || urlString.hasPrefix("https://") { return urlString }
        guard let base = baseUrlCurrent ?? baseUrl, !base.isEmpty else { return urlString }
        return URL(string: urlString, relativeTo: URL(string: base))?.absoluteString ?? urlString
    }

    /// 取 URL 的 base（scheme://host/）
    private func baseUrlOf(_ urlString: String) -> String? {
        guard let u = URL(string: urlString), let scheme = u.scheme, let host = u.host else { return nil }
        var base = "\(scheme)://\(host)"
        if let port = u.port { base += ":\(port)" }
        base += "/"
        return base
    }

    /// 解析 URL 选项 JSON（宽容模式：对象值字符串化）
    private func parseUrlOption(_ json: String) -> [String: Any]? {
        guard let data = json.data(using: .utf8) else { return nil }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        return nil
    }

    /// JSON 值 → 字符串（对象/数组序列化）
    private func stringifyJSON(_ value: Any) -> String? {
        if let s = value as? String { return s }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value) {
            return String(data: data, encoding: .utf8)
        }
        return "\(value)"
    }
}
