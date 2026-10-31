# 13 阅读器 UI（App/Views/Reader）

> 状态：已核实（2026-10-31，基于当前工作区源码）
> 来源：`App/Views/Reader/ReaderContainerView.swift`、`ReaderView.swift`、`ReaderPageView.swift`、`ReaderPaginationFontAdapter.swift`、`SelectablePageView.swift`、`ReaderTheme.swift`；`Sources/LegadoCore/Reader/ReaderChapterFeed.swift`、`ReaderTTSContinuationGate.swift`、`PageLayoutEngine.swift`
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 架构与职责划分

- `ReaderContainerView` 持有书籍、目录、当前正文、章节/页位置，接线加载、进度、书签、换源、下载和 TTS（`App/Views/Reader/ReaderContainerView.swift:6`）；`ReaderView` 负责呈现、设置、点击/滑动、选词与朗读高亮（`App/Views/Reader/ReaderView.swift:59`），装配入口在 `App/Views/Reader/ReaderContainerView.swift:168`。
- 滚动 feed 的章节身份、可见章、请求代次与 loading 归 Core 值类型 `ReaderChapterFeed` 管理（`Sources/LegadoCore/Reader/ReaderChapterFeed.swift:4`）；自动续章许可归 `ReaderTTSContinuationGate` 管理（`Sources/LegadoCore/Reader/ReaderTTSContinuationGate.swift:4`）。App 持有任务并负责取消（`App/Views/Reader/ReaderContainerView.swift:24`），两个模型不持有 UI、网络或音频对象。
- 分页正文加载仍使用独立的 `ChapterContentRequestGate`，回写前同时验证请求、章节 index/url 与 Task 取消状态（`App/Views/Reader/ReaderContainerView.swift:374`）；feed 与 TTS 续章各自使用独立请求身份，不共用正文门。

## 2. 排版与分页

- `ReaderTheme` 提供四主题、纸纹噪点与番茄红强调色（`App/Views/Reader/ReaderTheme.swift:5`、`App/Views/Reader/ReaderTheme.swift:15`、`App/Views/Reader/ReaderTheme.swift:31`）；字体设计含系统、衬线、等宽、宋体和楷体（`App/Views/Reader/ReaderView.swift:189`）。
- `recompute` 在繁简转换后的正文上建立 UTF-16 前缀、朗读段落映射与分页；页高扣除底栏保留高度，字号、行高、边距、段距、字体设计传入 `ReaderPageSettings`，分页经 UIKit adapter 注入 CoreText 字体与系统行高（`App/Views/Reader/ReaderView.swift:676`、`:689`、`:693`；`App/Views/Reader/ReaderPaginationFontAdapter.swift:5-32`）。
- 滑动分页用 `TabView(.page)`，覆盖/无动画模式用独立当前页视图（`App/Views/Reader/ReaderView.swift:266`、`:774`）；单页展示与选择交互封装在 `ReaderPageView`，页文本由 Core `PageLayoutEngine.slice` 按 Character 区间取出（`App/Views/Reader/ReaderPageView.swift:6-42`、`Sources/LegadoCore/Reader/PageLayoutEngine.swift:184-189`）。
- `SelectablePageView` 使用只读、不可滚动的 UITextView（`App/Views/Reader/SelectablePageView.swift:29`）；长按优先于 tap（`App/Views/Reader/SelectablePageView.swift:58`），段落样式与高亮范围在 `App/Views/Reader/SelectablePageView.swift:90` 和 `App/Views/Reader/SelectablePageView.swift:96` 设置；选词菜单接入查词/朗读选中（`App/Views/Reader/SelectablePageView.swift:152`）。
- 设置面板保留字号/行距/主题等设置入口（`App/Views/Reader/ReaderView.swift:1054`）；朗读页内范围由 UTF-16 前缀换算，句子推进可联动翻页（`App/Views/Reader/ReaderView.swift:707`、`App/Views/Reader/ReaderView.swift:732`）。

## 3. 滚动 feed 与阅读进度

- feed 保存 `Entry(id: ChapterID(index, url), text)`，逐章、逐段呈现；每章独立执行繁简转换，保持选词、段落高亮和朗读段落坐标一致（`Sources/LegadoCore/Reader/ReaderChapterFeed.swift:5`、`App/Views/Reader/ReaderView.swift:645`、`App/Views/Reader/ReaderView.swift:665`）。
- 每章 GeometryReader 将边界写入 `ReaderFeedFramesKey`，ScrollView 使用命名坐标空间 `reader-feed-viewport`；PreferenceKey 变化时由 Core 选择视口顶部仍可见的章节，离屏预布局与下方刚追加的 B 不会抢占 A（`App/Views/Reader/ReaderView.swift:5`、`App/Views/Reader/ReaderView.swift:576`、`Sources/LegadoCore/Reader/ReaderChapterFeed.swift:95`）。
- `loadNextIntoFeed` 从 feed 尾章预取紧邻下一章；追加不改 `currentIndex`、`chapterContent` 或进度。接近尾章末端时通过几何位置请求追加，追加保持同一视口身份（`App/Views/Reader/ReaderContainerView.swift:436`、`App/Views/Reader/ReaderView.swift:576`）。
- 滚动模式不使用兄弟透明点击层；纵向滚动、点击菜单与横向切章在真实 ScrollView 上同时识别，外层分页 drag 不抢走滚动事件；模拟器覆盖 A→B→A 的进度与正文身份（`App/Views/Reader/ReaderView.swift:305`、`:610`；`Tests/LegadoUITests/LegadoUITests.swift:1765`）。
- 可见章节回调携带 feed 代次；容器在 Core 接受该章后同步 index、正文、页位置与书签状态，并保存进度。滚动切章取消待续读任务并停止旧章朗读，新起 TTS 使用当前可见正文（`Sources/LegadoCore/Reader/ReaderChapterFeed.swift:87`、`App/Views/Reader/ReaderContainerView.swift:474`、`App/Views/Reader/ReaderView.swift:968`）。
- `reset` 每次生成独立 UUID 代次；A→C→A、同章重载、离开均不能复活旧响应。只有当前请求可以结束自己的 loading，旧成功、旧失败及旧任务收尾均不影响新请求（`Sources/LegadoCore/Reader/ReaderChapterFeed.swift:56`、`Sources/LegadoCore/Reader/ReaderChapterFeed.swift:75`、`App/Views/Reader/ReaderContainerView.swift:459`）。
- 手动 `goChapter` 保存旧章进度、失效正文请求、清理 feed、停止旧朗读并加载目标章；同章书签仍可仅跳页（`App/Views/Reader/ReaderContainerView.swift:685`）。进度保存写入 index/title/页位置/真实阅读时间并刷新 Widget（`App/Views/Reader/ReaderContainerView.swift:809`），滚动底栏显示当前可见章节（`App/Views/Reader/ReaderView.swift:752`）。
- 点击区仍由 `ReaderTapZone` 分发，自动翻页使用 `ReaderAutoPager` 与 200ms 轮询；手动翻页停止自动翻页（`App/Views/Reader/ReaderView.swift:909`、`App/Views/Reader/ReaderView.swift:984`）。预下载仍按 `PreDownloadPolicy` 将后续正文写入缓存（`App/Views/Reader/ReaderContainerView.swift:824`）。

## 4. TTS 自动续章与生命周期

- 自然完成回调接收 TtsViewModel 携带的完成会话 UUID；登记任务之前先验证 `completedSessionID == container.tts.sessionID`，Core 的 `begin` 同样拒绝已过期的完成事件，且不会取代新请求。持有的 Task 在 MainActor 上将该 UUID 传给 `advanceForTTS(completedSessionID:)`，起步与等待后均复核许可（`App/Views/Reader/ReaderContainerView.swift:243`、`App/Views/Reader/ReaderContainerView.swift:598`、`Sources/LegadoCore/Reader/ReaderTTSContinuationGate.swift:17`、`App/Views/Reader/ReaderContainerView.swift:616`）。
- 朗读选中结束只清理短读标记；下一章正文就绪前维持当前章，等待后验证请求身份、会话、原章节、目标章节、可见 flag 与取消状态，再一次性提交正文/进度并起播（`App/Views/Reader/ReaderContainerView.swift:598`、`App/Views/Reader/ReaderContainerView.swift:616`）。
- 会话许可与 idle 状态分离：自然完章保留 session，stop、定时 stop、新朗读和段落 jump 更换 session；订阅 `tts.$state` 可捕获 idle→idle 的停止通知，立即取消并清空持有任务。旧任务的收尾只能结束自身请求（`App/Views/Reader/ReaderContainerView.swift:235`、`App/Views/Reader/ReaderContainerView.swift:658`、`Sources/LegadoCore/Reader/ReaderTTSContinuationGate.swift:27`、`Sources/LegadoCore/Reader/ReaderTTSContinuationGate.swift:34`）。
- 离开时清除可见 flag、取消 feed 与待续章任务、失效正文请求并移除自然完成回调；已有音频继续后台播放，但迟到下一章不再起播（`App/Views/Reader/ReaderContainerView.swift:258`）。手动切章、替换重载、重试、换源与翻页模式变化也会撤销续章许可（`App/Views/Reader/ReaderContainerView.swift:685`、`App/Views/Reader/ReaderContainerView.swift:557`、`App/Views/Reader/ReaderContainerView.swift:231`）。
- 起播文本与分页/高亮均应用当前繁简模式。切章加载期间不能新起旧正文朗读；等待自动续章时可从当前章开始新会话，旧续章许可随 session 变化失效（`App/Views/Reader/ReaderContainerView.swift:174`、`App/Views/Reader/ReaderView.swift:968`）。feed 段落滚动使用带章节身份的段落 ID（`App/Views/Reader/ReaderView.swift:14`、`App/Views/Reader/ReaderView.swift:576`）。

## 5. 正文获取与 Core 边界

- 正文来自本地 TXT、ChapterContentStore 或 WebBook；替换净化后以文本/错误返回，验证身份后才写 UI（`App/Views/Reader/ReaderContainerView.swift:396`）。本地 TXT 尾章按 `chapter.url == chapters.last?.url` 传 `endByte: nil` 读取真实 EOF，其他章传原 `chapter.end`，兼容已持久化的旧尾章结束偏移（`App/Views/Reader/ReaderContainerView.swift:403`）。
- UI 单向依赖 Core：分页、点击区、进度、自动翻页、预下载、朗读映射、繁简转换、feed 与续章门控都在 Core；容器接入 WebBook/TextFileReader/内容缓存与 ReadRecordTracker（`App/Views/Reader/ReaderContainerView.swift:396`、`App/Views/Reader/ReaderView.swift:676`、`Sources/LegadoCore/Reader/ReaderChapterFeed.swift:4`、`Sources/LegadoCore/Reader/ReaderTTSContinuationGate.swift:4`）。

## 6. 回归与限制

- 纯状态与真实 TtsController 组合回归在 `Tests/LegadoCoreTests/ReaderChapterStateTests.swift:26`：预取 B 不推进 A、A 完章只读 B、可见切章同步正文/进度、A→C→A、旧任务不得清除新 loading、视口选择、自然完成/停止/定时停止/新会话/jump/离开/手动切章的续章许可，以及完成 A→stop B→旧完成回调迟到时不得登记或取代新请求。
- 模型测试覆盖纯状态和调用边界；SwiftUI 实际滚动偏移、选词、繁简显示及音频后台生命周期仍需模拟器/设备验证（对应接线：`App/Views/Reader/ReaderView.swift:576`、`App/Views/Reader/ReaderContainerView.swift:258`）。
- 覆盖翻页仍为 v1，无 3D 卷页；TabView 在正文变化时通过 pagerKey 重建，以规避动态首屏空白（`App/Views/Reader/ReaderView.swift:774`、`App/Views/Reader/ReaderView.swift:394`）。
