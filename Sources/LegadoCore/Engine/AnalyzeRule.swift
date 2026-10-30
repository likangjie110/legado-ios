import Foundation
import SwiftSoup

/// JS 执行器抽象（v1：JavaScriptCore 实现见 `LegadoScriptEngine`）。
/// 约束为类类型：执行器以对象身份作 per-executor 队列/超时弃用的 key（`ObjectIdentifier`）。
public protocol JSScriptExecutor: AnyObject {
    func evaluate(_ script: String, bindings: [String: Any]) -> Any?
    /// 绝对单调截止时间，涵盖调用前的排队与执行；具备作用域的实现须同时限制原生桥权限。
    func evaluate(_ script: String, bindings: [String: Any], deadline: DispatchTime) -> Any?
}

public extension JSScriptExecutor {
    /// 兼容仅实现旧接口的执行器：过期任务不启动、不返回迟到结果；无法强制撤销任意自定义实现。
    func evaluate(_ script: String, bindings: [String: Any], deadline: DispatchTime) -> Any? {
        guard DispatchTime.now() < deadline else { return nil }
        let value = evaluate(script, bindings: bindings)
        return DispatchTime.now() < deadline ? value : nil
    }
}

/// 书源 `java`/`source` 桥（书源 JS 中可调用的对象，v1 核心子集）
public protocol JavaSourceBridge: AnyObject {
    var key: String { get }
    /// 持久数据写入（Android `source.put(key, value)`）
    func put(_ key: String, _ value: String) -> String
    /// 持久数据读取（Android `source.get(key)`）
    func get(_ key: String) -> String
    /// HTTP GET 文本（Android `java.ajax(url)`）
    func ajax(_ url: String) -> String
    /// HTTP 请求返回响应对象（Android `java.connect(url, headers)`，JS 侧包装为带 .body() 的对象）
    func connect(_ url: String, _ headers: String?) -> StrResponse
    /// 加载脚本文本（本地相对路径或 http URL，Android `java.importScript(path)`）
    func fetchScript(_ path: String) -> String
    func log(_ message: String)
    func toast(_ message: String)
    func base64Encode(_ str: String) -> String
    func base64Decode(_ str: String) -> String
    func md5Encode(_ str: String) -> String
    func randomUUID() -> String
    func getCookie(_ tag: String) -> String?
    /// 登录信息（Android `source.getLoginInfo()`，AES 加密存储；v1 内存）
    func getLoginInfo() -> String
    func putLoginInfo(_ info: String)
    /// 登录请求头（Android `source.getLoginHeader()`）
    func getLoginHeader() -> String
    func putLoginHeader(_ header: String)
    /// 求值预算开始：桥内同步网络等待不得超过 `deadline`（默认实现不设限）。
    /// 由 `LegadoScriptEngine` 在每次求值前调用，保证 JS 总预算与桥网络等待是同一份预算。
    func beginEvaluation(deadline: Date)
    /// 求值结束（清除预算）。
    func endEvaluation()
}

public extension JavaSourceBridge {
    // 默认无操作：非网络桥（测试 fake 等）无需感知求值预算。
    func beginEvaluation(deadline: Date) {}
    func endEvaluation() {}
}

/// 规则解析器核心（移植 Android `AnalyzeRule.kt`）。
///
/// 用法：`AnalyzeRule(...).setContent(html)`，然后 `getString("规则")` / `getStringList(...)`。
public final class AnalyzeRule {

    public enum Mode {
        case xpath, json, `default`, js, regex, webJs
    }

    // MARK: - 状态

    /// 规则变量存储（等价 RuleData）
    public private(set) var variables: [String: String]
    private weak var source: (any JavaSourceBridge)?
    private let engine: (any JSScriptExecutor)?

    private var content: Any?
    private var baseUrl: String?
    private var isJSON = false
    private var isRegex = false

    private var jsoupAnalyzer: JsoupAnalyzer?
    private var jsonPathAnalyzer: JsonPathAnalyzer?
    private var xpathAnalyzer: XPathAnalyzer?

    private var stringRuleCache: [String: [SourceRule]] = [:]
    private var regexCache: [String: NSRegularExpression?] = [:]

    private var book: [String: Any]?
    private var chapter: [String: Any]?

    public init(
        variables: [String: String] = [:],
        source: (any JavaSourceBridge)? = nil,
        engine: (any JSScriptExecutor)? = nil
    ) {
        self.variables = variables
        self.source = source
        self.engine = engine
    }

    // MARK: - 内容设置

    @discardableResult
    public func setContent(_ content: Any?, baseUrl: String? = nil) -> AnalyzeRule {
        // 书源/网络输入可能为空：空内容按“无匹配”处理，不崩溃（getString → ""，getElements → []）。
        self.content = content
        isJSON = content.map(isJSONLike) ?? false
        if let b = baseUrl { self.baseUrl = b }
        jsoupAnalyzer = nil
        jsonPathAnalyzer = nil
        xpathAnalyzer = nil
        return self
    }

    public func setBook(_ book: [String: Any]?) -> AnalyzeRule {
        self.book = book
        return self
    }

    public func setChapter(_ chapter: [String: Any]?) -> AnalyzeRule {
        self.chapter = chapter
        return self
    }

    // MARK: - 获取文本

    public func getString(_ ruleStr: String?, mContent: Any? = nil, isUrl: Bool = false) -> String {
        guard let ruleStr, !ruleStr.isEmpty else { return "" }
        let ruleList = splitSourceRuleCacheString(ruleStr)
        return getString(ruleList: ruleList, mContent: mContent, isUrl: isUrl)
    }

    /// getString（含 HTML 实体反转义，等价 Android unescapeHtml4）
    public func getString(_ ruleStr: String?, unescape: Bool) -> String {
        guard let ruleStr, !ruleStr.isEmpty else { return "" }
        let ruleList = splitSourceRuleCacheString(ruleStr)
        var str = getString(ruleList: ruleList)
        if unescape && str.contains("&") {
            str = (try? Entities.unescape(str)) ?? str
        }
        return str
    }

    private func getString(ruleList: [SourceRule], mContent: Any? = nil, isUrl: Bool = false) -> String {
        var result: Any?
        let content = mContent ?? self.content
        if content != nil && !ruleList.isEmpty {
            result = content
            // 字典内容：普通键直接访问；路径类规则落入循环按 JSONPath 分发
            // （对齐 Android：Gson LinkedTreeMap 直取键值；Jayway 返回的 Map 走规则分发）
            var dictProcessed = false
            if let dict = result as? [String: Any] {
                let sourceRule = ruleList[0]
                putRule(sourceRule.putMap)
                if sourceRule.hasSubstitution {
                    // 含 {{}}/@get/$n 占位：makeUpRule 后 rule 是替换出的字面量，
                    // 不能当字典键（否则 "/novels/api/book/{{$.book_id}}" 会被误判为普通键 → 返回空）
                } else {
                    sourceRule.makeUpRule(result)
                    if let v = dict[sourceRule.rule] {
                        result = v
                        dictProcessed = true
                        if !sourceRule.replaceRegex.isEmpty {
                            result = replaceRegex("\(result!)", rule: sourceRule)
                        }
                    } else if isPlainKey(sourceRule.rule) {
                        result = nil
                        dictProcessed = true
                    }
                }
            }
            if !dictProcessed {
                for sourceRule in ruleList {
                    putRule(sourceRule.putMap)
                    sourceRule.makeUpRule(result)
                    if result == nil { continue }
                    let rule = sourceRule.rule
                    if !rule.isEmpty {
                        result = dispatch(sourceRule.mode, rule: rule, result: result!, isUrl: isUrl)
                    }
                    if result != nil && !sourceRule.replaceRegex.isEmpty {
                        result = replaceRegex("\(result!)", rule: sourceRule)
                    }
                }
            }
        }
        if result == nil { result = "" }
        let str = "\(result!)"
        if isUrl {
            return str.isEmpty ? (baseUrl ?? "") : absoluteURL(str)
        }
        return str
    }

    // MARK: - 获取文本列表

    public func getStringList(_ rule: String?, mContent: Any? = nil, isUrl: Bool = false) -> [String]? {
        guard let rule, !rule.isEmpty else { return nil }
        let ruleList = splitSourceRuleCacheString(rule)
        return getStringList(ruleList: ruleList, mContent: mContent, isUrl: isUrl)
    }

    private func getStringList(ruleList: [SourceRule], mContent: Any? = nil, isUrl: Bool = false) -> [String]? {
        var result: Any?
        let content = mContent ?? self.content
        if content != nil && !ruleList.isEmpty {
            result = content
            var dictProcessed = false
            if let dict = result as? [String: Any] {
                let sourceRule = ruleList[0]
                putRule(sourceRule.putMap)
                if sourceRule.hasSubstitution {
                    // 同 getString：含占位替换的规则不走字典快捷分支
                } else {
                    sourceRule.makeUpRule(result)
                    if let v = dict[sourceRule.rule] {
                        result = v
                        dictProcessed = true
                        if !sourceRule.replaceRegex.isEmpty {
                            result = replaceRegex("\(result!)", rule: sourceRule)
                        }
                    } else if isPlainKey(sourceRule.rule) {
                        result = nil
                        dictProcessed = true
                    }
                }
            }
            if !dictProcessed {
                for sourceRule in ruleList {
                    putRule(sourceRule.putMap)
                    sourceRule.makeUpRule(result)
                    if result == nil { continue }
                    let rule = sourceRule.rule
                    if !rule.isEmpty {
                        result = dispatchList(sourceRule.mode, rule: rule, result: result!)
                    }
                    if result != nil && !sourceRule.replaceRegex.isEmpty {
                        if let list = result as? [Any] {
                            result = list.map { replaceRegex("\($0)", rule: sourceRule) }
                        } else {
                            result = replaceRegex("\(result!)", rule: sourceRule)
                        }
                    }
                }
            }
        }
        if result == nil { return nil }
        if let s = result as? String {
            result = s.components(separatedBy: "\n")
        }
        if isUrl {
            var urlList: [String] = []
            if let list = result as? [Any] {
                for url in list {
                    let absolute = absoluteURL("\(url)")
                    if !absolute.isEmpty && !urlList.contains(absolute) {
                        urlList.append(absolute)
                    }
                }
            }
            return urlList
        }
        return result as? [String]
    }

    // MARK: - 获取元素/列表

    public func getElement(_ ruleStr: String) -> Any? {
        guard !ruleStr.isEmpty else { return nil }
        var result: Any?
        let content = self.content
        let ruleList = splitSourceRule(ruleStr, allInOne: true)
        if content != nil && !ruleList.isEmpty {
            result = content
            for sourceRule in ruleList {
                putRule(sourceRule.putMap)
                sourceRule.makeUpRule(result)
                if result == nil { continue }
                let rule = sourceRule.rule
                result = switch sourceRule.mode {
                case .regex:
                    RegexAnalyzer.getElement(res: "\(result!)", regs: rule.split(separator: "&&").map(String.init).filter { !$0.isEmpty })
                case .js:
                    evalJS(rule, result: result)
                case .json:
                    getJsonPathAnalyzer(result!).getObject(rule)
                case .xpath:
                    getXPathAnalyzer(result!).getElements(rule)
                case .webJs:
                    unsupportedWebJs(rule)
                default:
                    getJsoupAnalyzer(result!).getElements(rule: rule)
                }
                if result != nil && !sourceRule.replaceRegex.isEmpty {
                    result = replaceRegex("\(result!)", rule: sourceRule)
                }
            }
        }
        return result
    }

    public func getElements(_ ruleStr: String) -> [Any] {
        var result: Any?
        let content = self.content
        let ruleList = splitSourceRule(ruleStr, allInOne: true)
        if content != nil && !ruleList.isEmpty {
            result = content
            for sourceRule in ruleList {
                putRule(sourceRule.putMap)
                // 与 getString/getStringList 对齐：列表规则同样需要 {{...}}/@get/$n 模板补全
                sourceRule.makeUpRule(result)
                if result == nil { continue }
                let rule = sourceRule.rule
                result = switch sourceRule.mode {
                case .regex:
                    RegexAnalyzer.getElements(res: "\(result!)", regs: rule.split(separator: "&&").map(String.init).filter { !$0.isEmpty })
                case .js:
                    evalJS(rule, result: result)
                case .json:
                    getJsonPathAnalyzer(result!).getList(rule) ?? []
                case .xpath:
                    getXPathAnalyzer(result!).getElements(rule) ?? []
                case .webJs:
                    unsupportedWebJs(rule)
                default:
                    getJsoupAnalyzer(result!).getElements(rule: rule)
                }
            }
        }
        return (result as? [Any]) ?? []
    }

    // MARK: - 分发

    private func dispatch(_ mode: Mode, rule: String, result: Any, isUrl: Bool = false) -> Any? {
        switch mode {
        case .js:
            return evalJS(rule, result: result)
        case .json:
            return getJsonPathAnalyzer(result).getString(rule)
        case .xpath:
            return getXPathAnalyzer(result).getString(rule)
        case .default:
            if isUrl {
                return getJsoupAnalyzer(result).getString0(rule)
            }
            return getJsoupAnalyzer(result).getString(rule)
        case .webJs:
            return unsupportedWebJs(rule)
        case .regex:
            return rule // getString/getStringList 语义：正则模式直接返回规则文本
        }
    }

    /// 列表场景分发（Default/Json 模式走 getStringList）
    private func dispatchList(_ mode: Mode, rule: String, result: Any) -> Any? {
        switch mode {
        case .js:
            return evalJS(rule, result: result)
        case .json:
            return getJsonPathAnalyzer(result).getStringList(rule)
        case .xpath:
            return getXPathAnalyzer(result).getStringList(rule)
        case .default:
            return getJsoupAnalyzer(result).getStringList(ruleStr: rule)
        case .webJs:
            return unsupportedWebJs(rule)
        case .regex:
            return rule
        }
    }

    /// 规则级 `@webjs:` 暂不支持（AnalyzeRule 为同步 API，无法安全驱动 WKWebView）。
    /// 统一产生可诊断日志，避免静默返回空让书源问题难以定位；URL 级 `webView`/`webJs` 仍受支持。
    private func unsupportedWebJs(_ rule: String) -> Any? {
        source?.log("规则级 @webjs 暂不支持（仅支持 URL 级 webView/webJs）：\(rule.prefix(120))")
        return nil
    }

    // MARK: - JS

    public func evalJS(_ jsStr: String, result: Any? = nil) -> Any? {
        guard let engine else { return nil }
        var bindings: [String: Any] = [:]
        if let source { bindings["java"] = source }
        if let source { bindings["source"] = source }
        bindings["result"] = result ?? [:]
        if let baseUrl { bindings["baseUrl"] = baseUrl }
        if let book { bindings["book"] = book }
        if let chapter { bindings["chapter"] = chapter }
        return engine.evaluate(jsStr, bindings: bindings)
    }

    // MARK: - 变量

    public func put(_ key: String, _ value: String) -> String {
        variables[key] = value
        if let source {
            _ = source.put(key, value)
        }
        return value
    }

    public func get(_ key: String) -> String {
        if let v = variables[key], !v.isEmpty { return v }
        return source?.get(key) ?? ""
    }

    private func putRule(_ map: [String: String]) {
        for (key, value) in map {
            _ = put(key, getString(value))
        }
    }

    // MARK: - 规则切分

    private func splitSourceRuleCacheString(_ ruleStr: String) -> [SourceRule] {
        if let cached = stringRuleCache[ruleStr] { return cached }
        let rules = splitSourceRule(ruleStr)
        if stringRuleCache.count > 64 {
            stringRuleCache.removeAll()
        }
        stringRuleCache[ruleStr] = rules
        return rules
    }

    /// 分解规则生成规则列表（JS_PATTERN/WebJS_PATTERN 切分）
    public func splitSourceRule(_ ruleStr: String?, allInOne: Bool = false) -> [SourceRule] {
        guard let ruleStr, !ruleStr.isEmpty else { return [] }
        var ruleList: [SourceRule] = []
        var mMode: Mode = .default
        var start = 0
        // 仅首字符为 ':' 时为 AllInOne（正则模式）
        if allInOne && ruleStr.hasPrefix(":") {
            mMode = .regex
            isRegex = true
            start = 1
        } else if isRegex {
            mMode = .regex
        }

        // JS_PATTERN: <js>(...)</js> 或 @js:(...)
        let jsPattern = try! NSRegularExpression(pattern: "<js>([\\w\\W]*?)</js>|@js:([\\w\\W]*)", options: [.caseInsensitive])
        let ns = ruleStr as NSString
        for m in jsPattern.matches(in: ruleStr, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > start {
                let tmp = ns.substring(with: NSRange(location: start, length: m.range.location - start))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !tmp.isEmpty { ruleList.append(SourceRule(tmp, mode: mMode, owner: self)) }
            }
            let jsContent: String
            if m.range(at: 2).location != NSNotFound {
                jsContent = ns.substring(with: m.range(at: 2))
            } else {
                jsContent = ns.substring(with: m.range(at: 1))
            }
            ruleList.append(SourceRule(jsContent, mode: .js, owner: self))
            start = m.range.location + m.range.length
        }
        // WebJS_PATTERN: @webjs:(...)
        let webJsPattern = try! NSRegularExpression(pattern: "@webjs:([\\w\\W]{5,})", options: [.caseInsensitive])
        for m in webJsPattern.matches(in: ruleStr, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > start {
                let tmp = ns.substring(with: NSRange(location: start, length: m.range.location - start))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !tmp.isEmpty { ruleList.append(SourceRule(tmp, mode: mMode, owner: self)) }
            }
            let content = ns.substring(with: m.range(at: 1))
            ruleList.append(SourceRule(content, mode: .webJs, owner: self))
            start = m.range.location + m.range.length
        }
        if ruleStr.count > start {
            let tmp = ns.substring(from: start).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tmp.isEmpty { ruleList.append(SourceRule(tmp, mode: mMode, owner: self)) }
        }
        return ruleList
    }

    private func getOrCreateSingleSourceRule(_ rule: String) -> [SourceRule] {
        if let cached = stringRuleCache[rule] { return cached }
        let rules = [SourceRule(rule, owner: self)]
        stringRuleCache[rule] = rules
        return rules
    }

    // MARK: - @put 规则

    private static let putPattern = try! NSRegularExpression(pattern: "@put:(\\{[^}]+?\\})", options: [.caseInsensitive])

    private func splitPutRule(_ ruleStr: String, putMap: inout [String: String]) -> String {
        var vRuleStr = ruleStr
        let ns = vRuleStr as NSString
        let matches = Self.putPattern.matches(in: vRuleStr, range: NSRange(location: 0, length: ns.length))
        for m in matches.reversed() {
            vRuleStr = (vRuleStr as NSString).replacingCharacters(in: m.range, with: "")
            let putJsonStr = ns.substring(with: m.range(at: 1))
            if let data = putJsonStr.data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                for (k, v) in dict { putMap[k] = v }
            }
        }
        return vRuleStr
    }

    // MARK: - 正则替换

    private static let regexPattern = try! NSRegularExpression(pattern: "\\$\\d{1,2}")

    private func compileRegexCache(_ regex: String) -> NSRegularExpression? {
        if let cached = regexCache[regex] { return cached }
        let compiled = try? NSRegularExpression(pattern: regex)
        if regexCache.count > 16 { regexCache.removeAll() }
        regexCache[regex] = compiled
        return compiled
    }

    private func replaceRegex(_ result: String, rule: SourceRule) -> String {
        guard !rule.replaceRegex.isEmpty else { return result }
        guard let regex = compileRegexCache(rule.replaceRegex) else { return result }
        let ns = result as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        if rule.replaceFirst {
            // ##match##replace### 获取第一个匹配到的结果并进行替换；无匹配返回 ""
            if let m = regex.firstMatch(in: result, range: fullRange) {
                return regex.stringByReplacingMatches(in: result, range: m.range(at: 0), withTemplate: rule.replacement)
            }
            return ""
        } else {
            return regex.stringByReplacingMatches(in: result, range: fullRange, withTemplate: rule.replacement)
        }
    }

    // MARK: - 解析器缓存

    private func getJsoupAnalyzer(_ o: Any) -> JsoupAnalyzer {
        if let content, isSameContent(o, content), let cached = jsoupAnalyzer {
            return cached
        }
        let analyzer = JsoupAnalyzer(doc: o)
        if let content, isSameContent(o, content) {
            jsoupAnalyzer = analyzer
        }
        return analyzer
    }

    private func getJsonPathAnalyzer(_ o: Any) -> JsonPathAnalyzer {
        if let content, isSameContent(o, content), let cached = jsonPathAnalyzer {
            return cached
        }
        let analyzer = JsonPathAnalyzer(json: o)
        if let content, isSameContent(o, content) {
            jsonPathAnalyzer = analyzer
        }
        return analyzer
    }

    private func getXPathAnalyzer(_ o: Any) -> XPathAnalyzer {
        if let content, isSameContent(o, content), let cached = xpathAnalyzer {
            return cached
        }
        let analyzer = XPathAnalyzer(doc: o)
        if let content, isSameContent(o, content) {
            xpathAnalyzer = analyzer
        }
        return analyzer
    }

    private func isSameContent(_ a: Any, _ b: Any) -> Bool {
        if let sa = a as? String, let sb = b as? String { return sa == sb }
        return false
    }

    /// 是否为普通键（无规则语法：$ / @ / # / { / 空格）
    private func isPlainKey(_ rule: String) -> Bool {
        !rule.contains("$")
            && !rule.contains("@")
            && !rule.contains("#")
            && !rule.contains("{")
            && !rule.contains("{{")
            && !rule.contains(" ")
    }

    // MARK: - URL

    /// 绝对 URL（对应 Android NetworkUtils.getAbsoluteURL 简化版）
    private func absoluteURL(_ url: String) -> String {
        if url.hasPrefix("data:") { return url }
        guard let base = baseUrl, !base.isEmpty else { return url }
        if url.hasPrefix("http://") || url.hasPrefix("https://") { return url }
        return URL(string: url, relativeTo: URL(string: base))?.absoluteString ?? url
    }

    // MARK: - SourceRule

    /// 单条规则（移植 Android `AnalyzeRule.SourceRule`）
    public final class SourceRule {
        fileprivate static let evalPattern = try! NSRegularExpression(
            pattern: "@get:\\{[^}]+?\\}|\\{\\{[\\w\\W]*?\\}\\}", options: [.caseInsensitive])

        fileprivate var mode: Mode
        fileprivate var rule: String = ""
        fileprivate var replaceRegex = ""
        fileprivate var replacement = ""
        fileprivate var replaceFirst = false
        fileprivate var putMap: [String: String] = [:]
        private var ruleParam: [String] = []
        private var ruleType: [Int] = []
        private let getRuleType = -2
        private let jsRuleType = -1
        private let defaultRuleType = 0
        private weak var owner: AnalyzeRule?

        /// 是否含 {{}}/@get/$n 占位替换（makeUpRule 后 rule 是替换出的字面量，不能当字典键访问）
        fileprivate var hasSubstitution: Bool {
            ruleType.contains { $0 != defaultRuleType }
        }

        fileprivate init(_ ruleStr: String, mode: Mode = .default, owner: AnalyzeRule) {
            self.owner = owner
            var rule = ruleStr
            var mMode = mode
            if mMode != .js && mMode != .regex {
                if ruleStr.lowercased().hasPrefix("@css:") {
                    mMode = .default
                } else if ruleStr.hasPrefix("@@") {
                    mMode = .default
                    rule = String(ruleStr.dropFirst(2))
                } else if ruleStr.lowercased().hasPrefix("@xpath:") {
                    mMode = .xpath
                    rule = String(ruleStr.dropFirst(7))
                } else if ruleStr.lowercased().hasPrefix("@json:") {
                    mMode = .json
                    rule = String(ruleStr.dropFirst(6))
                } else if owner.isJSON || ruleStr.hasPrefix("$.") || ruleStr.hasPrefix("$[") {
                    mMode = .json
                } else if ruleStr.hasPrefix("/") {
                    mMode = .xpath
                }
            }
            self.mode = mMode
            // 分离 @put
            var putMap: [String: String] = [:]
            rule = owner.splitPutRule(rule, putMap: &putMap)
            self.putMap = putMap
            // @get:{{}} 拆分
            var start = 0
            let ns = rule as NSString
            let evalMatches = Self.evalPattern.matches(in: rule, range: NSRange(location: 0, length: ns.length))
            if !evalMatches.isEmpty {
                let first = evalMatches[0]
                let tmp = ns.substring(with: NSRange(location: 0, length: first.range.location))
                if mMode != .js && mMode != .regex && (first.range.location == 0 || !tmp.contains("##")) {
                    self.mode = .regex
                    mMode = .regex
                }
                for m in evalMatches {
                    if m.range.location > start {
                        let tmp = ns.substring(with: NSRange(location: start, length: m.range.location - start))
                        splitRegex(tmp)
                    }
                    let matched = ns.substring(with: m.range)
                    if matched.lowercased().hasPrefix("@get:") {
                        ruleType.append(getRuleType)
                        ruleParam.append(String(matched.dropFirst(6).dropLast()))
                    } else if matched.hasPrefix("{{") {
                        ruleType.append(jsRuleType)
                        ruleParam.append(String(matched.dropFirst(2).dropLast(2)))
                    } else {
                        splitRegex(matched)
                    }
                    start = m.range.location + m.range.length
                }
            }
            if rule.count > start {
                splitRegex(ns.substring(from: start))
            }
            self.rule = rule
        }

        /// 拆分 `$1`…`$99` 引用
        private func splitRegex(_ ruleStr: String) {
            var start = 0
            let ns = ruleStr as NSString
            let matches = AnalyzeRule.regexPattern.matches(in: ruleStr, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                if m.range.location > start {
                    let tmp = ns.substring(with: NSRange(location: start, length: m.range.location - start))
                    ruleType.append(0)
                    ruleParam.append(tmp)
                }
                let matched = ns.substring(with: m.range)
                ruleType.append(Int(matched.dropFirst()) ?? 0)
                ruleParam.append(matched)
                start = m.range.location + m.range.length
            }
            if ruleStr.count > start {
                let tmp = ns.substring(from: start)
                ruleType.append(0)
                ruleParam.append(tmp)
            }
        }

        /// 替换 @get/{{}}/$n 后得到最终规则，并分离 ## 正则
        fileprivate func makeUpRule(_ result: Any?) {
            var infoVal = ""
            if !ruleParam.isEmpty {
                var index = ruleParam.count
                while index > 0 {
                    index -= 1
                    let regType = ruleType[index]
                    if regType > defaultRuleType {
                        // $n 引用上一结果列表
                        if let list = result as? [String], list.count > regType {
                            infoVal = list[regType] + infoVal
                        } else {
                            infoVal = ruleParam[index] + infoVal
                        }
                    } else if regType == jsRuleType {
                        let param = ruleParam[index]
                        if isRule(param) {
                            if let owner {
                                let ruleList = owner.getOrCreateSingleSourceRule(param)
                                infoVal = owner.getString(ruleList: ruleList) + infoVal
                            }
                        } else if let jsEval = owner?.evalJS(param, result: result) {
                            if let s = jsEval as? String {
                                infoVal = s + infoVal
                            } else if let d = jsEval as? Double, d.truncatingRemainder(dividingBy: 1) == 0 {
                                infoVal = String(format: "%.0f", d) + infoVal
                            } else {
                                infoVal = "\(jsEval)" + infoVal
                            }
                        }
                    } else if regType == getRuleType {
                        infoVal = (owner?.get(ruleParam[index]) ?? "") + infoVal
                    } else {
                        infoVal = ruleParam[index] + infoVal
                    }
                }
                rule = infoVal
            }
            // 分离正则表达式 ##
            let ruleStrS = rule.components(separatedBy: "##")
            rule = ruleStrS[0].trimmingCharacters(in: .whitespacesAndNewlines)
            if ruleStrS.count > 1 { replaceRegex = ruleStrS[1] }
            if ruleStrS.count > 2 { replacement = ruleStrS[2] }
            if ruleStrS.count > 3 { replaceFirst = true }
        }

        private func isRule(_ ruleStr: String) -> Bool {
            return ruleStr.hasPrefix("@")
                || ruleStr.hasPrefix("$.")
                || ruleStr.hasPrefix("$[")
                || ruleStr.hasPrefix("//")
        }
    }
}

// MARK: - 内容 JSON 判定

/// 内容是否为 JSON（`{...}` 或 `[...]` 开头）
func isJSONLike(_ value: Any) -> Bool {
    if let s = value as? String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasPrefix("{") || t.hasPrefix("[")
    }
    return value is [String: Any] || value is [Any]
}
