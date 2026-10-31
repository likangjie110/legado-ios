import Foundation
import Fuzi
import SwiftSoup

/// HTML 规则解析器（移植 Android `AnalyzeByJSoup.kt`，底层换 SwiftSoup）。
///
/// 支持阅读特有语法：
/// - `tag.div` / `class.x` / `id.x` / `children` / CSS 选择器
/// - 索引筛选：`tag.div!0:3`、`tag.div[-1, 3:-2:-10, 2]`（负索引、区间、步长、反向）
/// - 末段取值：`text` / `textNodes` / `ownText` / `html` / `all` / 属性名
/// - `@CSS:选择器` 走 CSS
public final class JsoupAnalyzer {

    private let root: Element

    public init(doc: Any) {
        self.root = JsoupAnalyzer.parse(doc)
    }

    private static func parse(_ doc: Any) -> Element {
        if let element = doc as? Element { return element }
        let text: String
        if let node = doc as? Fuzi.XMLElement {
            text = node.rawXML  // XPath 节点 → 原始片段，SwiftSoup 再解析
        } else {
            text = "\(doc)"
        }
        if text.lowercased().hasPrefix("<?xml") {
            return (try? SwiftSoup.parse(text, "", Parser.xmlParser())) ?? Document("")
        }
        return (try? SwiftSoup.parse(text)) ?? Document("")
    }

    // MARK: - 列表/文本

    /// 获取文本列表（`getStringList` 语义）
    public func getStringList(ruleStr: String) -> [String] {
        var textS: [String] = []
        if ruleStr.isEmpty { return textS }

        let sourceRule = SourceRule(ruleStr)

        if sourceRule.elementsRule.isEmpty {
            if let data = try? root.data() {
                textS.append(data)
            }
            return textS
        }

        let ruleAnalyzer = RuleAnalyzer(data: sourceRule.elementsRule)
        let ruleStrS = ruleAnalyzer.splitRule(["&&", "||", "%%"])

        var results: [[String]] = []
        for ruleStrX in ruleStrS {
            let temp: [String]?
            if sourceRule.isCss {
                let lastIndex = ruleStrX.lastIndex(of: "@").map { ruleStrX.distance(from: ruleStrX.startIndex, to: $0) } ?? -1
                if lastIndex >= 0 {
                    let selector = String(ruleStrX.prefix(lastIndex))
                    let lastRule = String(ruleStrX.suffix(from: ruleStrX.index(ruleStrX.startIndex, offsetBy: lastIndex + 1)))
                    let elements = (try? root.select(selector)) ?? Elements()
                    temp = getResultLast(elements: Array(elements), lastRule: lastRule)
                } else {
                    temp = getResultLast(elements: Array((try? root.select(ruleStrX)) ?? Elements()), lastRule: "text")
                }
            } else {
                temp = getResultList(ruleStr: ruleStrX)
            }
            if let temp, !temp.isEmpty {
                results.append(temp)
                if ruleAnalyzer.elementsType == "||" { break }
            }
        }
        if !results.isEmpty {
            if ruleAnalyzer.elementsType == "%%" {
                for i in results[0].indices {
                    for temp in results where i < temp.count {
                        textS.append(temp[i])
                    }
                }
            } else {
                for temp in results {
                    textS.append(contentsOf: temp)
                }
            }
        }
        return textS
    }

    /// 合并内容列表得到单个字符串（`getString` 语义）
    public func getString(_ ruleStr: String) -> String? {
        if ruleStr.isEmpty { return nil }
        let list = getStringList(ruleStr: ruleStr)
        if list.isEmpty { return nil }
        return list.count == 1 ? list.first : list.joined(separator: "\n")
    }

    /// 取首个字符串（`getString0` 语义）
    public func getString0(_ ruleStr: String) -> String {
        let list = getStringList(ruleStr: ruleStr)
        return list.first ?? ""
    }

    /// 获取元素列表（`getElements` 语义）
    public func getElements(rule: String) -> [Element] {
        getElements(temp: root, rule: rule)
    }

    // MARK: - 私有

    private func getElements(temp: Element?, rule: String) -> [Element] {
        if temp == nil || rule.isEmpty { return [] }
        let sourceRule = SourceRule(rule)
        let ruleAnalyzer = RuleAnalyzer(data: sourceRule.elementsRule)
        let ruleStrS = ruleAnalyzer.splitRule(["&&", "||", "%%"])

        var elementsList: [[Element]] = []
        if sourceRule.isCss {
            for ruleStr in ruleStrS {
                let tempS = (try? temp!.select(ruleStr)) ?? Elements()
                elementsList.append(Array(tempS))
                if !Array(tempS).isEmpty && ruleAnalyzer.elementsType == "||" { break }
            }
        } else {
            for ruleStr in ruleStrS {
                let rsRule = RuleAnalyzer(data: ruleStr)
                rsRule.trim()
                let rs = rsRule.splitRule(["@"])
                let el: [Element]
                if rs.count > 1 {
                    var elS: [Element] = [temp!]
                    for rl in rs {
                        var es: [Element] = []
                        for et in elS {
                            es.append(contentsOf: getElements(temp: et, rule: rl))
                        }
                        elS = es
                    }
                    el = elS
                } else {
                    el = ElementsSingle().getElementsSingle(temp: temp!, rule: ruleStr)
                }
                elementsList.append(el)
                if !el.isEmpty && ruleAnalyzer.elementsType == "||" { break }
            }
        }

        var elements: [Element] = []
        if !elementsList.isEmpty {
            if ruleAnalyzer.elementsType == "%%" {
                for i in 0..<elementsList[0].count {
                    for es in elementsList where i < es.count {
                        elements.append(es[i])
                    }
                }
            } else {
                for es in elementsList {
                    elements.append(contentsOf: es)
                }
            }
        }
        return elements
    }

    private func getResultList(ruleStr: String) -> [String]? {
        if ruleStr.isEmpty { return nil }
        var elements: [Element] = [root]

        let rule = RuleAnalyzer(data: ruleStr)
        rule.trim()
        let rules = rule.splitRule(["@"])

        let last = rules.count - 1
        for i in 0..<last {
            var es: [Element] = []
            for elt in elements {
                es.append(contentsOf: ElementsSingle().getElementsSingle(temp: elt, rule: rules[i]))
            }
            elements = es
        }
        return elements.isEmpty ? nil : getResultLast(elements: elements, lastRule: rules[last])
    }

    private func getResultLast(elements: [Element], lastRule: String) -> [String] {
        var textS: [String] = []
        switch lastRule {
        case "text":
            for element in elements {
                let text = (try? element.text()) ?? ""
                if !text.isEmpty { textS.append(text) }
            }
        case "textNodes":
            for element in elements {
                let contentEs = element.textNodes()
                let tn = contentEs.compactMap { node -> String? in
                    let text = node.text().trimmingCharacters(in: .whitespacesAndNewlines)
                    return text.isEmpty ? nil : text
                }
                if !tn.isEmpty { textS.append(tn.joined(separator: "\n")) }
            }
        case "ownText":
            for element in elements {
                let text = (try? element.ownText()) ?? ""
                if !text.isEmpty { textS.append(text) }
            }
        case "html":
            for element in elements {
                _ = try? element.select("script").remove()
                _ = try? element.select("style").remove()
            }
            let html = elements.compactMap { try? $0.outerHtml() }.joined()
            if !html.isEmpty { textS.append(html) }
        case "all":
            let html = elements.compactMap { try? $0.outerHtml() }.joined()
            if !html.isEmpty { textS.append(html) }
        default:
            for element in elements {
                let url = (try? element.attr(lastRule)) ?? ""
                if url.isEmpty || textS.contains(url) { continue }
                textS.append(url)
            }
        }
        return textS
    }

    // MARK: - SourceRule

    private struct SourceRule {
        var isCss = false
        var elementsRule: String

        init(_ ruleStr: String) {
            if ruleStr.lowercased().hasPrefix("@css:") {
                isCss = true
                elementsRule = String(ruleStr.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                elementsRule = ruleStr
            }
        }
    }
}

// MARK: - ElementsSingle

extension JsoupAnalyzer {
    /// 索引筛选器（移植 Android `AnalyzeByJSoup.ElementsSingle`）
    ///
    /// 1. 阅读原有写法：`tag.div.-1:10:2` 或 `tag.div!0:3`（':' 分隔索引，'!' 或 '.' 表示筛选方式，索引可为负）
    /// 2. jsonPath 类似 `[]` 索引写法：`tag.div[-1, 3:-2:-10, 2]`、`tag.div[-1:0]` 反向
    final class ElementsSingle {
        private var split: Character = "."
        private var beforeRule = ""
        private var indexDefault: [Int] = []
        private var indexes: [IndexEntry] = []

        private enum IndexEntry {
            case single(Int)
            case range(start: Int?, end: Int?, step: Int)
        }

        /// 按一条规则获取元素
        func getElementsSingle(temp: Element, rule: String) -> [Element] {
            findIndexSet(rule)

            // 获取所有元素
            var elements: [Element]
            if beforeRule.isEmpty {
                elements = Array(temp.children())
            } else {
                let rules = beforeRule.split(separator: ".").map(String.init)
                switch rules[0] {
                case "children":
                    elements = Array(temp.children())
                case "class":
                    elements = Array((try? temp.getElementsByClass(rules[1])) ?? Elements())
                case "tag":
                    elements = Array((try? temp.getElementsByTag(rules[1])) ?? Elements())
                case "id":
                    elements = Array((try? temp.select("#\(rules[1])")) ?? Elements())
                case "text":
                    elements = Array((try? temp.getElementsContainingOwnText(rules[1])) ?? Elements())
                default:
                    elements = Array((try? temp.select(beforeRule)) ?? Elements())
                }
            }

            let len = elements.count
            let lastIndexes = indexDefault.count - 1 >= 0 ? indexDefault.count - 1 : indexes.count - 1
            // 有序索引集合（保持插入顺序，与 Kotlin mutableSetOf 迭代序一致）
            var indexSet: [Int] = []
            func addIndex(_ i: Int) {
                if !indexSet.contains(i) { indexSet.append(i) }
            }

            if indexes.isEmpty {
                for ix in stride(from: lastIndexes, through: 0, by: -1) {
                    let it = indexDefault[ix]
                    if it >= 0 && it < len { addIndex(it) } else if it < 0 && len >= -it { addIndex(it + len) }
                }
            } else {
                for ix in stride(from: lastIndexes, through: 0, by: -1) {
                    switch indexes[ix] {
                    case .range(let startX, let endX, let stepX):
                        var start = startX ?? 0
                        if start < 0 { start += len }
                        var end = endX ?? (len - 1)
                        if end < 0 { end += len }
                        if (start < 0 && end < 0) || (start >= len && end >= len) { continue }
                        if start >= len { start = len - 1 } else if start < 0 { start = 0 }
                        if end >= len { end = len - 1 } else if end < 0 { end = 0 }
                        if start == end || stepX >= len {
                            addIndex(start)
                            continue
                        }
                        let step = stepX > 0 ? stepX : (-stepX < len ? stepX + len : 1)
                        if end > start {
                            var i = start
                            while i <= end {
                                addIndex(i)
                                i += step
                            }
                        } else {
                            var i = start
                            while i >= end {
                                addIndex(i)
                                i -= step
                            }
                        }
                    case .single(let it):
                        if it >= 0 && it < len { addIndex(it) } else if it < 0 && len >= -it { addIndex(it + len) }
                    }
                }
            }

            // 根据索引集合筛选元素
            if split == "!" {  // 排除
                var kept: [Element] = []
                for (i, e) in elements.enumerated() where !indexSet.contains(i) {
                    kept.append(e)
                }
                return kept
            } else if split == "." {  // 选择
                return indexSet.compactMap { elements.indices.contains($0) ? elements[$0] : nil }
            } else {
                return elements  // 无索引筛选，原样返回
            }
        }

        private func findIndexSet(_ rule: String) {
            let rus = rule.trimmingCharacters(in: .whitespacesAndNewlines)
            let chars = Array(rus)
            var len = rus.count
            var curInt: Int?
            var curMinus = false
            var curList: [Int?] = []
            var l = ""

            let head = rus.last == "]"

            if head {  // 常规索引写法 [index...]
                len -= 1  // 跳过尾部 ']'
                // Kotlin 原实现为 while(len-- >= 0)：进入循环体时 len 已减 1，这里用前置自减对齐
                scanLoop: while true {
                    len -= 1
                    if len < 0 { break }
                    let rl = chars[len]
                    if rl == " " { continue }
                    if rl.isNumber {
                        l = String(rl) + l
                    } else if rl == "-" {
                        curMinus = true
                    } else {
                        curInt = l.isEmpty ? nil : (curMinus ? -Int(l)! : Int(l)!)
                        switch rl {
                        case ":":
                            curList.append(curInt)
                        default:
                            if curList.isEmpty {
                                if curInt == nil { break scanLoop }  // 是 jsoup 选择器而非索引列表
                                indexes.append(.single(curInt!))
                            } else {
                                indexes.append(
                                    .range(
                                        start: curInt,
                                        end: curList.isEmpty ? nil : curList[curList.count - 1],
                                        step: curList.count == 2 ? (curList[0] ?? 1) : 1
                                    ))
                                curList.removeAll()
                            }
                            if rl == "!" {
                                split = "!"
                                var p = len - 1
                                while p > 0 && chars[p] == " " { p -= 1 }
                                len = p
                                // 注意：这里原实现 do-while 后 rl 已变，下面继续用 chars[len] 判断
                            }
                            if len < chars.count && chars[len] == "[" {
                                beforeRule = String(chars[0..<len])
                                return
                            }
                            if rl != "," { break scanLoop }
                        }
                        l = ""
                        curMinus = false
                    }
                }
            } else {  // 阅读原本写法
                while true {
                    len -= 1
                    if len < 0 { break }
                    let rl = chars[len]
                    if rl == " " { continue }
                    if rl.isNumber {
                        l = String(rl) + l
                    } else if rl == "-" {
                        curMinus = true
                    } else {
                        if rl == "!" || rl == "." || rl == ":" {
                            indexDefault.append(curMinus ? -Int(l)! : Int(l)!)
                            if rl != ":" {
                                split = rl
                                beforeRule = String(chars[0..<len])
                                return
                            }
                        } else {
                            break
                        }
                        l = ""
                        curMinus = false
                    }
                }
            }

            split = " "
            beforeRule = rus
        }
    }
}
