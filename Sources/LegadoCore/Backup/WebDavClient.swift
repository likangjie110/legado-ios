import Foundation
import Fuzi

/// WebDAV 配置
public struct WebDavConfig: Equatable {
    public var baseURL: String
    public var username: String
    public var password: String

    public init(baseURL: String, username: String, password: String) {
        self.baseURL = baseURL
        self.username = username
        self.password = password
    }
}

/// WebDAV 条目
public struct WebDavItem: Equatable {
    public var href: String
    public var isDirectory: Bool
    public var size: Int64
}

/// 最小 WebDAV 客户端（MKCOL/PUT/GET/PROPFIND/DELETE，Basic Auth）。
/// 移植 Android `lib/webdav` 语义，供备份/同步使用。
public final class WebDavClient {
    private let config: WebDavConfig
    private let client: HttpClient

    public init(config: WebDavConfig, client: HttpClient = HttpClient()) {
        self.config = config
        self.client = client
    }

    /// 列目录（PROPFIND Depth:1）
    public func list(_ path: String) async throws -> [WebDavItem] {
        let url = join(path)
        let (data, code) = try await client.rawData(url: url, headers: davHeaders(method: "PROPFIND", depth: "1"))
        guard code == 207 || code == 200 else { throw WebDavError.http(code) }
        return try WebDavClient.parseMultiStatus(data)
    }

    /// 上传（PUT）
    public func put(_ path: String, data: Data) async throws {
        let url = join(path)
        let (_, code) = try await client.rawUpload(url: url, data: data, method: "PUT", headers: davHeaders(method: "PUT"))
        guard (200...299).contains(code) else { throw WebDavError.http(code) }
    }

    /// 下载（GET）
    public func get(_ path: String) async throws -> Data {
        let url = join(path)
        let (data, code) = try await client.rawData(url: url, headers: davHeaders(method: "GET"))
        guard (200...299).contains(code) else { throw WebDavError.http(code) }
        return data
    }

    /// 建目录（MKCOL，已存在则忽略 405）
    public func mkdir(_ path: String) async throws {
        let url = join(path)
        let (_, code) = try await client.rawUpload(url: url, data: Data(), method: "MKCOL", headers: davHeaders(method: "MKCOL"))
        if code != 405 && !(200...299).contains(code) {
            throw WebDavError.http(code)
        }
    }

    /// 删除（DELETE）
    public func delete(_ path: String) async throws {
        let url = join(path)
        let (_, code) = try await client.rawUpload(url: url, data: Data(), method: "DELETE", headers: davHeaders(method: "DELETE"))
        guard (200...299).contains(code) else { throw WebDavError.http(code) }
    }

    // MARK: - 私有

    public enum WebDavError: Error, Equatable {
        case http(Int)
        case parse
    }

    private func join(_ path: String) -> String {
        var base = config.baseURL
        if base.hasSuffix("/") { base.removeLast() }
        let p = path.hasPrefix("/") ? path : "/" + path
        return base + p
    }

    private func davHeaders(method: String, depth: String? = nil) -> [String: String] {
        var headers: [String: String] = [:]
        if let depth { headers["Depth"] = depth }
        let credentials = Data("\(config.username):\(config.password)".utf8).base64EncodedString()
        headers["Authorization"] = "Basic \(credentials)"
        return headers
    }

    /// 解析 PROPFIND multistatus XML → 条目（先做命名空间扁平化）
    static func parseMultiStatus(_ data: Data) throws -> [WebDavItem] {
        guard let xml = String(data: data, encoding: .utf8) else { throw WebDavError.parse }
        let flat = flattenNamespaces(xml)
        guard let doc = try? Fuzi.XMLDocument(string: flat, encoding: .utf8) else {
            throw WebDavError.parse
        }
        var items: [WebDavItem] = []
        for response in doc.xpath("//response") {
            let href = response.xpath("./href").first?.stringValue ?? ""
            if href.isEmpty { continue }
            let isDir = response.xpath("./propstat/prop/resourcetype/collection").first != nil
            let size = Int64(response.xpath("./propstat/prop/getcontentlength").first?.stringValue ?? "") ?? 0
            items.append(WebDavItem(href: href, isDirectory: isDir, size: size))
        }
        return items
    }

    /// 移除 xmlns 声明与前缀（Fuzi XPath 不支持命名空间）
    private static func flattenNamespaces(_ xml: String) -> String {
        var s = xml
        s = s.replacingOccurrences(of: #"xmlns:[a-zA-Z0-9]+="[^"]*""#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"xmlns="[^"]*""#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(</?)([a-zA-Z0-9]+):([a-zA-Z0-9]+)"#, with: "$1$3", options: .regularExpression)
        return s
    }
}
