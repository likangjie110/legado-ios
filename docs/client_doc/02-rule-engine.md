# 02 规则引擎（AnalyzeRule / 解析器 / JS 引擎）

> 状态：已核实（2026-10-31，基于当前工作区源码与 R2 全量 Core 测试）
> 来源：`Sources/LegadoCore/Engine/`；`Tests/LegadoCoreTests/Engine*Tests.swift`、`LegadoScript*Tests.swift`、`KuwoRuleTests.swift` 等
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

把书源/词典/RSS 的规则字符串解析为文本、列表或节点。`AnalyzeRule` 是唯一入口，按 `Mode` 分派给 Regex/JsonPath/Jsoup/XPath；`RuleAnalyzer` 只做平衡嵌套切分；JS 由 `LegadoScriptEngine` 执行并注入 `java`/`source` 桥。边界止于“规则 + 内容 → 内存值”，网络、持久化、书源模型分别由 WebBook/AnalyzeUrl、SourceBridgeRegistry、Data/Records 承担。

## 2. AnalyzeRule

- 状态：`variables`（`Sources/LegadoCore/Engine/AnalyzeRule.swift:72`）；`setContent`（`:104`，`nil` 按空内容处理：getString → ""、getElements → []，不崩溃；JSON 判定 `:762`）；`setBook`/`setChapter`（`:115`/`:120`，全仓无调用者）。
- 切分：`splitSourceRule`（`:428`）先按 `<js>`/`@js:`（`:443`）、`@webjs:`（`:461`）分段；`@put:{...}`（`:490`）；SourceRule 前缀分派（`:623-637`：`@css`、`@@`、`@xpath`、`@json`、`$.`、`$[`、`/`）；`@get:`、`{{}}`、`$n` 解析（`:597-701`）；`makeUpRule`（`:704`）拼回规则并拆 `##`（`:743-747`）。
- API：
  - `getString(_:isUrl:)`（`:127`）：字典快捷键（`:147-170`）与 `getStringList` 共用 `dictionaryShortcut`（`:239-260`）；失败返回 `""`（`:172-177`）；`isUrl` 且结果为空时回 `baseUrl`（`:174-175`）。
  - `getString(unescape:)`（`:134`）；`getStringList`（`:197`）：失败 `nil`（`:247`），按换行拆分（`:248-250`），URL 去重（`:251-261`）。
  - `getElement`（`:268`）：`allInOne`（`:272`），含 `makeUpRule`（`:277`）；`getElements`（`:302`）：同样先 `makeUpRule`（`:311`），列表规则中的 `{{...}}`/`@get`/`$n` 模板可展开。
  - `evalJS`（`:382`）：注入 `java`/`source`/`result`/`baseUrl`/`book`/`chapter`。
- 结果类型：`content` 为 `Any?`（String/字典/数组/Fuzi 节点），输出 `String`、`[String]?`、`Any?`、`[Any]`。
- 固定规则正则集中在 `SourceRulePatterns`（`Sources/LegadoCore/Engine/SourceRulePatterns.swift:3-40`），以可失败编译和空匹配兜底替代固定字面量 `try!`；`splitSourceRule`、`AnalyzeUrl` 共用同一组模式。

## 3. 解析器

- XML/HTML 文档统一通过 `MarkupDocumentParser` 在 UTF-8 缓冲闭包内完成 Fuzi 解析，不让临时指针逃逸；XPath 解析失败保留 nil 文档并返回空结果，避免外部输入触发强制解包。`JsoupAnalyzer` 解析失败返回空 `Document`（`Sources/LegadoCore/Engine/JsoupAnalyzer.swift:20-31`）。Debug 与 Release 都覆盖临时字符串和 XML 往返（`Sources/LegadoCore/Engine/MarkupDocumentParser.swift:7`、`:15`；`Sources/LegadoCore/Engine/XPathAnalyzer.swift:11`、`:32`、`:54`；`Tests/LegadoCoreTests/MarkupParsingTests.swift:6`）。

不存在 `RuleAnalyzer` 协议；`AnalyzeRule` 用 `Mode` switch 分派（`AnalyzeRule.swift:335-369`）。`RuleAnalyzer` 是切分器：平衡扫描 `[]`/`()` 与引号/转义，`chompCodeBalanced`（`RuleAnalyzer.swift:84`，JSON/JS）、`chompRuleBalanced`（`:114`，XPath/Jsoup）、`splitRule`（`:145`）、`innerRule`（`:270`/`:295`）；多分隔符只认首个匹配。

| 解析器 | 能力 | 限制 | 锚点 |
|---|---|---|---|
| `RegexAnalyzer` | `&&` 串行；`getElement` 取首个匹配全部分组，`getElements` 取全部匹配 | 无超时 | `RegexAnalyzer.swift:11`、`:26`、`:42` |
| `JsonPathAnalyzer` | `code:true` 保护筛选器；`getString` 支持 `&&`/`||`（`:25-54`），列表支持 `&&`/`||`/`%%`（`:57-142`）；`{$.x}` 内嵌（`:32`/`:65`）；对象 JSON 化（`:145`） | 仅子集：单引号键、单索引，无切片/并集/`length()`/函数 | `JsonPathAnalyzer.swift`；语法见 `JsonPath.swift:5-9`、`:59`、`:26`、`:188`、`:203`、`:219` |
| `JsoupAnalyzer` | `@CSS:`（`:232-239`）；tag/class/id/children/text（`:270-284`）；索引 `!0:3`、`[-1,3:-2:2]`（`:250-343`）；末段 text/textNodes/ownText/html/all/属性（`:184-224`，属性去重 `:219`） | — | `JsoupAnalyzer.swift:37`、`:184`、`:262` |
| `XPathAnalyzer` | Fuzi/libxml2；td/tr/tbody 片段包裹（`:25-30`）；尾部 `@attr` → `/@attr`（`:41-52`）；`&&`/`||`/`%%` 合并；文本取 `stringValue` | 命名空间需扁平化（见 EPUB） | `XPathAnalyzer.swift:41`、`:61`、`:79`、`:103` |

## 4. JS 引擎与 java 桥

- `JSScriptExecutor` 保留 `evaluate(_:bindings:)`，并要求带 `deadline: DispatchTime` 的兼容重载；仅实现旧方法的自定义 executor 使用默认实现，过期不启动、迟到结果返回 nil，但不能强制撤销其任意在途副作用（`Sources/LegadoCore/Engine/AnalyzeRule.swift:6-17`）。`ContentProcessor` 在入队前创建绝对单调 deadline，worker、外层等待和协议调用共享该值，排队过期则直接丢弃（`Sources/LegadoCore/Parsers/ContentProcessor.swift:185-203`）。
- `LegadoScriptEngine` 保留同步 `evaluate` 与每引擎独立 VM；正常求值复用上下文，兼容跨次定义的 `source.header` 和 jsLib 函数。槽位在实际准入后创建，VM 在槽位队列中构造；超时仅弃用，下一次准入才建 replacement（`Sources/LegadoCore/Engine/LegadoScriptEngine.swift:42`、`:59`、`:98`、`:133`、`:145`）。带 deadline 的重载取外层与自身 timeout（默认 5s）较早者，贯通准入、工作队列和执行 scope；非正/非有限 timeout 拒绝，极大有限值饱和为 `distantFuture`，不溢出。达到 `maxRebuilds`（默认 3，累计超时次数）后本引擎拒绝后续求值，过期未启动和准入拒绝不消耗次数（`:63-91`、`:113`、`:138`）。
- 所有默认新引擎共享 `ScriptExecutionBudget.shared`，最多 4 个在途执行。配额、bridge 对象身份和真实 source key 在一次准入中占用，直到工作线程真正退出才释放；超时返回和销毁 engine 不释放仍在运行的执行。等待超出本次预算返回 nil 并输出配额/隔离诊断；剩余时间在同一次 `now` 检查后相减（`Sources/LegadoCore/Engine/ScriptExecutionBudget.swift:6`、`:19`、`:31`、`:39`；`LegadoScriptEngine.swift:87`、`:105`）。局部预算可通过内部初始化器注入，source 互斥仍跨预算共享；空 key／占位 `default-source` 仅按 bridge 身份隔离，独立默认 bridge 保持互不影响（`LegadoScriptEngine.swift:46`、`:51`；`ScriptExecutionBudget.swift:9`）。
- 每次求值有独立 `ScriptExecutionScope`，桥入口同时检查撤销标记与绝对 deadline：外层规则已超时，即使内层看门狗尚未返回，旧执行也无桥权限。撤销不作用于 executor 的后续 scope；槽位还校验本次求值身份，迟到看门狗不会弃用后续求值（`ScriptExecutionBudget.swift:77`、`:105`、`:124`；`LegadoScriptEngine.swift:91`、`:122`、`:136`）。`java`、`source` 及脚本保存的函数引用都受检查，失效后不进入原生桥；`connect` 保留 body/code/url 对象；`connect`/`importScript` 闭包弱引用 context，避免互相保留（`:203`、`:231`、`:248`）。
- `importScript` 仍仅允许 http/https 或无 scheme 的 Bundle 路径，脚本上限 1MiB；取回脚本后再次检查作用域，嵌套求值沿用外层预算（`LegadoScriptEngine.swift:20`、`:193`、`:248`）。`bindings` 禁止覆盖 java/source（`:159`）。
- `DefaultJavaSourceBridge`：内存 storage + `NSLock`（`DefaultJavaSourceBridge.swift:10`、`:69`）；`defaultHeaders` 承载书源 `source.header`，ajax 直接使用，connect 显式 headers 覆盖默认（`:21`、`:82`、`:86`）。同步网络等待取 min(30s, 当前作用域剩余预算)，过期时不再保底等待 50ms；Task 发请求前及返回后均检查取消/作用域，退出等待时取消 Task，响应通过锁交接，失败/取消返回 `""`／code `-7`（`:51`、`:93`、`:113`、`:118`）。`beginEvaluation`/`endEvaluation` 保留兼容；引擎求值在执行线程内传递作用域，避免旧请求清理覆盖新请求预算（`LegadoScriptEngine.swift:114`；`DefaultJavaSourceBridge.swift:38`）。`fetchScript`（`:133`）、base64/MD5（`:157`）、cookie/登录态（`:175`、`:188`）、headers JSON 解析（`:215`）保持原接口。
- `DefaultJavaSourceBridge`：内存 storage + `NSLock`（`DefaultJavaSourceBridge.swift:10`、`:69`）；`defaultHeaders` 承载书源 `source.header`，ajax 直接使用，connect 显式 headers 覆盖默认（`:21`、`:82`、`:86`）。同步网络等待取 min(30s, 当前作用域剩余预算)，过期时不再保底等待 50ms；Task 发请求前及返回后均检查取消/作用域，退出等待时取消 Task，响应通过锁交接，失败/取消返回 `""`／code `-7`（`:51`、`:93`、`:113`、`:118`）。`beginEvaluation`/`endEvaluation` 保留兼容；引擎求值在执行线程内传递作用域，避免旧请求清理覆盖新请求预算（`LegadoScriptEngine.swift:114`；`DefaultJavaSourceBridge.swift:38`）。`fetchScript`（`:133`）、base64/MD5（`:157`）、cookie/登录态（`:175`、`:188`）、headers JSON 解析（`:215`）保持原接口。Core 诊断写入 `OSLog`，调用方仍可通过 `onLog` 接管 source bridge 日志（`Sources/LegadoCore/CoreLogger.swift:3-8`；`DefaultJavaSourceBridge.swift:142-148`）。
- `SourceBridgeRegistry` 按 `sourceUrl` 会话级复用 bridge（`Sources/LegadoCore/WebBook/SourceBridgeRegistry.swift:11-20`）。

## 5. 组合与错误语义

- `&&` 拼接全部非空；`||` 取首个非空后 break；`%%` 按索引交错合并（各分析器内实现）。
- 失败不抛异常：`getString` → `""`，`getStringList` → `nil`，`getElement` → `nil`，`getElements` → `[]`。
- 边界差异：JsonPath `getString` 单规则失败 `""`、多规则失败 `nil`；XPath `getString` 单规则无节点 `nil`、多规则合并可能 `""`；Jsoup `getString` 空列表 `nil`、`getString0` `""`。
- `##` 四段式无匹配返回 `""`（`AnalyzeRule.swift:523-527`），非法正则原样返回（`:519`），无 engine 时 JS 返回 `nil`（`:383`）。

## 6. 与 WebBook / Data 交互

- `WebBook.makeEngine` 创建 bridge + engine（`Sources/LegadoCore/WebBook/WebBook.swift:328-352`）；各 `analyze*` 新建 `AnalyzeRule` 并 `setContent`（`:454`、`:548`、`:612`、`:673`）；search/bookInfo/toc/content 调 `getElements`/`getString(,isUrl:)`（`:477`、`:511-533`、`:614-637`、`:675-680`）；`preUpdateJs`（`:166-169`）；bridge/engine 传入 `AnalyzeUrl`（`:354-373`），其 `evalJS` 在 `AnalyzeUrl.swift:232-243`。
- `DictQuery` 同链路（`Sources/LegadoCore/Dict/DictQuery.swift:62-65`）；App 规则调试页 `App/Views/RssEditViews.swift:168`、`App/Views/BookSourceDebugView.swift:68`。
- `BookSource` 的 `ruleSearch/ruleBookInfo/ruleToc/ruleContent` 为字符串字段（`Sources/LegadoCore/Data/Records/BookSource.swift:36-44`）。

## 7. 当前状态与限制

- Engine 内无 TODO/FIXME 字面量。
- 未实现/未接线：规则级 `@webjs:` 不支持，分派返回 nil 并写 `source.log` 诊断（`AnalyzeRule.swift:348`、`:366`、`:375-377`），WebJs 仅 AnalyzeUrl 选项链路（`AnalyzeUrl.swift:291-305`）；`setBook`/`setChapter` 未接线；`getString` 的 `:` 正则仅在 `getElement(s)` 生效，`dispatch .regex` 直接返回规则文本（`AnalyzeRule.swift:350-351`）。
- 异常输入语义：`RuleAnalyzer` 不平衡筛选器不再 `fatalError`，记录 `parseError` 并把剩余文本作为末段规则容错返回（`RuleAnalyzer.swift:20-26`、`:205-211`、`:256-262`）；`RegexAnalyzer` 对空规则/越界索引直接返回 nil/[]（`RegexAnalyzer.swift:12`、`:27`）。
- 执行限制：不使用 JavaScriptCore 私有中断 API。无法自然结束的脚本会持续占用一个配额及其 bridge/source；默认预算耗尽时后续请求在自己的截止时间内返回 nil，不能保证继续服务。桥检查限制新的原生调用，不能回滚此前已进入的任意原生方法；默认网络等待会取消对应 Task（`LegadoScriptEngine.swift:105`、`:122`；`ScriptExecutionBudget.swift:19`、`:129`；`DefaultJavaSourceBridge.swift:113`）。
- 其他风险：字符串正则无超时；`isRegex` 粘滞（`AnalyzeRule.swift:434-440`）；storage/loginInfo 仅内存（`DefaultJavaSourceBridge.swift:10`、`:188`）；`setCookie` 未暴露给 JS（`:182`、`LegadoScriptEngine.swift:203`）；`AnalyzeRule` 缓存无锁。
- JsonPath 仅子集（见 §3）。

## 8. 测试覆盖

- `EngineRuleTests.swift`：RuleAnalyzer 6 例（`:8-53`）、Regex 4 例（`:59-78`）、JsonPath 7 例（`:86-127`）。
- `EngineJsoupAndScriptTests.swift`：Jsoup 6 例（`:17-49`）、AnalyzeRule 端到端 6 例（`:55-100`）、ScriptEngine 6 例（`:106-180`）。
- `EngineXPathTests.swift`：XPath 5 例 + AnalyzeRule 集成（`:17-56`）。
- `KuwoRuleTests.swift`：4 例（`:62-119`）。
- `LegadoScriptEngineSecurityTests.swift`：7 例（`:8`、`:31`、`:58`、`:74`），覆盖 VM 隔离、有限脚本超时、恢复及 `maxRebuilds` 上限；超时测试使用独立 key 和局部预算，不遗留硬循环。
- `LegadoScriptExecutionTests.swift`：14 例（`:8`、`:42`、`:58`、`:73`、`:92`、`:117`、`:133`、`:148`、`:160`、`:173`、`:186`、`:203`、`:221`、`:233`），覆盖超时后桥调用及保存的函数引用、跨 engine/bridge/source/局部预算隔离、默认全局配额、等待和真正结束后的恢复、惰性槽位、占位 key、极短截止时间、嵌套脚本、真实 URLSession 取消、正常桥/库/响应包装与同引擎并发。
- `LegadoScriptDeadlineTests.swift:6`、`:19`、`:33`、`:45`、`:54`、`:64`：6 例（含参数化场景），覆盖过期不建槽、协议分派到真实 deadline 实现、内外截止时间较早者、极大/负数/非有限 timeout，以及仅实现旧接口的执行器兼容。`ContentProcessorTests.swift:316`、`:336`、`:351`、`:371`、`:392` 验证规则 deadline 撤权、回调、排队过期、准入和执行共用预算。
- 其他：`WebBookFixTests.swift:40-131`、`WebBookSearchTests.swift:46`、`AnalyzeUrlTests.swift:21-49`、`ParserTests.swift:95-106`、`DictQueryDefaultRuleTests.swift:40`。
- `AnalyzeRuleDictionaryTests.swift:7-35` 覆盖字典普通键、列表、JSONPath、缺失键和模板替换；R2 定向规则 / WebBook 套件 51 tests / 12 suites 通过，Core 全量为 753 tests / 129 suites。
- 新增防护/兼容：`RuleAnalyzerSafetyTests`（不平衡规则/空内容/空模板正则/@webjs 诊断）、`BookSourceCompatibilityTests`（列表模板、source.header、内联/远程 jsLib、java.ajax header）、`DefaultBookSourceRegressionTests`（内置真实书源搜索/目录）。
- 空白：`%%` 合并断言、XPath `||`/`%%`、`@put`/`@get`/`$n`/四段 `##`、规则级 webJs。

## 9. 关键锚点

- `Sources/LegadoCore/Engine/AnalyzeRule.swift:6` — JS 执行器兼容 deadline API
- `Sources/LegadoCore/Engine/AnalyzeRule.swift:127` — `getString` 入口
- `AnalyzeRule.swift:239` — `dictionaryShortcut` 共享字典快捷路径
- `AnalyzeRule.swift:197` — `getStringList`
- `AnalyzeRule.swift:268` — `getElement`
- `AnalyzeRule.swift:302` — `getElements`（含 `makeUpRule`，`:311`）
- `AnalyzeRule.swift:382` — `evalJS` 绑定
- `AnalyzeRule.swift:428` — JS/WebJS 规则切分
- `Sources/LegadoCore/Engine/SourceRulePatterns.swift:3` — 共享可失败正则模式
- `AnalyzeRule.swift:623` — SourceRule 前缀判定
- `AnalyzeRule.swift:704` — `makeUpRule` 与 `##` 拆分
- `Sources/LegadoCore/Engine/RuleAnalyzer.swift:145` — `splitRule` 平衡切分
- `RuleAnalyzer.swift:207` — 不平衡记录 `parseError`（容错返回）
- `Sources/LegadoCore/Engine/RegexAnalyzer.swift:12` — `getElement` 边界防护
- `RegexAnalyzer.swift:27` — `getElements` 空规则/越界防护
- `Sources/LegadoCore/Engine/JsonPath.swift:59` — tokenize
- `JsonPath.swift:219` — 过滤表达式求值
- `Sources/LegadoCore/Engine/JsonPathAnalyzer.swift:25` — `getString` 与 `&&`/`||`
- `Sources/LegadoCore/Engine/JsoupAnalyzer.swift:37` — `getStringList`
- `JsoupAnalyzer.swift:184` — 末段取值
- `JsoupAnalyzer.swift:262` — ElementsSingle 索引
- `Sources/LegadoCore/Engine/XPathAnalyzer.swift:41` — 尾部 `@attr` 归一化
- `Sources/LegadoCore/Engine/LegadoScriptEngine.swift:59` — `evaluate` 准入与看门狗
- `LegadoScriptEngine.swift:63` — 外层绝对 deadline 与自身 timeout 取较早者
- `LegadoScriptEngine.swift:133` — 超时槽位弃用与重建上限
- `Sources/LegadoCore/Engine/ScriptExecutionBudget.swift:19` — 跨引擎配额与 source/bridge 互斥
- `ScriptExecutionBudget.swift:68` — 每次求值的可撤销作用域
- `Sources/LegadoCore/Engine/DefaultJavaSourceBridge.swift:93` — 同步网络桥及 Task 取消
- `Sources/LegadoCore/CoreLogger.swift:3` — Core 结构化日志分类
- `Sources/LegadoCore/WebBook/WebBook.swift:328` — `makeEngine`
- `Sources/LegadoCore/WebBook/SourceBridgeRegistry.swift:11` — 会话级 bridge
- `Sources/LegadoCore/Dict/DictQuery.swift:62` — 词典 AnalyzeRule 链路
