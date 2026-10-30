# legado-E（Android）→ legado-ios 差距分析

> 状态：📋 基线记录（2026-08-09 盘点）
> 基准：`legado-E`（Android 原版，app/src/main 源码静态阅读） vs `legado-ios`（App + Sources/LegadoCore）
> 性质：功能未合并 + UI 逻辑不一致双维度差距清单；每项标注 P0/P1/P2 严重度。
> 证据：4 个 Android 功能域盘点 + 1 个 iOS UI 盘点（子代理源码阅读），关键断言经 grep 交叉验证（见文末「验证证据」）。

## 1. 总览

以 legado-E 为基准，legado-ios 已完成**数据层/引擎层（P1–P6 核心）与 UI 壳层**，当前差距集中在**「数据已就绪、UI 未接线」**与**「功能域整体未移植」**两类：

| 级别 | 含义 | 项数 |
|---|---|---|
| 🔴 P0 | 核心体验断链（数据层已有，纯差接线） | 6 |
| 🟠 P1 | 主流功能域未合并 | ~20 |
| 🟡 P2 | 增强功能未合并 | ~25 |

## 2. 🔴 P0：数据层已就绪、UI 未接线的核心断链

> 实施状态：✅ 全部完成（2026-08-10）。配套单测：ContentProcessorTests / ReadRecordTrackerTests / DictQueryTests（15 用例）；UI 测试 5 项聚焦用例通过。

| # | 差距 | iOS 现状（证据） | Android 行为 | 状态 |
|---|---|---|---|---|
| 1 | 替换净化规则未作用于阅读正文 | `SearchRepository.enabledReplaceRules()` 全库 0 调用点；`ReaderContainerView.loadContent()` 全程不应用替换 | `ContentProcessor` 处理正文；菜单可开/关「启用替换」、查看生效规则、选词建规则 | ✅ `Parsers/ContentProcessor.swift` + `Book+ReadConfig.swift`（useReplaceRule 开关）；阅读器「更多」菜单可切换，切后重载正文/标题 |
| 2 | 阅读记录不写入 | `saveReadRecord` 仅在 Container UI 测试 seed 与 RSS 已读中使用；阅读流程不写 → 阅读记录页恒空 | 阅读/退出时累加 `readTime`，按书统计 | ✅ `Reader/ReadRecordTracker.swift`（设备 UUID + 30s 定时/切章/离开结算），接入 `ReaderContainerView` |
| 3 | 书签/全文搜索/阅读记录三个列表不可跳转 | `BookmarksView`/`FullTextSearchView`/`ReadRecordView` 均无 NavigationLink，纯展示 | 点击书签/搜索命中/记录 → 直接跳到对应书籍章节位置 | ✅ 三处均接跳转（书签/全文搜索带 `initialChapterIndex` 定位章节；阅读记录按书名匹配，缺失弹提示） |
| 4 | 长按选词缺失 | 正文无 `.textSelection`（不可复制/查词） | 长按弹 `TextActionMenu`：替换/复制/书签/朗读/词典/全文搜索/分享 | ✅ `SelectablePageView`（UITextView 只读包装），长按菜单含「查词 / 朗读选中」 |
| 5 | 词典规则未接入阅读器 | `DictRulesView` CRUD 齐全，全 App 无触发入口 | 选词 → `DictDialog` 多词典并行 Tab（HTML/Markdown 渲染） | ✅ `Dict/DictQuery.swift`（并行查询）+ `DictLookupView`（按规则分节展示，纯文本 v1） |
| 6 | 整本缓存下载无入口 | `ChapterDownloader` 核心类存在（仅单测覆盖），阅读器只有「下载本章」 | 阅读/缓存页「当前章至末尾」「从头开始」批量入队，通知显示进度 | ✅ 阅读器「更多」菜单「下载全书」（进度遮罩 + 完成 toast，跳过已缓存） |

## 3. 🟠 P1：主流功能域未合并

### 3.1 阅读器（差距最大）

| 功能 | Android | iOS 现状 |
|---|---|---|
| 翻页模式 | 5 种：覆盖/滑动/仿真/滚动/无动画，滚动模式章末滑入下一章 | ✅ v1：横向翻页 / 上下滚动（阅读设置切换，`reader_page_mode`），滚动模式章末自动加载下一章（feed 续读）；未做覆盖/仿真/无动画 |
| 排版布局系统 | 每本书 ≥5 套可切换布局（字号/行距/段距/缩进/字体/字重/标题/下划线/对齐/页边距），支持共享、导入导出 zip/网络 | 仅全局字号+行距 2 项（UserDefaults） |
| 主题背景 | 纯色/assets 14 张图/用户自选图；白天/夜间/EInk 三套独立；透明度/文字色/强调色 | 4 套固定主题（背景+文字色两维），夜间仅 index 0↔3 切换 |
| 九宫格点击区域 | 3×3 每格独立配置 14 种动作（翻页/切章/菜单/书签/朗读…） | ✅ v1：三列/九宫（左上页、中菜单、右下页）；未做每格独立 14 种动作配置 |
| 音量键翻页 | 音量键 ±、长按连翻、自定义 keyCode | 无 |
| 自动翻页/模拟阅读 | `AutoPager` + 连载模拟 | ✅ v1：定时下一页（间隔 3–60s 可配），顶栏徽标/停止，手动翻页中止；未做平滑滚动模拟/EInk 模式 |
| 换源 | `ChangeBookSourceDialog` + 自动换源 | ✅ v1：`ChangeSourceView`（阅读器「更多」→换源，按书名搜索 + 同名/同作者排序，选中写库并重载）；未做自动换源 |
| 繁简转换 | `ChineseConverter` 阅读时切换 | ✅ v1：OpenCC 字符级字典（原文/繁→简/简→繁），阅读设置 + 更多菜单；未做词级 OpenCC 短语表 |
| 进度条行为 | page/chapter 两种模式，拖动跳转可返回恢复 | ✅ v1：点中区展开进度条，按页/按章拖动 + 切章按钮；未做拖动可撤销恢复 |
| 阅读常亮 | 可设分钟数（0/10/30/60） | 只有开关 |
| 横竖屏锁定 | 6 种方向策略，阅读内切换 | 无 |
| 目录/书签页 | `TocActivity` 双 Tab（章节+书签），实时搜索过滤、缓存标记、字数、卷分隔、反转目录、拆分长章节、导出书签 | ✅ v1：章节/书签双 Tab + 搜索过滤 + 反转目录 + 定位当前章 + 书签跳转；未做字数/卷分隔/拆章/目录内导出 |
| 朗读联动高亮 | TTS 段落高亮 + 自动翻页 | 仅读完切章，无高亮 |

### 3.2 书架

> 实施状态：✅ P1-1 核心已完成（2026-08-10）——分组 chips 切换 + 分组管理（增删改/显隐/拖拽排序）+ 6 种排序 + 列表/网格布局（列数可配、书名显隐）+ 编辑书分组归属。未做：分组封面、每分组独立排序/刷新策略（v2）。

| 功能 | Android | iOS 现状 |
|---|---|---|
| 分组 | 两套分组风格、Tab 切换、`GroupManageDialog`（64 上限、拖拽排序、显隐、封面、每分组独立排序/刷新策略） | 完全无分组 UI（`BookGroup` 数据层 API 就绪：`flowGroups/flowBooks(inGroup:)` 无调用方） |
| 布局 | 列表/列表2/网格（列数可配）、书名显隐、间距 | 固定列表 |
| 排序 | 6 种（最近阅读/更新/书名/自定义/综合/作者）+ 每分组覆盖 | 无 |
| 顶栏菜单 | 12 项：搜索/更新目录/本地导入/网络导入/网址导入/书架管理/缓存导出/分组管理/书架布局/导出书架/导入书架/日志 | 仅本地导入/远程导入/书架管理 |
| 更新 | 下拉刷新整架目录、未读角标、更新中旋转图标 | ✅ v1：书架列表/网格 `.refreshable` 并行刷新网络书目录（`BookshelfTocRefresher`）；未做未读角标/旋转图标 |
| 交互 | 长按 → 详情页；快速滚动条 | 滑动删除/编辑 |

### 3.3 书源管理

> 实施状态：✅ P1-2 核心已完成（2026-08-10）——检测（CheckSource 六类校验）+ 7 种排序 + 快捷筛选 + 编辑模式批量操作 + JSON 导出（分享面板）+ 编辑字段补齐（类型/登录/URL 模式/事件监听/自定义按钮等）+ 登录 Cookie 持久化（WebBook 请求自动注入）。未做：直链上传 shibboleth 口令、书源分组管理 UI、规则自动补全/键盘工具栏、WebView 登录（v2）。

| 功能 | Android | iOS 现状 |
|---|---|---|
| 批量操作 | 滑选/全选/区间选择；批量启停/分组/置顶/导出/分享/检测 | 无 |
| 排序 | 8 种（默认/名称/URL/权重/更新时间/启用/响应）+ 升降序 + 手动拖拽 | 无 |
| 分组 | 分组管理 + 快捷筛选（启用/停用/需登录/未分组/发现开关） | 无 |
| 书源检测 | `CheckSourceService` 并发校验域名/搜索/发现/详情/目录/正文六类，失效自动归类分组 | 无 |
| 导出 | 本地 JSON 导出 / 直链上传 shibboleth 口令 / 分享 | 无导出入口 |
| 编辑字段 | 6 Tab 全字段（基础 13 + 搜索 11 + 发现 10 + 详情 11 + 目录 10 + 正文 11）；类型（文本/音频/图片/文件/视频）、Cookie Jar、事件监听、自定义按钮、变量设置、规则自动补全、键盘工具栏 | 精简表单（约 15 字段），无类型/变量/事件监听/自动补全 |
| 登录 | WebView 登录（Cookie 按源持久化）/ 自定义 `loginUi` | v1 内存存储（重启丢失） |
| 调试 | 全链路（搜索→详情→目录→正文）逐条日志 + 原始 HTML 查看 + 快捷 chip | 单规则求值 |

### 3.4 RSS 全链路

> 实施状态：✅ P1-3 核心已完成（2026-08-10）——排序分类 Tab（sortUrl JSON/单 URL）+ 文章布局切换（列表/双列/三列，写回 articleStyle）+ 正文 WKWebView 渲染（源 style 注入）。未做：JS 动态分类、5 种布局中的样式 1/3、分页加载、WebView 黑白名单/图片保存/全屏视频（v2）。

| 功能 | Android | iOS 现状 |
|---|---|---|
| 文章列表 | 排序分类 Tab（`RssSortActivity` 多行标签）、搜索 Tab、5 种布局（线性/双列/瀑布流/三列）、分页加载、已读变灰、清空源、切换布局 | 简单列表 + 手动刷新 |
| 源管理 | 批量（启停/分组/置顶/导出/分享/检测）、导入（本地/在线/扫码/默认源）、分组 | 仅 CRUD + 拖拽排序 |
| 源编辑 | 4 Tab 全字段 + 单 URL 模式 + 类型 + 文章样式 + WebView 配置（黑白名单/injectJs/拦截）+ 二维码分享 | 精简 5 规则 |
| 正文阅读 | WebView 渲染（源样式/JS 注入/黑白名单/图片保存/全屏视频/朗读/分享/日志） | 纯文本 + 收藏/已读 |
| 收藏 | 分组 + 编辑（标题/分组）+ 删除分组/清空 | 简单列表 |

### 3.5 数据/备份/导出

> 实施状态：✅ WebDAV 自动备份 v1 已完成（2026-08-10）——`WebDavBackupScheduler`（间隔判断/保留策略/时间记录，可注入时钟）+ `WebDavAutoBackup` 执行器（每分钟检查、上传 `/legado-backup/`、按保留份数清理）+ 设置页配置（开关/间隔/保留份数）。未做：恢复忽略清单、仅保留最新开关、阅读进度同步（v2）。

| 功能 | Android | iOS 现状 |
|---|---|---|
| 导出书籍 | `ExportBookService` 批量 TXT/EPUB（自定义章节范围、每册章数、文件名 JS、编码、并行、到 WebDAV、图片导出） | 无 |
| 缓存管理 | 按分组浏览、整本下载、导出 | 仅清过期缓存 + Cookie |
| 书签导出 | JSON / Markdown | 无 |
| 文件管理 | 目录树浏览/搜索/打开/删除 | 仅 Documents 平铺 |
| WebDAV 备份 | 自动备份、恢复忽略清单、仅保留最新、自动检查、阅读进度同步/Plus | 仅手动测试连接 + 上传 |

### 3.6 设置中心

### 3.6 设置中心

> 实施状态：✅ v1 已完成（2026-08-10）——`ConfigSettingsView` 升级为设置中心：主题（9 色强调色预设，全局 .tint 生效）、封面（占位书名开关）、搜索/阅读默认、Web 端口（UserDefaults 可配）、缓存。未做：日/夜独立主题色组与壁纸、封面规则、本地密码外的其他设置项（语言/UA/Hosts/日志等，v2）。

Android `ConfigActivity` 5 个 Fragment（主题/封面/备份/其他/欢迎）基本全部未移植：

- 主题设置：日/夜主题色组（主色/强调色/背景/壁纸+模糊）、字体缩放、状态栏样式、主题列表
- 封面设置：封面规则、默认封面图、WiFi 加载、显书名/作者
- 其他设置：语言、自动刷新书架、默认主页、本地密码、UA、自定义 Hosts、Web 端口、预下载章数、位图缓存、清理 WebView、压缩数据库、并发线程数、日志开关等 ~30 项
- 欢迎设置：自定义欢迎背景/时长

iOS「配置中心」仅 3 项（搜索线程数/默认字号行距/启动清理缓存——且「启动清理缓存」只存 UserDefaults 无读取执行）。

### 3.7 媒体

| 功能 | Android | iOS 现状 |
|---|---|---|
| 音频 | ExoPlayer、4 种播放模式、倍速、定时、进度拖动、歌词、片头片尾跳过、前台服务+通知+锁屏/耳机键控制、后台播放 | AVPlayer 队列（上一/下一/播放暂停）；「我的」入口是演示数据；无倍速/定时/模式/后台控制 |
| 视频 | GSYVideoPlayer、弹幕、卷/集选集、长按倍速、全屏控制、悬浮窗后台播放、`<useweb>/<usehtml>/<md>` 富文本简介 | AVPlayer 裸播放首章 URL，无选集/弹幕/悬浮窗 |
| 漫画 | webtoon 竖向 + 横向分页、双指缩放、音量键、自动滚动、预下载数可配、色彩滤镜（同步调屏幕亮度）/EInk/灰度、底部信息栏配置 | 竖向滚动 + 放大查看器 + 目录/上下章（已较完整），缺滤镜/横向/自动滚动 |

### 3.8 TTS

> 实施状态：✅ P1-4 已完成（2026-08-10）——Info.plist `UIBackgroundModes: audio`（后台/锁屏朗读）+ 定时停止（6 档预设 + 剩余时间 + 关闭）。未做：朗读控制条（上一段/下一段等）、耳机键控制、来电暂停（v2）。

| 功能 | Android | iOS 现状 |
|---|---|---|
| 后台播报 | 前台服务 + 通知 + 锁屏控制 + 耳机键 | Info.plist 无 `UIBackgroundModes: audio`，锁屏/后台朗读会被挂起（AudioSession 已设 playback 但声明缺失） |
| 朗读控制条 | 上一段/下一段/上一章/下一章/定时停止（0–180 分钟）/转入后台 | 仅播放/暂停 + 读完切章 |
| 引擎/设置 | 系统引擎列表 + HTTP TTS、跟随系统语速、来电暂停、音频焦点、WakeLock | 系统 + HTTP TTS、语速/音调 |

## 4. 🟡 P2：增强功能未合并

- **工具类**：二维码生成（Android 在源编辑页 `shareWithQr`，iOS 只有扫码导入）、验证码对话框（`VerificationCodeActivity`）、内置浏览器能力（Android 支持 header/UA/Cookie/Cloudflare 挑战/图片保存/下载监听，iOS 仅地址栏+WKWebView）
- **协议/入口**：在线导入协议扩展（Android `legado://import/{bookSource|rssSource|replaceRule|textTocRule|httpTTS|dictRule|theme|readConfig|addToBookshelf|importonline}`，iOS 仅 `import?url=` 书源）、剪贴板 shibboleth 口令（`#L:` 导入）、系统分享接收（Android `SharedReceiverActivity` 文本分享/划词搜索/朗读，iOS 仅文件关联）→ ✅ v3：`legado://import` 自动识别全类型 + `theme`/`readConfig` + `addToBookshelf`（`WebBook.matchSource` 按 bookUrlPattern 匹配书源 → 拉详情/目录 → 入库）+ 剪贴板 `#L:` 口令；剩余：系统分享接收（Share Extension，v4）
- **文件关联**：Android 覆盖书源/RSS/规则/HTTP TTS/主题/TXT 规则/字典 7 类，iOS 仅本地书籍文件
- **App 级**：本地密码锁、隐私协议首启、更新日志/检测更新、多启动图标、`WebTileService` 快捷磁贴（iOS 无对应物，可降级为 Control Center 插件/Shortcut）→ ✅ 本地密码锁 + 隐私协议首启（`PrivacyAgreementView` 首启 sheet，同意记录）+ 更新日志（About 页）；剩余：检测更新/多图标/磁贴（v2）
- **Web 服务**：API 不全（`/getReadConfig` handler 未注入恒返回 `{}`；缺 `/saveReadConfig /getRssSource(s) /saveRssSource(s) /getReplaceRules /testReplaceRule /refreshToc /addLocalBook /cover /image` 等约 15 个端点）、无 WebSocket `/bookSourceDebug` `/rssSourceDebug` → ✅ 已补齐 `/getBookSource /saveBookSources /deleteBookSources /saveReadConfig /saveBook /deleteBook /refreshToc /addLocalBook /getRssSources /saveRssSources /deleteRssSources /getReplaceRules /saveReplaceRule /deleteReplaceRule /testReplaceRule /cover /image`；剩余：WebSocket `/bookSourceDebug` `/rssSourceDebug`（v2）
- **导出书籍服务**：批量 TXT/EPUB（自定义章节范围、文件名 JS、编码、并行、到 WebDAV、图片导出）→ ✅ v2 进展：`BookExporter.exportTxt` + `exportEpub`（标准容器 mimetype/OPF/章节 XHTML）+ 缓存管理页「导出全部书籍」TXT/EPUB 菜单；自定义章节范围/文件名 JS/WebDAV 上传留 v3
- **书签导出**：JSON / Markdown → ✅ `BookmarkExporter` + 全部书签页导出菜单
- **Widget**：静态壳（无最近阅读、无 App Group）→ ✅ 已完成（2026-08-10）：App Group（`group.io.legado.app`，主 App + Widget entitlements）+ 共享数据库（迁移旧库到共享容器，WAL + busy_timeout 跨进程）→ Widget 显示最近阅读（书名/章节/进度）+ `legado://read` 深链打开对应书；剩余：封面图加载、实时刷新（WidgetCenter reload，v2）
- **书架**：网址导入（按 `bookUrlPattern` 匹配书源）、书架 JSON 导入导出、按作者排序 → ✅ v1：`BookshelfUrlImporter` + 书架菜单「网址导入」；`BookshelfJSON` 导出/导入（元数据，同 URL 覆盖）；未做按作者排序 UI（排序枚举已有 author）
- **规则**：替换规则超时/作用范围/排除范围、TXT 目录默认规则一键导入、字典默认规则导入、规则订阅自动更新+间隔+静默模式（iOS 仅手动拉取）
- **搜索**：搜索范围（分组/单源）、精准搜索开关、书架内即时过滤

## 5. UI 逻辑未达到一致（同屏交互差异）

| 场景 | Android | iOS | 差异性质 |
|---|---|---|---|
| 搜索结果组织 | 按书聚合（同名+同作者合并，徽标显示命中源数，排序：完全匹配>标签>名称/作者） | ✅ `SearchResultAggregator` + 源数徽标 + 详情页多源切换 + 精准搜索开关 | 已对齐 v1 |
| 搜索历史 | flexbox 标签式、单条 X 删除、点击有「同名书防误搜」逻辑 | 列表式 | 形态不同 |
| 探索页 | `exploreKinds` 渲染自定义控件（url/button/text/toggle/select + JS），分组过滤，上下双向分页+页码跳转 | 书源列表 → 单页书单 | exploreKinds 未移植 |
| 书详情页 | 封面模糊背景/换封面/长按看原图、目录区、换源/分组/置顶/分享/变量/刷新/登录 底部按钮+菜单 | 封面+简介+2 按钮 | 交互面大幅缩减 |
| 书架空态 | 纯文案，导入入口在顶栏菜单 | 空态同，入口同 | ✅ 基本一致 |
| 书长按 | 进详情页 | ✅ 书架列表/网格长按 → 查看详情/编辑/删除（`BookshelfBookDetailView`） |
| 添加书签 | 弹编辑对话框（改原文/摘要） | ✅ 目录「书签」Tab 长按 → 编辑/删除（`BookmarkEditView`）；阅读页添加仍静默 |
| 删除书籍 | 确认弹窗 + 「删除原文件」勾选 | 确认弹窗（级联清缓存/书签） | 部分一致 |
| 欢迎页 | 静态闪屏（自定义图/时长，可直达最近阅读） | 首次启动 sheet（固定样式） | 形态不同 |
| RSS 收藏 | 分组 Tab + 编辑收藏（标题/分组） | 平铺列表 | 简化 |
| 备份恢复 | WebDAV 列表选择 + 忽略清单 + 自动 | 手动文件导入 + 手动上传 | 简化 |
| 书源编辑 | Tab 表单 + 全屏编辑器回填光标 + 规则高亮 | 单 Form | 简化 |

## 6. iOS 已领先/独有的点（合并时注意保留）

公平起见列出现状优于 Android 的部分，后续合并不应回退：

1. **网络导入书源**：CDN 多镜像 + 自动尝试 + 解析预览确认（Android 是裸 URL 输入直接导入）
2. **二维码导入**：相册选图兜底 + 权限引导（Android 仅扫码）
3. **搜索**：异步递增加载、失败书源单源重试（Android 无重试）
4. **阅读器**：切章保留旧正文+遮罩防闪空、下一章预取、页内位置（`durChapterPos`）保存恢复
5. **漫画**：单图失败点击重试、图片放大查看器（双指/双击缩放）
6. **交互**：非模态 toast、触觉反馈、底部控件条不遮挡正文
7. **错误态**：目录/正文加载失败均有重试 + 加入书架兜底，无死胡同

## 7. 建议合并优先级

> 实施进度：P0-1 / P0-2 已完成（2026-08-10，见第 2 节状态列）。下一批从 P1-1（书架分组/排序/布局）开始。

| 优先级 | 工作包 | 说明 | 状态 |
|---|---|---|---|
| P0-1 | 阅读正文接线：替换净化 + 阅读记录写入 + 长按选词（复制/查词） | 数据层全就绪，纯 UI 接线，性价比最高 | ✅ 已完成 |
| P0-2 | 书签/全文搜索/阅读记录列表跳转、整本下载入口 | 同上，数据已存 | ✅ 已完成 |
| P1-1 | 书架分组/排序/布局切换 | `BookGroup` API 就绪，Android 有完整交互可参照 | ✅ 已完成 |
| P1-2 | 书源批量/排序/分组/检测/导出、编辑字段补齐（类型/变量/登录持久化） | 书源是书源型 App 的核心管理面 | ✅ 已完成 |
| P1-3 | RSS 分类 Tab + 布局切换 + WebView 正文 | 工作量中等，RSS 体验完整度提升明显 | ✅ 已完成 |
| P1-4 | TTS 后台模式（Info.plist `UIBackgroundModes: audio`）+ 定时停止 | 一行声明 + 少量逻辑 | ✅ 已完成 |
| P2 | 导出书籍服务、WebDAV 自动备份、设置中心主题/封面/其他、Web 服务 API 补齐、深链协议扩展、剪贴板口令、本地密码 | 增强项，按发布节奏排 | 🔶 部分完成（导出 TXT/EPUB、书签导出、Web API 全端点、深链全类型+口令、WebDAV 自动备份、本地密码、设置中心 v1、Widget 最近阅读；仅剩分享接收/隐私协议等） |

## 8. 验证证据

- 关键断言均经 grep 交叉验证：
  - `enabledReplaceRules()`：仅在 `SearchRepository.swift` 定义（L69–76），App 层 0 调用点
  - `saveReadRecord`：调用点仅 `Container.swift:213`（`-uitest-seed` 数据）与 `RssViews.swift:277`（RSS 已读）
  - Web 服务 API：`WebServerController.buildRouter()` 仅注入 `getBookshelf/getBookSources/saveBookSource/saveBookProgress/getChapterList/getBookContent` 6 个 handler，无 `getReadConfig`
  - `UIBackgroundModes`：`App/Info.plist` 无匹配
- 本报告为静态源码阅读结论，未做运行时验证；各功能域「Android 行为」列以 legado-E 源码为准。
- 维护约定：实施某个工作包后，将对应条目从本文档移除或标记 ✅，并同步 `docs/migration-map.md`。

## 9. 实施记录

| 日期 | 工作包 | 变更 | 验证 |
|---|---|---|---|
| 2026-08-10 | P0-1 + P0-2 | 新增 Core：`Parsers/ContentProcessor.swift`、`Data/Records/Book+ReadConfig.swift`、`Reader/ReadRecordTracker.swift`、`Dict/DictQuery.swift`；新增 App：`Views/Reader/SelectablePageView.swift`、`Views/DictLookupView.swift`；改 App：`ReaderContainerView`（替换净化/计时/查词/下载全书/initialChapterIndex）、`ReaderView`（更多菜单+可选中正文）、`MediaDestinationViews`（透传章节）、`MyDataViews`（书签/阅读记录跳转）、`Phase3Views`（全文搜索跳转）；改测试：`LegadoUITests.waitForLongText` 兼容 UITextView | `swift test` 177 用例全绿（新增 15）；`xcodebuild build` ✅；UI 测试 5 项聚焦用例通过（阅读器设置面板/TTS、全部书签、全文搜索、阅读记录、我的页入口） |
| 2026-08-10 | P1-1 | 新增 Core：`Data/BookshelfSorter.swift`（6 种排序 + 内置/自定义分组过滤 + groupBit）；新增 App：`Views/GroupManageView.swift`；改 App：`BookshelfView`（分组 chips + 排序/布局菜单 + 网格视图 + 分组筛选）、`BookManageViews`（BookEditView 分组归属多选）；新增测试：`BookshelfSorterTests`（9 用例） | `swift test` 186 用例全绿（+9）；`xcodebuild build` ✅；UI 测试 4 项通过（书架管理/远程导入/阅读器/全文搜索） |
| 2026-08-10 | P1-2 | 新增 Core：`WebBook/CheckSource.swift`（六类校验+超时）、`Data/BookSourceSorter.swift`（7 种排序）、`AnalyzeUrl.addHeader` + `WebBook.Context.cookieProvider`（登录 Cookie 注入）、`SearchBook.toBook()`；新增 App：`Views/GroupManageView.swift`（上一批）外另改 `SourceManagementView`（搜索/筛选/排序/批量/检测/导出）、`BookSourceEditView`（类型/登录/高级字段）、`SourceLoginView`（Cookie 持久化 + 清除）、`Container`（CookieProviderBox）；新增测试：`CheckSourceTests`（7）+ `BookSourceSorterTests`（6） | `swift test` 199 用例全绿（+13）；`xcodebuild build` ✅；UI 测试 7 项通过（书源管理菜单/开关/粘贴导入/编辑/登录/调试/网络导入结构） |
| 2026-08-10 | P1-3 + P1-4 | P1-3 新增 Core：`Rss/RssSortResolver.swift`（分类解析）；改 App：`RssArticlesView`（分类 chips + 布局切换 + 按分类存储）、`RssArticleReaderView`（WKWebView 正文 + 源 style）；P1-4 改 Core：`TtsController`（定时停止，可注入时钟）；改 App：`TtsViewModel`（每秒 tick + 剩余时间）、`TtsSettingsView`（定时 UI）、`project.yml`（UIBackgroundModes: audio）；改测试：`waitForLongText` 兼容 WebView；新增测试：`RssSortResolverTests`（4）+ TTS 定时（3） | `swift test` 206 用例全绿（+7）；`xcodebuild build` ✅；UI 测试 5 项通过（RSS 源与文章/收藏/添加源、TTS 设置结构、阅读器设置面板） |
| 2026-08-10 | P2（第 1 批） | 新增 Core：`Backup/BookExporter.swift`（TXT 导出）、`Backup/BookmarkExporter.swift`（JSON/Markdown）、`WebServerRouter`（15 个新 API case + 解析 helper）、`SearchRepository.allReplaceRules()`；改 App：`CacheSettingsView`（导出全部 TXT）、`BookmarksView`（导出菜单）、`WebServerController`（注入全部新 handler + readConfig/rssSource/replaceRule dict + refreshToc/addLocalBook 同步包装）；新增测试：`BookExporterTests`（6）+ `BookmarkExporterTests`（3）+ `WebServerRouterApiTests`（7） | `swift test` 222 用例全绿（+16）；`xcodebuild build` ✅；UI 测试 3 项通过（缓存管理/全部书签/Web 服务开关与地址） |
| 2026-08-10 | P2（第 2 批） | 新增 Core：`WebBook/ImportRecognizer.swift`（6 类识别）、`WebBook/ImportService.swift`（全流程导入，注入仓库可测）；改 App：`Container.importContent`、`AppRouter`（`import` 深链自动识别全类型 + `importMessage`）、`RootTabView`（剪贴板 `#L:` 口令一次性导入 + toast）；新增测试：`ImportServiceTests`（10） | `swift test` 232 用例全绿（+10）；`xcodebuild build` ✅；UI 测试 3 项通过（深链确认/欢迎页/我的页入口） |
| 2026-08-10 | P2（第 3 批） | 新增 Core：`Backup/WebDavBackupScheduler.swift`（间隔判断/保留策略/时间记录）；新增 App：`WebDavAutoBackup.swift`（每分钟检查 + 上传 + prune，失败静默）；改 App：`WebDavSettingsView`（自动备份开关/间隔/保留份数 + 手动上传记时间）、`Container`（启动接线）；新增测试：`WebDavBackupSchedulerTests`（8） | `swift test` 241 用例全绿（+9）；`xcodebuild build` ✅；UI 测试 3 项通过（WebDAV 设置结构/备份导出提示/欢迎页） |
| 2026-08-10 | P2（第 4 批） | 新增 Core：`Data/LocalPassword.swift`（SHA256 摘要存储/验证/清除）、`BookExporter.exportEpub`（ZIPFoundation 生成 mimetype/container.xml/content.opf/章节 XHTML，替换净化与去章节名可选）；新增 App：`LocalPasswordView.swift`（设置/修改/清除 + 启动锁屏 `LocalLockView`）、`SettingsView` 本地密码入口、`RootTabView` 锁屏覆盖、`CacheSettingsView` 导出 TXT/EPUB 菜单；新增测试：`LocalPasswordTests`（6）+ EPUB（3） | `swift test` 250 用例全绿（+9）；`xcodebuild build` ✅；UI 测试 3 项通过（缓存管理/我的页新入口/欢迎页） |
| 2026-08-10 | P2（第 5 批） | 新增 Core：`Data/ColorHex.swift`（#RRGGBB 解析）；新增 App：`Theme/AppTheme.swift`（9 色强调色预设 + 存储）；改 App：`RootTabView`（.tint 应用强调色）、`ConfigSettingsView`（升级设置中心：主题/封面/Web 端口 + 原有搜索/阅读/缓存）、`BookCoverView`（封面占位书名开关）、`WebServerController`（端口读取 UserDefaults）；新增测试：`ColorHexTests`（5）；改测试：`testConfigSettings` 滚动查找缓存开关（Section 移到表单底部） | `swift test` 255 用例全绿（+5）；`xcodebuild build` ✅；UI 测试 4 项通过（配置中心/Web 服务/WebDAV 设置/欢迎页）。注：期间一次 3 连失败为模拟器会话卡死（idle 超时），非代码问题——手动启动验证 App 正常（0% CPU），刷新模拟器后全部通过 |
| 2026-08-10 | P2（第 6 批） | 改 Core：`WebServerRouter`（/cover /image 代理 case，空 URL 404）；改 App：`WebServerController`（imageProxy：rawData + 信号量同步拉取）、`AppRouter`（深链 theme/readConfig 特殊分支：强调色 JSON/hex 与阅读配置应用）；新增测试：`coverAndImageProxy`（1） | `swift test` 256 用例全绿（+1）；`xcodebuild build` ✅；UI 测试 3 项通过（Web 服务开关/深链确认/我的页入口） |
| 2026-08-10 | P2（第 7 批：Widget 增强） | 新增 Core：`Data/AppGroup.swift`（App Group ID + 共享库路径 + 旧库迁移 + `recentReading` 最近阅读查询，可测）、`Book: Identifiable`、`AppDatabase.open` WAL + busy_timeout（inDatabase 避免事务内改 journal）；改 App：`Container`（库迁共享容器，-uitest-reset 同步清 WAL 伴随文件）、`AppRouter`（`legado://read` 深链 + pendingOpenBook）、`RootTabView`（fullScreenCover 打开 Widget 深链书）；改 Widget：`LegadoWidget.swift`（读共享库显示最近阅读 + `legado://read` 深链）；改 project.yml（主 App + Widget entitlements，Widget 依赖 LegadoCore）；新增测试：`AppGroupTests`（5：路径回退/迁移含伴随文件/不覆盖已有/空库空态/最近阅读查询） | `swift test` 261 用例全绿（+5）；`xcodebuild build` ✅（App + Widget 含 entitlements）；UI 测试 4 项通过（欢迎页/阅读器/书源菜单/深链）。注：开发期 WAL 曾置于事务内导致启动崩溃（fatalError）已修；期间一次 idle 超时连挂为 bisect 编辑损坏的 App 包残留，卸载重装后 4 项 UI 测试恢复正常速度通过 |
| 2026-08-10 | P2（第 8 批：收尾） | 新增 Core：`WebBook.matchSource`（bookUrlPattern 正则匹配书源，可测）；新增 App：`PrivacyAgreementView.swift`（首启隐私/免责 sheet）、AboutView 更新日志；改 App：`AppRouter`（`addToBookshelf` 深链：匹配书源 → getBookInfoAwait/getChapterListAwait → 入库）、`RootTabView`（首启流程改单 sheet(item:)：隐私协议 → 欢迎页）、`Container`（-uitest-reset 清 hasAgreedPrivacy）；新增测试：`WebBookMatchSourceTests`（4）；改测试：`testWelcomePage` 加隐私步骤 | `swift test` 265 用例全绿（+4）；`xcodebuild build` ✅；UI 测试 3 项通过（欢迎页含隐私流程/关于页/书源菜单） |
| 2026-08-10 | 缺陷修复：阅读正文无换行（最终方案） | 根因：`PageLayoutEngine.paginate` 构建行时丢弃全部 `\n`，分页切分文本无段落边界。修复①（保留）：引擎在行尾保留换行符，slice 输出含段落换行，roundtrip 不变；修复②（初版曾加：UITextView 水平尺寸优先级——因无法视觉验证、用户反馈"修坏了"，已整体撤回）。**最终渲染方案**：阅读页正文回退 SwiftUI Text（P3 原始稳定方案）+ `.textSelection(.enabled)`（长按系统复制）；P0 引入的 UITextView 渲染（SelectablePageView）与依赖选词的「查词/朗读选中」入口一并撤回（挂起，待可靠方案）。新增测试：`preservesParagraphNewlines`/`newlineIncludedAtLineEnd`/`consecutiveNewlinesRoundTrip`（3） | `swift test` 268 用例全绿（+3）；`xcodebuild build` ✅；阅读器 UI 测试 21.5s 正常通过（正文渲染回归验证） |
| 2026-08-11 | 搜索聚合 + 阅读换源 + 阅读换行 UI 复核 | 新增 Core：`SearchResultAggregator`（同名同作者合并、exact/kind/contains/other 排序、源数降序、精准搜索、增量 merge）；新增 App：`ChangeSourceView`（阅读换源）；改 `SearchView`（聚合列表 + 源数徽标 + 精准搜索）、`BookDetailView`（多源切换）、`ReaderView`/`ReaderContainerView`（换源入口与重载）。模拟器截图确认阅读正文段落换行正常 | `swift test` 276 用例全绿（+8）；`xcodebuild build` ✅；模拟器 UI 截图验证阅读换行 |
| 2026-08-11 | 网址导入 + 书架 JSON + 滚动翻页 | 新增 Core：`BookshelfUrlImporter`、`BookshelfJSON`；新增 App：`UrlImportView`；改 `BookshelfView`（网址导入/导出导入 JSON 菜单）、`AppRouter`（复用 UrlImporter）、`ReaderView`（横向/上下滚动切换）。模拟器：菜单项可见；阅读器底部显示「滚动」 | 新增 11 单测；`xcodebuild build` ✅；模拟器点击验证 |
| 2026-08-11 | 目录双 Tab + 书架下拉刷新 | 新增 Core：`ChapterListFilter`、`BookshelfTocRefresher`；改 `TOCView`（章节/书签 Tab、搜索、反转、定位）、`BookshelfView`（refreshable）、`BookmarkRepository` 查询 | 新增 7 单测；`xcodebuild build` ✅；模拟器目录 sheet 可见 |
| 2026-08-11 | 进度条 + 点击区 v1 | 新增 Core：`ReaderTapZone`/`ReaderProgress`；改 `ReaderView`（中区菜单/进度条、左中右点击、按页/按章滑条） | 新增 6 单测；`xcodebuild build` ✅；模拟器进度条 UI 可见 |
| 2026-08-12 | 自动翻页 v1 | 新增 Core：`ReaderAutoPager`；改 `ReaderView`（工具栏 ▶/暂停、更多菜单、顶栏徽标、间隔设置） | 新增 4 单测；`xcodebuild build` ✅；模拟器 3s 自动翻页 7→8→9/12 |
| 2026-08-12 | 繁简转换 v1 | 新增 Core：`ChineseConverter` + OpenCC `chinese-s2t/t2s.json`；改 `ReaderView`（显示层转换、设置/菜单切换） | 新增 6 单测；`xcodebuild build` ✅；模拟器简→繁可见「機械/飛爪/已經」 |
| 2026-08-12 | 长按详情 + 书签编辑 + 滚动续读 | 改 `BookshelfView`（列表/网格长按详情）、`ReaderContainerView`（`TOCView` 书签编辑/删除 + `BookmarkEditView` + 滚动 feed 续读 `loadNextIntoFeed`）、`Bookmark: Identifiable`、`ReaderView`（滚动 feed + 章末 sentinel） | `xcodebuild build` ✅；模拟器：长按菜单弹出；滚动章末自动加载下一章（DB 进度 0→1 第二章） |
| 2026-08-22 | Batch A 收尾（A1/A2/A3/A5） | A1 音量键翻页 Core `VolumePageTurner`（方向映射+防抖）＋6 单测；A2 音量键 App 接线（`VolumeKeyObserver` KVO 观察器 + `reader_volume_page_turn` 开关）；A3 书详情页长按封面看原图（`fullScreenCover` + `封面原图` 标识 + `testBookDetailEnhancements`）；A5 阅读字体宋体/楷体（`reader_font_design` 3/4）。A4 书架未读角标复用既有 `testBookshelfTopMenuEntries` | 各切片单测全绿；`xcodebuild build` ✅；UI 回归通过 |
| 2026-08-22 | Batch B1–B3 | B1：S1 全局 UA（`HttpClient.userAgentProvider`+`applyUserAgentIfMissing`）、S2 自动刷新书架（`ShelfAutoRefreshPolicy`+`ShelfAutoRefresher`）、S3 预下载章数（`PreDownloadPolicy`）。B2 书源分组（`BookSourceRepository` 分组 + `SourceManagementView` 分组 chips + `SourceGroupManageView` + 批量移动）＋`BookSourceGroupTests`/`BookSourceSorterTests`。B3 RSS 分页（`RssFetcher.fetchPage/nextPageLink` + 加载更多）＋4 单测 | 各切片单测全绿；`xcodebuild build` ✅；UI 回归通过 |
| 2026-08-22 | Batch B4–B8 | B4 导出增强（B4-1 导出到 WebDAV、B4-2 自定义章节范围 `BookRangeExportView`、B4-3 文件名 JS `ExportFileName`）；B5 Share Extension（target + `legado://import`/`addToBookshelf`/`search` 深链 + App Group 共享文件兜底 + 普通文本兜底 `pendingSearchText`）；B6 exploreKinds（`ExploreKind`+`ExploreKindsParser`+`ExploreKindResolver`(JS)+`ExploreUrlBuilder` + 分类 chips/控件表单/双向分页）＋`ExploreKindsTests`；B7 阅读页添加书签弹框（`BookmarkEditView`+`allowDelete`+`.sheet`）；B8 横竖屏锁定（`LegadoOrientation`+`LegadoAppDelegate` + 阅读器进出设/还原） | 各切片单测全绿；`xcodebuild build` ✅；UI 回归通过 |
| 2026-08-22 | Batch B9–B14 | B9 漫画（自动滚动+横向分页 `manga_page_mode`+色彩滤镜 `ComicFilter`）；B10 WebServer WebSocket `/bookSourceDebug` `/rssSourceDebug`；B11 规则订阅自动更新（`RuleSubAutoUpdatePolicy`+`RuleSubAutoRefresher`+`Container.applyRuleSub`）＋ TXT/字典默认规则一键导入（`DefaultData`）；B12 搜索范围（`searchScope` 分组/单源）；B13 Widget 封面图+定时刷新（`AppGroup.coverURL`+`WidgetCenter.reloadAllTimelines`）；B14 仅保留最新+阅读进度同步（`ProgressSync`）+ 恢复忽略清单（`BackupManager.RestoreCategory`+`importBackup(ignore:)`） | 各切片单测全绿（`VolumePageTurnerTests`/`ComicFilterTests`/`RuleSubAutoUpdatePolicyTests`/`ProgressSyncTests`/`BackupManagerIgnoreTests` 等）；`xcodebuild build` ✅；UI 回归通过 |
| 2026-08-23 | B15 媒体/浏览器专项 | 带二维码分享（`App/QRCode.swift`）、音频定时停止、音频倍速/后台控制（`AudioNowPlayingManager`+远程命令）、音频播放模式（顺序/单曲/随机）、内置浏览器 UA（`customUserAgent`）、视频选集/富文本（`VideoBookPlayerView`）、视频弹幕（mock+滚动层）、视频悬浮窗（`FloatingVideoController` 可拖小窗）、图片保存/下载监听（相册/Documents+`WKDownload`）、验证码对话框（`VerificationCodeView`+mock 回环）、音频后台下载（`AudioBookDownloader`+离线播） | 各切片单测全绿（`AudioBookDownloaderTests` 等）；`xcodebuild build` ✅；UI 回归通过 |
| 2026-08-23 | S5 Hosts 运行期 | HTTP + HTTPS/自签 TLS：`CustomHostsURLProtocol`（canonical 改 IP+Host 头、防重入）+ `HttpClient` 默认会话注册 + Config/启动注入 + 内层 `TrustAllURLSessionDelegate` 会话 | `CustomHostsTests`/`CustomHostsURLProtocolTests` 全绿；`xcodebuild build` ✅ |
| 2026-08-23 | S4 全量 i18n + 语言开关 | `App/Resources/{en,zh-Hans}.lproj/Localizable.strings`：**731 唯一键**、对齐无重复、`plutil -lint` OK；`key=中文原文` + zh 回退保既有 XCUITest；动态串/三元/`String` 返回值用 `String(localized:)`/`String(format:)`（`%lld`/`%@`/`%%`）；迁移 SettingsView/MyDataViews/ToolViews/RuleViews/RssViews/BookshelfView/BookDetailView/SearchView/SourceManagementView/Phase3Views/ExploreView/AboutView/PrivacyAgreementView/LocalPasswordView/UrlImportView/ChangeSourceView/GroupManageView/BookSourceEditView/BookSourceImportViews/BookManageViews/RuleSubViews/RssEditViews/SourceGroupManageView/Reader*/Media*/RootTabView(Tab 标签)；语言开关（跟随系统/中文/English → `AppleLanguages`+重启生效）；新增 `testEnglishLanguageSwitch` | `swift test` 414/85 全绿；`xcodebuild build` ✅；`testEnglishLanguageSwitch` 通过（英文「Me」/「About Legado」，16.6s）；en 译文扫描干净（见第 10 节） |

## 10. 全量验证清单（本会话 2026-08-22/23）

### 自动化（均已通过）
| 类别 | 命令 | 结果 |
|---|---|---|
| Core 单测 | `swift test` | **414 tests / 85 suites 全绿**（2026-08-23 复核） |
| App 构建 | `xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build` | **BUILD SUCCEEDED**（App+Widget+Share） |
| 语言切换专项 | `xcodebuild test ... -only-testing:LegadoUITests/LegadoUITests/testEnglishLanguageSwitch` | **passed**（英文「Me」Tab +「About Legado」，16.6s） |
| 代表性 UI 回归 | 12 项（配置/设置/书源/书源分组/阅读器/TOC/书架/缓存/漫画/视频/音频/章节范围导出） | 全 passed |

### 译文校对扫描（en 全量，2026-08-23）
| 检查 | 结果 |
|---|---|
| en / zh 键数对齐 | 731 / 731 |
| 仅单侧存在键 | 0 |
| en 含中日韩（CJK） | 2（`中文` 语言名选项、`HTTP TTS：%@` 标签格式串，均为故意保留） |
| en 空值 | 0 |
| en==zh 同值 | 6（`URL`/`Cookie`/`WebDAV`/`English`/`中文`/`HTTP TTS：%@`，均为专有名词或代码） |

> **详细回执**：`docs/aegis/2026-08-23-session-completion.md`。**残余项**：en 译文为逐批手写，上表为程序化覆盖/漏包扫描；**全 App 界面物理视觉校对（设备切英文逐屏截图）需人工执行**；音量键翻页/真机方向/真实弹幕源/WKWebView header 注入/Cloudflare 挑战/验证码真实源等留专项或真机验证。
