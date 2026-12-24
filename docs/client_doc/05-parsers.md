# 05 本地解析器（TXT / EPUB / 导入 / 正文净化）

> 状态：已核实（TXT 偏移与原文件回读于 2026-01-02 复核；长章节拆分于 2026-11-01 补入）
> 来源：`Sources/LegadoCore/Parsers/`；`Tests/LegadoCoreTests/ParserTests.swift`、`LocalBookBOMTests.swift`、`TxtUTF16OffsetTests.swift`、`ContentProcessorTests.swift` 等
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

编码探测、TXT/EPUB 解析、本地/远程导入、正文净化（替换规则）、章节内容缓存。无 UI，无网络（远程导入由调用方传 URL，模块内用 HttpClient 拉取）。

## 2. TXT 链路

- 编码探测顺序：BOM（EF BB BF / FF FE / FE FF）→ 严格 UTF-8 → GBK → GB18030 → UTF-16LE（非空）→ UTF-8 兜底；GBK/18030 经 IANA 名转换；解码时剥 BOM（`Sources/LegadoCore/Parsers/TextDecoder.swift:7-23`、`:37-41`、`:52-66`）；`bomLength` 返回 0/2/3，供字节偏移补偿（`:37-42`）。
- `TextFileReader`：按字节范围读取，显式 end 不越过章边界，nil end 读至真实 EOF；charset 支持 UTF-8、IANA、GBK，失败返回空串（`Sources/LegadoCore/Parsers/TextFileReader.swift:8`）。
- `TxtChapterSplitter`：按字数阈值拆分超长章节（对齐 Android 导入选项），切点回退到组合字符边界，避免切断代理对；标题追加 `(2)`、`(3)`，范围为 UTF-16 且首尾连续（`Sources/LegadoCore/Parsers/TxtChapterSplitter.swift:7`、`:9`、`:35`）。
- `TxtParser`：`start/end` 为 UTF-16 单元偏移，`end` 不计入范围，与 `NSString/NSRange` 一致；无启用规则、正则非法、未匹配或评分不足时均返回覆盖全文的单章（`Sources/LegadoCore/Parsers/TxtParser.swift:3`、`:23-24`、`:31-60`）。启用规则按 `serialNumber` 排序，`anchorsMatchLines` 正则；评分中首匹配或距上一标题 >1000 个 UTF-16 单元计 `csNum`，<100 计 `numE`，接受 `csNum >= numE*3` 且领先 >2，>70 提前停（`:31-57`）。生成「前言」+ 本标题后至下一标题，末章终点使用 `NSString.length`，保留 CRLF、emoji 与组合字符后的全部正文（`:66-99`）；`replacement` 作为 JS，绑定 `result/index/prevTitle/prevLength`（`:104-124`）。

## 3. EPUB 链路

- ZIPFoundation → `META-INF/container.xml` 的 rootfile `full-path` → OPF 提取 title/creator、manifest、spine；目录优先 `properties` 含 `nav` 的 EPUB3 nav，否则 `media-type` 含 `dtbncx` 的 NCX（navPoint 重解析子文档），href 去锚点；按 spine 仅取 html/xhtml、UTF-8 解码，标题取目录映射否则首个 h1-h3（`Sources/LegadoCore/Parsers/EpubParser.swift:41-113`）。
- Fuzi XPath 不支持命名空间，解析前正则删除 `xmlns` 与元素/属性前缀（`EpubParser.swift:136-149`）。
- 错误为 `invalidEpub` / `missingContainer` / `missingOpf`。

## 4. 本地/远程导入

- `LocalBookImporter`：按扩展名分派（txt/text/log/markdown/md、epub）；`importFile` 接受可选 `splitLongChapters`（默认 0 关闭），TXT 经 `TextDecoder` → `TxtParser` → 可选 `TxtChapterSplitter`，再逐 scalar 累加编码字节数构造以 UTF-16 单元索引的前缀和，把解析范围换算为原文件字节偏移写入 `chapter.start/end`，切片也使用相同 UTF-16 范围（`Sources/LegadoCore/Parsers/LocalBookImporter.swift:23-42`、`:46-57`、`:75-78`、`:122-163`）。App 从 `txt_split_long_chapters` 读取阈值并在导入时传入（`App/DI/Container.swift:497-503`）。解码剥离的 BOM 字节数会补回，无目录和有目录两条路径都能按偏移读到末章全文（`:53`、`:75-76`；`Tests/LegadoCoreTests/TxtUTF16OffsetTests.swift:64-110`）；`origin=loc_book/loc_epub`，`chapter.url=bookUrl#i`；EPUB XHTML 由 SwiftSoup 按块转纯文本（`LocalBookImporter.swift:23-116`、`:178-195`）。
- `RemoteBookImporter`：`rawData` 拉取，校验 2xx 与非空，扩展名白名单外按 txt，写临时文件后委托 `LocalBookImporter`（`RemoteBookImporter.swift:7-27`）；整文件驻留内存。
- `ContentProcessor`：按启用、`scopeTitle/scopeContent`、`scope/excludeScope`（书名/书 URL/源 URL/源名，分号分隔、前缀、大小写不敏感，exclude 优先）过滤；`replacement` 为 `@js:` 或 `{{}}` 时 JS 求值；`applySkippingJS` 在无 executor 时跳过 JS 规则（`ContentProcessor.swift:15`、`:24-40`、`:54-73`、`:88-106`、`:126-138`）。规则 timeout 非正数时使用 3000ms，最小等待仍为 50ms；入队前把毫秒换算为绝对单调 deadline，极大值通过溢出检查饱和为 `distantFuture`（`:55`、`:185-190`）。
- 替换 JS 保留每 executor 独立串行队列：排队后已过期的任务在 worker 中直接丢弃，未过期则调用 `evaluate(_:bindings:deadline:)`，等待结果也用同一 deadline。`LegadoScriptEngine` 取外层/自身较早截止时间用于准入和该次执行 scope；外层返回原文后旧脚本不能再通过桥写入，旧超时不全局取消 executor 的后续请求（`ContentProcessor.swift:162`、`:193-206`；`Sources/LegadoCore/Engine/AnalyzeRule.swift:9`；`LegadoScriptEngine.swift:63`、`:75`、`:87`、`:91`）。超时按原 executor 身份触发 `onExecutorTimeout`，即使引擎恰在截止时间前后先返回 nil 也不会漏报；队列条目保留以维持串行语义（`ContentProcessor.swift:176`、`:198-204`）。
- `ChapterContentStore`：`Application Support/legado/chapters/<md5(bookUrl)>/<md5(chapterUrl)>.txt`，`save/load/exists/deleteBook`（`ChapterContentStore.swift:20-59`）。

## 5. 与 Data / WebBook / App 的交互

- `Container.importLocalFile` 导入后 `saveBook/saveChapters` 并写 `ChapterContentStore`（`App/DI/Container.swift:495-512`）。
- `loc_book` 阅读时用 `TextFileReader` 直读文件，其余先查 store；网络正文经 `WebBook.getContentAwait`（`Sources/LegadoCore/WebBook/WebBook.swift:177`）后缓存原文，展示层再做替换净化（`App/Views/Reader/ReaderContainerView.swift:352-385`、`:434`）。
- `ChapterDownloader` 复用 store 的 `exists/save`（`Sources/LegadoCore/Backup/ChapterDownloader.swift:14-33`）；`BookExporter` 应用 `ContentProcessor`（`BookExporter.swift:39`）；`BookSourceImporter.fetchText` 用 `TextDecoder` 处理 GBK（`BookSourceImporter.swift:207`）。
- `TxtTocRule`/`ReadRecord` 定义于 `Sources/LegadoCore/Data/Records/System.swift:5`/`:36`，落库见 `BookRepository.swift:44`/`:93`。

## 6. 当前状态与限制

- EPUB 的 container、OPF、NCX 和标题文档使用安全缓冲解析入口，在缓冲有效期内同步构造 Fuzi 文档；Release 解析与 Debug 一致（`Sources/LegadoCore/Parsers/EpubParser.swift:90`、`:132`、`:152`；`Sources/LegadoCore/Engine/MarkupDocumentParser.swift:15`；`Tests/LegadoCoreTests/ParserTests.swift:169`）。

- `VolumePageTurner.swift:12` 注明 v1 只做单击 + 防抖，长按连翻等为 follow-up（属 Reader 模块，见 `06-reader-engine.md`）。
- 替换执行边界：JavaScriptCore 没有使用私有硬中断 API，超时的旧脚本仍可能运行，但同一 deadline 会撤销其桥权限并持续占用全局在途配额直至真正退出；队列条目不在超时后移除。只实现旧 `evaluate` 的自定义 executor 仍源码兼容，默认重载只拒绝过期启动和迟到结果，无法撤销其任意原生副作用（`ContentProcessor.swift:193-203`；`Sources/LegadoCore/Engine/AnalyzeRule.swift:12-17`；`LegadoScriptEngine.swift:105-124`；`ScriptExecutionBudget.swift:6`、`:19`、`:77`）。
- TXT 解析范围为 UTF-16 单元，导入后范围为原文件字节，BOM 由导入器补偿；尾章读取以 EOF 为准，兼容此前持久化的偏短尾章 end（`TxtParser.swift:3`、`LocalBookImporter.swift:49`、`TextFileReader.swift:8`；`Tests/LegadoCoreTests/LegacyTxtReadingTests.swift:7`）。`TextFileReader` 失败静默空串；EPUB 正文仅 UTF-8、无图片/CSS/资源重写、目录为扁平 href 映射；`RemoteBookImporter` 全量内存。
- 本目录 8 文件无 TODO/FIXME（`VolumePageTurner` 的说明在 Reader 目录）。
- 长章节拆分默认关闭（`txt_split_long_chapters=0`），只影响之后导入的本地 TXT；已导入书籍不会重新拆分，需重新导入才能应用新阈值。

## 7. 测试覆盖

- `ParserTests.swift:8`/`:39`/`:111`/`:191`：`TextDecoder` 4 例、`TxtParser` 4 例（含 JS 标题）、`EpubParser` 2 例（含命名空间扁平化）、`PageLayoutEngine` 6 例。
- `P3AndP4Tests.swift:8`/`:73`：`ChapterContentStore` 3 例、`LocalBookImporter` 3 例。
- `LocalBookBOMTests.swift`：5 例（UTF-8/UTF-16LE/UTF-16BE BOM 字节偏移补偿、无 BOM 回归、`bomLength` 判定；每例逐章按 `chapter.start/end` 从原文件回读并与导入切片对账）。
- `Tests/LegadoCoreTests/TxtUTF16OffsetTests.swift:25`：全文回退的 UTF-16 范围（含空串、CRLF、emoji、ZWJ emoji、组合字符），`:39`/`:49` 覆盖有目录的前言、Unicode 标题及末章终点，防止末章 `end < start`；`:64`/`:95`/`:100`/`:107` 覆盖无 BOM UTF-8 与 UTF-8/UTF-16LE/UTF-16BE BOM 文件，直接断言完整 fixture 正文、末章到 EOF，并逐章从原文件回读，避免两个同时截断的结果互相印证。
- `P4P5Tests.swift:87`/`:100`：`TextFileReader` 字节区间与偏移对账、`ChapterDownloader`。
- `DefaultTxtTocRulesTests.swift:32`/`:45`/`:57`：中/英/方括号默认规则。
- `ContentProcessorTests.swift:9`：23 例，覆盖作用域、JS 求值/超时/串行/隔离/队列复用/跳过 JS；真实引擎 50ms 规则对 250ms 有限忙循环撤权（`:316`）、超时回调与后续请求隔离（`:336`）、可控 executor 排队过期直接丢弃（`:351`）、真实引擎准入耗尽预算（`:371`）和排队消耗执行预算（`:392`），以及极大/负数/零/小 timeout（`:425`）。`LegadoScriptDeadlineTests.swift:6`、`:19`、`:33`、`:45`、`:54`、`:64` 验证过期不建槽、内外 deadline 较早者、超大/无效引擎 timeout 和旧协议实现兼容。
- `RemoteBookImporterTests.swift:27`（3 例）。
- `ChapterOrganizationTests.swift:88`：`TxtChapterSplitter` 4 例（关闭阈值、连续拆分与标题后缀、短章不变、代理对边界不切断）。

## 8. 关键锚点

- `Sources/LegadoCore/Parsers/TextDecoder.swift:7` — 编码探测顺序
- `TextDecoder.swift:37` — BOM 字节长度（章节字节偏移补偿）
- `Sources/LegadoCore/Parsers/TextFileReader.swift:8` — 字节区间读取
- `Sources/LegadoCore/Parsers/TxtParser.swift:24` — 全文回退的 UTF-16 终点
- `Sources/LegadoCore/Parsers/TxtParser.swift:31` — 规则评分选择
- `TxtParser.swift:66` — 章节构建与前言
- `TxtParser.swift:96` — 末章 UTF-16 终点
- `TxtParser.swift:104` — JS 标题格式化
- `Sources/LegadoCore/Parsers/EpubParser.swift:41` — EPUB 主流程
- `EpubParser.swift:75` — nav/NCX 目录
- `EpubParser.swift:136` — 命名空间扁平化
- `Sources/LegadoCore/Parsers/LocalBookImporter.swift:132` — UTF-16 单元→字节前缀和
- `Sources/LegadoCore/Parsers/LocalBookImporter.swift:23` — 导入入口（含 `splitLongChapters` 选项）
- `Sources/LegadoCore/Parsers/TxtChapterSplitter.swift:7` — 长章节拆分（组合字符边界）
- `Sources/LegadoCore/Parsers/RemoteBookImporter.swift:7` — 远程拉取导入
- `Sources/LegadoCore/Parsers/ContentProcessor.swift:24` — 替换净化入口
- `ContentProcessor.swift:162` — 按 executor 串行队列
- `ContentProcessor.swift:185` — 入队前创建规则绝对 deadline
- `Sources/LegadoCore/Parsers/ChapterContentStore.swift:48` — md5 缓存路径
- `Sources/LegadoCore/WebBook/WebBook.swift:177` — 网络正文入口
- `App/DI/Container.swift:495` — 本地导入落库并写缓存
