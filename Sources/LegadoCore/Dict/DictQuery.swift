import Foundation

/// 词典查询结果（单条规则）。
public struct DictQueryResult: Identifiable, Equatable {
    public let id: String
    public let ruleName: String
    public let content: String
    public let error: String?

    public init(id: String, ruleName: String, content: String, error: String? = nil) {
        self.id = id
        self.ruleName = ruleName
        self.content = content
        self.error = error
    }
}

/// 词典查询（移植 Android `DictDialog` 查询链路）：
/// 对每个启用规则 `AnalyzeUrl(urlRule, key=word)` 请求 → `AnalyzeRule.getString(showRule)` 抽取，
/// 各规则并行执行。
public enum DictQuery {

    /// 并行查询全部规则，按规则名排序返回。
    public static func query(
        word: String,
        rules: [DictRule],
        client: HttpClient,
        webJsExecutor: (any WebJsExecutor)? = nil
    ) async -> [DictQueryResult] {
        guard !word.isEmpty, !rules.isEmpty else { return [] }
        return await withTaskGroup(of: DictQueryResult?.self) { group in
            for rule in rules {
                group.addTask {
                    await queryOne(word: word, rule: rule, client: client, webJsExecutor: webJsExecutor)
                }
            }
            var results: [DictQueryResult] = []
            for await r in group {
                if let r { results.append(r) }
            }
            return results.sorted { $0.id < $1.id }
        }
    }

    private static func queryOne(
        word: String,
        rule: DictRule,
        client: HttpClient,
        webJsExecutor: (any WebJsExecutor)?
    ) async -> DictQueryResult? {
        guard !rule.urlRule.isEmpty else { return nil }
        let bridge = DefaultJavaSourceBridge(key: rule.name, client: client)
        let engine = LegadoScriptEngine(bridge: bridge)
        let analyzeUrl = AnalyzeUrl(
            mUrl: rule.urlRule, key: word, baseUrl: rule.urlRule,
            source: bridge, engine: engine, client: client,
            webJsExecutor: webJsExecutor
        )
        analyzeUrl.initUrl()
        do {
            let res = try await analyzeUrl.getStrResponse()
            let analyze = AnalyzeRule(variables: [:], source: bridge, engine: engine)
            analyze.setContent(res.body, baseUrl: res.url)
            let showRule = rule.showRule.isEmpty ? "$" : rule.showRule
            let value = analyze.getString(showRule)
            return DictQueryResult(id: rule.name, ruleName: rule.name, content: value)
        } catch {
            return DictQueryResult(id: rule.name, ruleName: rule.name, content: "", error: error.localizedDescription)
        }
    }
}
