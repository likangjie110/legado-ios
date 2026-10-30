# 用户体验优化清单与注意事项

> 基于 2026-08-08 对 App 层视图代码的逐文件评审。目标：在不引入新功能的前提下，
> 修掉体验死角、补齐高频路径反馈，并明确"改的时候小心什么"（注意事项）。
> 每条优化都标注了证据位置（文件:行号），便于回溯。

## 1. 优化清单（按优先级）

### P0 — 体验死角 / 死胡同（必须修）✅ 已完成（2026-08-08）

> 实施记录：见 `App/Views/Reader/ReaderContainerView.swift`、`App/Views/Reader/ReaderView.swift`、`App/Views/Media/MediaViews.swift`。

| # | 问题 | 证据 | 建议 |
|---|------|------|------|
| 1 | 网络书打开后加载失败会永久转圈：`loading` 一直为 true，红字错误没有"重试"入口；目录为空也只显示静态占位 | `ReaderContainerView.swift:21-30`（加载分支）、`33-36`（空目录分支） | 加载失败态提供"重试"按钮（重跑 `load()`）；空目录占位也加"重试"。统一"加载中 / 成功 / 失败(可重试) / 空"四态 |
| 2 | 正文拉取失败时，错误文案被当作**正文内容**渲染进阅读器 | `ReaderContainerView.swift:133-135`（`chapterContent = "正文加载失败: ..."`） | 拆出独立错误态：正文区显示错误 + 重试按钮，而不是混进正文流 |
| 3 | 单页章节无法边缘滑动切换章节 | `ReaderView.swift:138-145` 的 `guard pages.count > 1` | 章节切换手势不应依赖页数；改为"当前处于章节首/末页时响应边缘滑动"即可（去掉 `pages.count > 1` 前提，或改判断条件） |
| 4 | 视频播放 `URL(string: url)!` 强制解包，坏链接直接崩溃 | `Media/MediaViews.swift` `VideoPlayerView` | 解包失败时展示错误占位，不崩溃 |

### P1 — 高频路径体验（建议本轮做）✅ 已完成（2026-08-08）

> 实施记录：新增 `App/Views/SharedViews.swift`（`BookCoverView` + `Haptics`）；改动 `BookshelfView.swift`、`BookManageViews.swift`、`SearchView.swift`、`ExploreView.swift`、`BookDetailView.swift`；同步更新 `Tests/LegadoUITests/LegadoUITests.swift`（`testBookshelfManage` 适配二次确认 + 等待列表刷新）。
> 第二轮（#9-#12）：`ReaderView.swift`（页码指示、底部上一章/下一章、夜间快捷切换、切章加载遮罩）、`ReaderContainerView.swift`（书签增删 + 触觉、切章保留旧正文、TTS 自动切章等待加载完成）、`Phase3Views.swift`（全文搜索进度与取消）。

| # | 问题 | 证据 | 建议 |
|---|------|------|------|
| 5 | 书架行不显示封面图（仅首字色块）；搜索/发现结果行也无封面 | `BookshelfView.swift:150-187`（`BookRowView`）；`SearchView.swift:158-182`、`ExploreView.swift:118-142` | 有 `coverUrl` 时用 `AsyncImage` 渲染封面（宽高比约 3:4），失败回退到现有首字色块 |
| 6 | 书架行 swipe 动作只有"编辑"，删除要进"书架管理"，路径深 | `BookshelfView.swift:38-45` | swipe 增加"删除"（带确认，见 #7），保留"编辑" |
| 7 | 书架管理多选删除无二次确认，误触即删 | `BookManageViews.swift:93-101` | 删除前弹 `confirmationDialog` 确认数量；若书签/缓存存在级联删除，需先确认删除语义（见注意事项 D） |
| 8 | "加入书架"、下载章节等操作成功后无任何反馈 | `SearchView.swift`（`addToShelf`）、`ReaderContainerView.swift:146-163`（`downloadCurrentChapter`） | 轻量 toast 或触觉反馈（iOS 16 用 `UIImpactFeedbackGenerator`，见注意事项 A） |
| 9 | 阅读器无页码/进度指示 | `ReaderView.swift:66-74`（`indexDisplayMode: .never`） | 底部加"当前页 / 总页数"小字，或在切换时短暂显示 |
| 10 | 阅读器工具栏缺常用操作：书签、夜间模式快捷切换、显式"上一章/下一章" | `ReaderView.swift:97-132`（仅目录/TTS/下载/设置） | 增加书签按钮（Core 已有 `BookmarkRepository` 可复用）；主题快捷切换（长按或设置面板内加"夜间"快捷项） |
| 11 | 章节切换时 `chapterContent = ""`，阅读器短暂闪现"暂无内容" | `ReaderContainerView.swift:169-172`（`goChapter`） | 切换时保留旧正文或显示章节加载中，避免闪空 |
| 12 | 全文搜索无进度/取消反馈 | `Phase3Views.swift:55-85`（`Task.detached` 全量扫） | 增加进度指示与"取消"；命中上限 200 已存在，可显示"已达上限"提示 |

### P2 — 打磨项（可选，不阻塞）✅ 部分完成（2026-08-08）

> 已实施：#13（`CachedRemoteImage` + `RemoteImageCache`，接入 `BookCoverView` 与漫画页）、#14（音频播放页标注演示数据）、#16（目录"定位当前章"按钮 + 打开自动滚动到当前章）。
> 决策记录（不写代码，理由如下）：
> - **#15 搜索防抖**：保持"回车触发"。多源并发搜索（最多 12 源）成本高，实时搜索会高频触发网络请求，收益不抵代价。
> - **#17 统一错误提示体系**：建议独立排期。涉及多视图重构，且 `SourceManagementView` 的 toast（模态 alert）被 `testNetworkImportEndToEnd` 等 UITest 依赖，改造需同步迁移测试。
> - **#18 阅读主题**：保持 4 个固定主题。阅读器主题独立于系统亮暗是合理设计；自定义色涉及持久化与迁移，非当前重点。

| # | 问题 | 证据 | 建议 |
|---|------|------|------|
| 13 | `AsyncImage` 无缓存，封面/漫画反复拉取会闪 | 多处 `AsyncImage`（书架、详情、漫画） | 引入图片缓存（如 `URLCache` 或轻量内存缓存包装） |
| 14 | 音频播放页是演示数据（example.com 假链接） | `Media/MediaViews.swift:73-78`（`loadDemo`） | 明确标注"演示数据"，或接线真实媒体书源，避免用户误以为功能坏了 |
| 15 | 搜索无防抖，回车才触发 | `SearchView.swift:74-77`（`.onSubmit`） | 可保持现状（回车触发），若做实时搜索再加 300ms 防抖 |
| 16 | 目录（TOC）无搜索与章节定位 | `ReaderContainerView.swift:184-216` | 加"跳到当前章"按钮或列表首屏定位到当前章 |
| 17 | 全局无统一错误提示体系，各视图各自为政（行内红字 / alert / 正文混入） | 全 App | 建立统一 `Toast/ErrorBanner` 组件，错误归类：可重试（网络）/不可重试（参数） |
| 18 | 阅读主题仅 4 个固定色 | `Reader/ReaderTheme.swift:10-19` | 保持（阅读器主题独立于系统亮暗是合理设计）；如加自定义色需持久化 |

## 2. 全局注意事项（改之前必读）

**A. 部署目标兼容（iOS 16）**
- `.sensoryFeedback`（iOS 17+）、`ContentUnavailableView`（iOS 17+）**不能直接用**。
- 触觉反馈用 `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator`（UIKit，iOS 16 可用），或加 `#available(iOS 17, *)` 分支。
- 新增 API 一律对照部署目标检查。

**B. UI 测试文案耦合**
- `Tests/LegadoUITests/LegadoUITests.swift` 依赖固定中文文案做定位：Tab 按钮"我的"、`navigationBars["书源管理"]`、设置入口名等。
- **改任何可见文案 / 导航结构前，先 grep UITests 是否引用**；改动后必须同步更新测试。
- 新增交互控件尽量给 `accessibilityLabel`（项目已有此惯例），测试优先用 identifier 而非文案。

**C. 手势冲突风险（阅读器高风险区）**
- 当前"分页滑动（TabView）+ 边缘划章（DragGesture）"共存，本身就是冲突源；改 #3 时用 `simultaneousGesture` + 限定边缘区域（如 `x < 30 || x > width-30`），并在 UITest 里覆盖"翻页、划章、短章节"三条路径回归。

**D. 数据一致性（删除/书签级联）**
- 删除书籍前确认 `BookRepository.deleteBook` 是否级联清理：章节缓存（`contentStore`）、书签（`BookmarkRepository`）、阅读记录。若未级联，删除操作必须补上，否则出现"书架空了、缓存还在"的幽灵数据。
- 进度保存（`saveProgress`）现有逻辑在切章时写库，注意不要在新增手势/按钮里重复保存造成写放大。

**E. 性能：长章节分页**
- `PageLayoutEngine.paginate` 在字号/行距/尺寸变化时**全量重算**整章分页；超长章节（几十万字）在主线程重算有卡顿风险。
- 优化方向：分页结果按（内容哈希+设置）缓存；或先在后台算好再切主线程；保持 `recompute()` 幂等。UI 测试里已有大文件路径（TXT 字节偏移读取），回归时带上。

**F. 状态机纪律（本轮核心）**
- 所有异步加载必须四态齐全：加载中 / 成功 / 失败（可重试）/ 空（有引导文案）。
- 禁止"转圈 + 红字"死胡同（#1、#2 即是反例）；失败态一律提供重试或返回路径。

**G. 无障碍**
- 为边缘划章等自定义手势提供 `accessibilityAction`（如"下一章/上一章"按钮在无障碍树中可见）。
- 分页正文考虑 `Text` 的 VoiceOver 合并策略（每页一个可读元素），避免逐字朗读。
- 图标按钮继续沿用 `accessibilityLabel` 惯例，勿回退。

**H. 范围纪律**
- 本轮是 **UX 优化**，不是功能新增。演示数据（音频 #14）只标注/接线，不顺手做新功能；避免 diff 膨胀。
- 所有改动保持 Swift 5 语义（`Package.swift` 声明 `swiftLanguageMode(.v5)`），不引入 strict concurrency 新要求。

## 3. 建议执行顺序

1. P0 #1-#4（死胡同与崩溃）— 改动集中、回归面小，优先做。
2. P1 #5-#8（封面、swipe 删除+确认、成功反馈）— 高频路径，收益最大。
3. P1 #9-#12（阅读器进度/工具栏/闪空、全文搜索反馈）— 阅读器区，注意 C/E 两项注意事项。
4. P2 打磨项视情况排期。

## 4. 遗留建议处理记录（2026-08-08）

| 遗留项 | 处理结果 |
|--------|----------|
| 删除书籍级联清理 | ✅ 已实施：`Bookmark` 加 `bookUrl` 列（迁移 v2，幂等）+ `BookmarkRepository.deleteBookmarks(bookUrl:)` + `ChapterContentStore.deleteBook(bookUrl:)` + `AppContainer.deleteBookCascading(_:)`（书→外键级联章节→书签→内容缓存文件）。三个删除入口（书架 swipe、书架管理）已切换；确认文案同步为"清理章节缓存与书签"。旧库书签无 `bookUrl` 不级联（可手动在全部书签删除，避免误删同名书）。 |
| 阅读器工具栏拥挤 | ✅ 已实施：低频操作（下载本章/添加书签/夜间模式）收进"更多"（`ellipsis.circle`）Menu，主工具栏保留"朗读""阅读设置"，窄屏不再拥挤。 |
| 统一错误提示体系（#17） | ✅ 最小落地：新增非模态 `ToastModifier`（`App/Views/SharedViews.swift`，自动消失、可自定义时长）；`SourceManagementView` 成功/失败提示从模态 alert 切换为 toast（不再需要点"好"）；UITest 辅助 `toastMessage()/dismissToast()` 同步改为查询 overlay 标识 `toastMessage`。其余视图的模态错误（导入失败确认等）保留 alert（阻塞确认语义合理）。 |

每步完成后跑：
```bash
swift test                    # Core 层回归
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
# 涉及阅读器/文案改动的，跑对应 UITest case
```
