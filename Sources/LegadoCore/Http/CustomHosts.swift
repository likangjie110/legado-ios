import Foundation

/// 自定义 Hosts（解析层，v1 数据层）。把「域名 → IP」映射解析，供将来运行期 DNS 覆盖用。
/// 支持 hosts 文件格式 `ip domain` 与键值格式 `domain=ip`；`#` 注释行忽略。
public struct CustomHosts {
    private let map: [String: String]

    public init(_ text: String) {
        self.map = CustomHosts.parse(text)
    }

    public static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let tokens = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if tokens.count >= 2 {
                let first = tokens[0], last = tokens[tokens.count - 1]
                // hosts 格式：`ip domain`（ip 含 '.'，名不含）；否则按 `domain ip` 处理
                if first.contains(".") {
                    result[last.lowercased()] = first
                } else {
                    result[first.lowercased()] = last
                }
            } else if tokens.count == 1 {
                let kv = tokens[0].split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
                if kv.count == 2, !kv[0].isEmpty, !kv[1].isEmpty {
                    result[kv[0].lowercased()] = kv[1]
                }
            }
        }
        return result
    }

    /// 把 URL 解析到主机映射：命中则返回「改为 IP 的 URL + 原始 Host 头值」；未命中返回 nil。
    public func resolve(url: URL) -> (url: URL, hostHeader: String)? {
        guard let host = url.host, let ip = map[host.lowercased()] else { return nil }
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        comps?.host = ip
        guard let newURL = comps?.url else { return nil }
        return (newURL, host)
    }
}
