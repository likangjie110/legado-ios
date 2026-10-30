import Foundation

/// 规则订阅的解析与原子应用；网络抓取和订阅更新时间由调用方管理。
public struct RuleSubscriptionService {
    public let importService: ImportService

    public init(importService: ImportService) {
        self.importService = importService
    }

    /// type：0 书源、1 RSS、2 正文替换、3 TXT 目录。
    /// applied 仅表示本次成功提交的条数；解析、写入或提交失败均为 0，并返回错误。
    public func apply(text: String, type: Int64) -> (applied: Int, error: String?) {
        let kind: ImportKind
        switch type {
        case 0: kind = .bookSource
        case 1: kind = .rssSource
        case 2: kind = .replaceRule
        case 3: kind = .txtTocRule
        default: return (0, "不支持的规则订阅类型：\(type)")
        }
        let result = importService.importText(text, as: kind)
        return (result.count, result.error)
    }
}
