import Foundation

/// GitHub Release 信息（JSON key 见 CodingKeys）。
public struct UpdateInfo: Decodable {
    public let tagName: String   // JSON key tag_name
    public let htmlUrl: String   // html_url
    public let name: String?
    public let body: String?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlUrl = "html_url"
        case name
        case body
    }
}

/// 更新检测错误。
public enum UpdateCheckError: Error, Equatable {
    /// 非 2xx 状态码（如 GitHub 限流 403 / 无 release 404）
    case http(Int)
}

/// 更新检测器：版本号纯比较 + GitHub Releases/latest 查询。
public struct UpdateChecker {
    /// 标准 TLS 校验的独立会话（不沿用 App 的 TrustAll HttpClient——防止升级通道被 MITM 伪造响应）。
    /// 测试可注入自定义 session（URLProtocol 桩）。
    private let session: URLSession
    /// 发布仓库
    public let repo: String

    public init(repo: String = "likangjie110/legado-ios-release", session: URLSession = UpdateChecker.defaultSession()) {
        self.repo = repo
        self.session = session
    }

    public static func defaultSession() -> URLSession {
        URLSession(configuration: .ephemeral)
    }

    /// 比较两个版本号（纯函数）。
    /// 规则：忽略前缀 `v`，按 `.` 分段数字比较；段数不等按 0 补齐；
    /// 非数字段（如 `0-beta1`）数字部分按 0 处理，当其余数值相等时，带非数字后缀的段视为小于纯数字段（预发布 < 正式版）。
    public static func compareVersions(_ a: String, _ b: String) -> ComparisonResult {
        let sa = parse(a)
        let sb = parse(b)
        let n = max(sa.count, sb.count)
        for i in 0..<n {
            let x = i < sa.count ? sa[i] : (num: 0, hasSuffix: false)
            let y = i < sb.count ? sb[i] : (num: 0, hasSuffix: false)
            if x.num != y.num {
                return x.num < y.num ? .orderedAscending : .orderedDescending
            }
            if x.hasSuffix != y.hasSuffix {
                // 同数值：带后缀（预发布）小于纯数字
                return x.hasSuffix ? .orderedAscending : .orderedDescending
            }
        }
        return .orderedSame
    }

    /// 把版本号解析为分段数组：(数字前缀, 是否带非数字后缀)
    private static func parse(_ v: String) -> [(num: Int, hasSuffix: Bool)] {
        var s = v
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        return s.split(separator: ".").map { seg in
            let str = String(seg)
            let digits = str.prefix(while: { $0.isNumber })
            let num = Int(digits) ?? 0
            let hasSuffix = digits.count < str.count
            return (num, hasSuffix)
        }
    }

    /// 请求 GitHub Releases/latest 并解码为 UpdateInfo。
    public func latestRelease() async throws -> UpdateInfo {
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw UpdateCheckError.http(code)
        }
        return try JSONDecoder().decode(UpdateInfo.self, from: data)
    }
}
