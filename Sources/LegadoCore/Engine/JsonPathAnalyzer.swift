import Foundation

/// JSONPath 规则解析器（移植 Android `AnalyzeByJSonPath.kt`）。
///
/// 解决阅读 "&&"/"||" 与 jsonPath 自带的 "&&"/"||" 冲突（用 RuleAnalyzer 平衡嵌套切分），
/// 以及 `{$.rule}` 形式内嵌规则匹配错误的问题。
public final class JsonPathAnalyzer {
    /// 已解析的 JSON 值树
    private let ctx: Any

    public init(json: Any) {
        if let s = json as? String {
            ctx = JsonPath.parse(s) ?? s
        } else {
            ctx = json
        }
    }

    public convenience init?(jsonString: String) {
        guard let parsed = JsonPath.parse(jsonString) else { return nil }
        self.init(json: parsed)
    }

    /// 获取单个字符串（`getString` 语义）
    public func getString(_ rule: String) -> String? {
        if rule.isEmpty { return nil }
        let ruleAnalyzer = RuleAnalyzer(data: rule, code: true)
        let rules = ruleAnalyzer.splitRule(["&&", "||"])

        if rules.count == 1 {
            ruleAnalyzer.reSetPos()
            var result = ruleAnalyzer.innerRule(inner: "{$.", startStep: 1, endStep: 1) { getString($0) }
            if result.isEmpty {
                // st 为空，表明无成功替换的内嵌规则
                if let ob = try? JsonPath.read(ctx, path: rule) {
                    if let list = ob as? [Any] {
                        result = list.map { "\($0)" }.joined(separator: "\n")
                    } else {
                        result = stringify(ob)
                    }
                }
            }
            return result
        } else {
            var textList: [String] = []
            for rl in rules {
                if let temp = getString(rl), !temp.isEmpty {
                    textList.append(temp)
                    if ruleAnalyzer.elementsType == "||" { break }
                }
            }
            return textList.isEmpty ? nil : textList.joined(separator: "\n")
        }
    }

    /// 获取字符串列表（`getStringList` 语义）
    public func getStringList(_ rule: String) -> [String] {
        var result: [String] = []
        if rule.isEmpty { return result }
        let ruleAnalyzer = RuleAnalyzer(data: rule, code: true)
        let rules = ruleAnalyzer.splitRule(["&&", "||", "%%"])

        if rules.count == 1 {
            ruleAnalyzer.reSetPos()
            let st = ruleAnalyzer.innerRule(inner: "{$.", startStep: 1, endStep: 1) { getString($0) }
            if st.isEmpty {
                if let obj = try? JsonPath.read(ctx, path: rule) {
                    if let list = obj as? [Any] {
                        for o in list { result.append(stringify(o)) }
                    } else {
                        result.append(stringify(obj))
                    }
                }
            } else {
                result.append(st)
            }
            return result
        } else {
            var results: [[String]] = []
            for rl in rules {
                let temp = getStringList(rl)
                if !temp.isEmpty {
                    results.append(temp)
                    if ruleAnalyzer.elementsType == "||" { break }
                }
            }
            if !results.isEmpty {
                if ruleAnalyzer.elementsType == "%%" {
                    for i in results[0].indices {
                        for temp in results where i < temp.count {
                            result.append(temp[i])
                        }
                    }
                } else {
                    for temp in results {
                        result.append(contentsOf: temp)
                    }
                }
            }
            return result
        }
    }

    /// 获取对象（`getObject` 语义）
    public func getObject(_ rule: String) -> Any? {
        try? JsonPath.read(ctx, path: rule)
    }

    /// 获取对象列表（`getList` 语义）
    public func getList(_ rule: String) -> [Any]? {
        var result: [Any] = []
        if rule.isEmpty { return result }
        let ruleAnalyzer = RuleAnalyzer(data: rule, code: true)
        let rules = ruleAnalyzer.splitRule(["&&", "||", "%%"])
        if rules.count == 1 {
            if let list = try? JsonPath.read(ctx, path: rules[0]) as? [Any] {
                return list
            }
        } else {
            var results: [[Any]] = []
            for rl in rules {
                if let temp = getList(rl), !temp.isEmpty {
                    results.append(temp)
                    if ruleAnalyzer.elementsType == "||" { break }
                }
            }
            if !results.isEmpty {
                if ruleAnalyzer.elementsType == "%%" {
                    for i in 0..<results[0].count {
                        for temp in results where i < temp.count {
                            result.append(temp[i])
                        }
                    }
                } else {
                    for temp in results {
                        result.append(contentsOf: temp)
                    }
                }
            }
        }
        return result
    }

    /// 值转字符串（对象转 JSON，保持可读性）
    private func stringify(_ value: Any) -> String {
        if let s = value as? String { return s }
        if let d = value as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: d) {
            return String(data: data, encoding: .utf8) ?? "\(value)"
        }
        if let a = value as? [Any], let data = try? JSONSerialization.data(withJSONObject: a) {
            return String(data: data, encoding: .utf8) ?? "\(value)"
        }
        return "\(value)"
    }
}
