import Foundation

/// 默认数据安装（等价 Android DefaultData）。
/// 首次启动时把内置书源（legado-E defaultData/bookSources.json）与内置 TXT 目录规则写入对应表（表空时）。
public enum DefaultData {

    /// 安装默认书源（书源表为空时）
    public static func installDefaultSources(into repo: BookSourceRepository) throws {
        let existing = try repo.allSources()
        guard existing.isEmpty else { return }
        guard let url = Bundle.module.url(forResource: "defaultBookSources", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = String(data: data, encoding: .utf8) else { return }
        let sources = BookSourceImporter.parse(json)
        for source in sources {
            try repo.saveSource(source)
        }
    }

    /// 内置 TXT 目录规则（表空时安装，等价 Android「导入默认规则」）
    public static let defaultTxtTocRules: [(name: String, rule: String)] = [
        ("中文数字章节", #"^第\s*[0-9一二三四五六七八九十百千万零〇两]+\s*[章节回卷部集篇].*"#),
        ("方括号章节", #"^[【\[]\s*[0-9一二三四五六七八九十百千万零〇两]+\s*[章节回卷部集篇]\s*[】\]]"#),
        ("英文 Chapter", #"^[Cc][Hh][Aa][Pp][Tt][Ee][Rr]\s+[0-9IVXLCivxl]+.*"#),
        ("英文 Part", #"^[Pp][Aa][Rr][Tt]\s+[0-9IVXLCivxl]+.*"#),
    ]

    /// 安装默认 TXT 目录规则（表空时）
    public static func installDefaultTxtTocRules(into repo: SystemRepository) throws {
        let existing = try repo.allTxtTocRules()
        guard existing.isEmpty else { return }
        for (i, item) in defaultTxtTocRules.enumerated() {
            var rule = TxtTocRule()
            rule.id = Int64(Date().timeIntervalSince1970 * 1000) + Int64(i)
            rule.name = item.name
            rule.rule = item.rule
            rule.enable = true
            rule.serialNumber = Int64(i)
            try repo.saveTxtTocRule(rule)
        }
    }

    /// 导入内置 TXT 目录规则（按名称去重，幂等；返回新增条数，等价 Android「导入默认规则」）。
    /// 与 `installDefaultTxtTocRules`（仅表空时）不同：表已有规则时仍补缺，便于用户一键补充。
    public static func importTxtTocDefaultRules(into repo: SystemRepository) throws -> Int {
        let existing = try repo.allTxtTocRules()
        let existingNames = Set(existing.map { $0.name })
        var added = 0
        for (i, item) in defaultTxtTocRules.enumerated() {
            guard !existingNames.contains(item.name) else { continue }
            var rule = TxtTocRule()
            rule.id = Int64(Date().timeIntervalSince1970 * 1000) + Int64(i)
            rule.name = item.name
            rule.rule = item.rule
            rule.enable = true
            rule.serialNumber = Int64(i)
            try repo.saveTxtTocRule(rule)
            added += 1
        }
        return added
    }

    /// 内置默认词典规则（A 方案，best-effort：解析层可测，线上可用性随第三方接口波动）。
    /// 用户点击「导入默认」即显式接受该 best-effort 默认（在线取有道 jsonapi，字段可能随接口变化，
    /// 失败时该项显示错误但不影响其它项）。
    public static let defaultDictRules: [(name: String, urlRule: String, showRule: String)] = [
        ("有道词典", "https://dict.youdao.com/jsonapi?q={{key}}", "$.ec.word.trs[0].tr[0].l.i[0]"),
    ]

    /// 导入内置默认词典规则（按 name 去重幂等，返回新增条数）。
    /// 与仅表空时安装不同：表已有规则时仍补缺，便于用户一键补充。
    public static func importDefaultDictRules(into repo: SystemRepository) throws -> Int {
        let existing = try repo.allDictRules()
        let existingNames = Set(existing.map { $0.name })
        var added = 0
        for (i, item) in defaultDictRules.enumerated() {
            guard !existingNames.contains(item.name) else { continue }
            var rule = DictRule()
            rule.name = item.name
            rule.urlRule = item.urlRule
            rule.showRule = item.showRule
            rule.enabled = true
            rule.sortNumber = Int64(i)
            try repo.saveDictRule(rule)
            added += 1
        }
        return added
    }
}

