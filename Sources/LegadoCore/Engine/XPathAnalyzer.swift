import Foundation
import Fuzi

/// XPath 规则解析器（移植 Android `AnalyzeByXPath.kt`，底层换 Fuzi/libxml2）。
///
/// - 支持 `&&`/`||`/`%%` 组合与平衡嵌套切分
/// - 片段自动补 `<tr>`/`<table>` 包裹（对齐 strToJXDocument）
/// - 文本取 `stringValue`（等价 JXNode.asString()）
/// - 兼容 JsoupXpath 尾部 `@attr` 语法（`//a@href` → `//a/@href`，libxml2 要求）
public final class XPathAnalyzer {
    private let document: Fuzi.XMLDocument

    public init(doc: Any) {
        if let xml = doc as? Fuzi.XMLDocument {
            document = xml
            return
        }
        let text: String
        if let node = doc as? Fuzi.XMLElement {
            text = node.rawXML
        } else {
            text = "\(doc)"
        }
        var html = text
        if html.hasSuffix("</td>") {
            html = "<tr>\(html)</tr>"
        }
        if html.hasSuffix("</tr>") || html.hasSuffix("</tbody>") {
            html = "<table>\(html)</table>"
        }
        if html.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("<?xml") {
            document = (try? Fuzi.XMLDocument(string: html, encoding: .utf8)) ?? (try! Fuzi.XMLDocument(string: ""))
        } else {
            document = (try? Fuzi.HTMLDocument(string: html, encoding: .utf8)) ?? (try! Fuzi.XMLDocument(string: ""))
        }
    }

    // MARK: - 查询

    /// 转换 JsoupXpath 尾部属性语法 `...@attr` → `.../@attr`
    private func normalizePath(_ xPath: String) -> String {
        let pattern = #"@([A-Za-z_][\w.-]*)$"#
        if let range = xPath.range(of: pattern, options: .regularExpression) {
            // 仅当 @ 不在方括号内（谓词）时转换
            let prefix = String(xPath[xPath.startIndex..<range.lowerBound])
            if prefix.contains("[") && !prefix.components(separatedBy: "[").last!.contains("]") {
                return xPath // 在未闭合的谓词里，不转换
            }
            return prefix + "/" + xPath[range.lowerBound...]
        }
        return xPath
    }

    private func getResult(_ xPath: String) -> [Fuzi.XMLElement]? {
        let normalized = normalizePath(xPath)
        guard let nodes = try? document.xpath(normalized) else { return nil }
        return Array(nodes)
    }

    /// 获取元素列表（`getElements` 语义）
    public func getElements(_ xPath: String) -> [Fuzi.XMLElement]? {
        if xPath.isEmpty { return nil }
        let ruleAnalyzer = RuleAnalyzer(data: xPath)
        let rules = ruleAnalyzer.splitRule(["&&", "||", "%%"])
        if rules.count == 1 {
            return getResult(rules[0])
        }
        var results: [[Fuzi.XMLElement]] = []
        for rl in rules {
            if let temp = getElements(rl), !temp.isEmpty {
                results.append(temp)
                if ruleAnalyzer.elementsType == "||" { break }
            }
        }
        return mergeResults(results, type: ruleAnalyzer.elementsType)
    }

    /// 获取字符串列表（`getStringList` 语义）
    public func getStringList(_ xPath: String) -> [String] {
        var result: [String] = []
        let ruleAnalyzer = RuleAnalyzer(data: xPath)
        let rules = ruleAnalyzer.splitRule(["&&", "||", "%%"])
        if rules.count == 1 {
            if let nodes = getResult(xPath) {
                for node in nodes {
                    result.append(node.stringValue)
                }
            }
            return result
        }
        var results: [[String]] = []
        for rl in rules {
            let temp = getStringList(rl)
            if !temp.isEmpty {
                results.append(temp)
                if ruleAnalyzer.elementsType == "||" { break }
            }
        }
        return mergeResults(results, type: ruleAnalyzer.elementsType) ?? []
    }

    /// 获取单个字符串（`getString` 语义）
    public func getString(_ rule: String) -> String? {
        let ruleAnalyzer = RuleAnalyzer(data: rule)
        let rules = ruleAnalyzer.splitRule(["&&", "||"])
        if rules.count == 1 {
            if let nodes = getResult(rule) {
                return nodes.map { $0.stringValue }.joined(separator: "\n")
            }
            return nil
        }
        var textList: [String] = []
        for rl in rules {
            if let temp = getString(rl), !temp.isEmpty {
                textList.append(temp)
                if ruleAnalyzer.elementsType == "||" { break }
            }
        }
        return textList.joined(separator: "\n")
    }

    // MARK: - 合并

    private func mergeResults<T>(_ results: [[T]], type: String) -> [T]? {
        guard !results.isEmpty else { return nil }
        var merged: [T] = []
        if type == "%%" {
            for i in results[0].indices {
                for temp in results where i < temp.count {
                    merged.append(temp[i])
                }
            }
        } else {
            for temp in results {
                merged.append(contentsOf: temp)
            }
        }
        return merged
    }
}
