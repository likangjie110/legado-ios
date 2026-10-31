# 12 App 主界面（书架 / 搜索 / 发现 / 书源管理 / 设置）

> 状态：已核实（2026-10-31，基于当前工作区源码）
> 来源：`App/Views/*.swift`（不含 `Reader/`、`Media/` 子目录，共 36 文件、约 9052 行）；README.md
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 页面组织

- 根容器 `RootTabView` 用 `TabView(selection: $router.selectedTab)` 承载四个 Tab：书架 0、搜索 1、发现 2、我的/设置 3（`App/Views/RootTabView.swift:40-53`）。
- 根层还负责首启流程 `LaunchStep`（`App/Views/RootTabView.swift:8-16`）与 sheet（隐私协议 → 欢迎页，`:96-109`）、全局壁纸 `WallpaperBackground()`（`:34`）、本地密码锁屏 overlay（`:66-71`）、Widget/深链待开书籍 fullScreenCover（`:80-94`）、视频悬浮小窗 overlay（`:73-79`）、剪贴板 `#L:` 口令导入（`:130-145`）。
- 页面状态以本地 `@State` 为主，跨页共享走 `AppRouter` 与 `@AppStorage`；无独立 ViewModel 层（详见 `11-app-shell.md`）。

## 2. 书架

- `BookshelfView`（`App/Views/BookshelfView.swift:9`）：`layoutRaw >= 2` 为网格（2/3 列），否则列表（`:59-63`）；列表用 `List` + 滑动/长按菜单（`:153-189`），网格用 `LazyVGrid`（`:191-221`）。
- 分组：工具栏下拉（全部/本地/音频/视频/自定义，`:259-282`）+ 横向分组 chips（`:445-473`）；排序 6 种（`:293-317`）；`.searchable` 过滤书名/作者（`:36-44`）。
- 下拉刷新：并行更新可见网络书（`:224-240`，调用 `BookshelfRefresh.refreshAll`），工具栏显示进度（`:73-75`）。
- 导入/管理菜单（`:353-406`）：本地 TXT/EPUB/MD、网址导入、远程导入、书架 JSON 导入导出、书架管理、分组管理、更新目录、缓存管理。
- 数据订阅：`flowBooks` / `flowGroups` 的 `.task { for await ... }`（`:115-125`）。
- 批量管理 `BookshelfManageView`（`App/Views/BookManageViews.swift:94`）：`List(selection:)` 多选（`:102`）、编辑/完成切换（`:119-124`）、逐本 `deleteBookCascading`（`:134-149`）。
- `BookEditView`（`App/Views/BookManageViews.swift:7`）编辑书名/作者/类型/简介，并用位掩码改分组（`:74-88`）；`RemoteImportView`（`:162`）远程 URL 导入。
- 书架长按详情 `BookshelfBookDetailView`（`App/Views/BookshelfView.swift:525`）支持相册自定义封面（`:613-646`）与恢复默认（`:648-657`）。

## 3. 搜索与发现

- `SearchView`（`App/Views/SearchView.swift:7`）：搜索范围三态（全部/按分组/按单源，`:27-29`、`:242-265`），精准搜索与并发数来自 `@AppStorage`（`:25-26`）。
- `search()`（`:267-341`）校验书源、写搜索历史，以 `WebBookSearch.searchStream` 异步递增消费（`:304-328`），每源完成即去重追加并按 `SearchResultAggregator.merge` 聚合；进度“已完成 X/Y”与取消（`:38-51`、`:344-347`）；失败源列表支持单源重试（`:137-151`、`:350-377`）。
- 结果按类型分流：文字书列表、漫画（type==2）三列网格（`:93-126`）；行内可加入/移出书架（`:380-404`）；历史关键词 flow 订阅与删除/清空（`:60-92`、`:184-188`）。
- `ExploreView`（`App/Views/ExploreView.swift:5`）只展示 `enabled && exploreUrl 非空` 的书源（`:48-52`）。`ExploreSourceView`（`:57`）解析 `ExploreKind`（`:117-127`），顶部 chips 切分类（`:225-248`），非 url 控件渲染 text/select/toggle 表单并按模板生成 URL（`:166-223`）；底部分页栏（`:131-163`），数据来自 `WebBook.exploreBookAwait(page:)`（`:250-260`）。

## 4. 详情与换源

- `BookDetailView`（`App/Views/BookDetailView.swift:5`）：封面模糊背景（`:211-230`）、长按全屏原图（`:233-262`）、书名作者类型源/最新章节、多源内嵌列表（`:78-110`）、简介、目录前 5 章 + 全部 sheet（`:123-137`、`:301-315`）、底部操作栏换源/加入书架/开始阅读/分享/刷新（`:265-298`）；目录先缓存后网络（`:189-208`）。
- 换源 sheet（`:318-348`）切换 `selected` 并刷新书架状态与目录。
- `ChangeSourceView`（`App/Views/ChangeSourceView.swift:6`）是阅读中手动换源：按书名搜索全部启用源（`:127-153`），排序为同名同作者 → 同名 → 名称互含并去重（`:110-125`）；选中后删旧章缓存/旧书/自定义封面，写回新 `bookUrl`、源、元数据并重置进度（`:155-190`）。

## 5. 书源管理

- `SourceManagementView`（`App/Views/SourceManagementView.swift:6`）：列表行编辑入口 + 独立启用开关（`:85-103`），搜索/分组 chips（`:206-237`），7 项筛选（`:279-292`），7 种排序 + 升降序（`:303-334`）。
- 批量菜单：批量启停、移动分组、导出所选、删除（`:242-276`）；更多菜单汇总添加、粘贴/文件/网络/二维码导入与二维码分享、检测、分组管理、导出、调试、登录、代码编辑（`:337-360`）。
- 书源检测用 TaskGroup 并发并回写 `respondTime`（`:551-585`）；文件导入 `fileImporter`（`:147-153`、`:587-599`），粘贴 sheet（`:610-639`）。
- `BookSourceEditView`（`App/Views/BookSourceEditView.swift:5`）为 Form 五段：基本信息（名称/地址/分组/备注/类型 0-4/启用/启用发现，`:40-56`）、搜索（`:57-62`）、详情/目录/正文（含 `coverRule`，`:63-68`）、发现/高级（`:69-78`）、登录（`loginUrl`/`loginCheckJs`/CookieJar，`:79-85`）、高级（`bookUrlPattern`/`coverDecodeJs`/`eventListener`/`customButton`/`variableComment`，`:86-94`）；规则字段均为等宽 TextEditor 原文，无结构化规则编辑器（`:112-120`）。
- 导入视图 `BookSourceImportViews.swift`：`NetworkImportView`（`:24`）含自定义地址、7 个预设镜像（`:10-20`）、“自动导入”顺序尝试（`:188-217`），解析预览新增/更新后确认入库（`:126-160`）；`QRCodeImportView`（`:247`）AVCapture 实时扫码（`:389-494`）+ 相册 Vision 识别兜底（`:312-323`、`:372-383`）。
- `SourceGroupManageView`（`App/Views/SourceGroupManageView.swift:5`）按 `bookSourceGroup` 字符串增/改名/删（`:70-81`）；新建分组仅提示“给书源设置该分组名即可归类”，不落库（`:59-68`）。
- `GroupManageView`（`App/Views/GroupManageView.swift:6`）是书架分组：上限 62（`:14`），增/重命名/显隐/拖拽排序（`:80-119`），删除时清除书籍分组位（`:121-134`）。

## 6. 规则、RSS 与设置

- `RuleViews.swift` 管理 TXT 目录规则（`:7`）与词典规则（`:165`），支持导入默认；`RuleSubViews.swift` 管理规则订阅（`:7`）与代码编辑 `jsLib`/正文规则（`:166`）。
- `RssViews.swift`：订阅源列表（`:7`，启停/滑动编辑删除/拖拽保存 `customOrder`）；`RssArticlesView`（`:123`）分类 chips、5 种布局（`:178` 布局解析、`:456-490` 布局菜单写回 `articleStyle`）、刷新抓取按请求代次 + 固定分类事务替换（`:504-530`）、`link rel=next` 加载更多（`:532-556`）；`RssArticleReaderView`（`:558`）WebView 渲染正文、收藏、标记已读（`:638`、`:648`）；收藏页（`:666`）；正文 WebView 支持导航级 URL 黑白名单 + `WKContentRuleList` 子资源过滤、内联视频、长按存图；`RssUrlFilterSettingsView`（`:702`）。`RssEditViews.swift:7` 编辑源字段，`:109` 调试页。
- `SettingsView`（`App/Views/SettingsView.swift:12`）四分组：订阅（`:16`）、数据（`:28-79`）、服务（`:80-116`）、关于（`:117-125`）。
- `MyDataViews.swift`：替换规则（`:7`）、全部书签 + JSON/Markdown 导出（`:202`）、阅读记录（`:309`）、缓存/Cookie 与整库 TXT/EPUB 导出（`:385`）、单本章节范围导出（`:541`）。
- `ToolViews.swift`：局域网 Web 服务（`:6`）、备份恢复 JSON/Android zip（`:60`）、TTS 参数（`:176`）、WebDAV 连接/上传/进度同步/自动备份（`:246`）。
- `DictLookupView`（`App/Views/DictLookupView.swift:6`）复用 Core `DictQuery.query`；`VerificationCodeView`（`:7`）仅为验证码输入组件（`mockCaptcha()` 在 `:57`）；`LocalPasswordView`（`:5`）与 `LocalLockView`（`:75`）；`WallpaperBackground`（`:6`）；`PlaceholderView`（`:4`）为兼容 iOS16 的空态组件（7 处空态使用）。
- Phase 3 的功能已按业务域拆成独立 Module：全文搜索 `FullTextSearchView`（`App/Views/FullTextSearchView.swift:12`，搜索入口 `:74`，摘要用 Core `FullTextSearchSnippet` 有边界截取）；内置浏览器 `WebBrowserView`（`App/Views/WebBrowserView.swift:22`）及其 CF 挑战提示 / WebView 适配器（`:154`、`:196`）；书源调试 `BookSourceDebugView`（`App/Views/BookSourceDebugView.swift:12`）；书源登录与 Cookie 抓取 `SourceLoginView`（`App/Views/SourceLoginView.swift:17`、抓取 `:223`）；配置中心 `ConfigSettingsView`（`App/Views/ConfigSettingsView.swift:28`）；文件管理 `FileManageView`（`App/Views/FileManageView.swift:12`）；欢迎页 `WelcomeView`（`App/Views/WelcomeView.swift:12`）。`App/Views/Phase3Views.swift:1` 仅保留拆分说明。

## 7. 与 Core 层的交互

- 入口注入：`AppStartup` 成功打开持久库后装配容器和路由，再注入业务页面；失败只有重试界面（`App/DI/AppStartup.swift:16`、`App/LegadoApp.swift:20`）。
- 书架文件导入与文件深链共用后台解析/写入入口，security scope 保持到异步工作结束，错误回显文件名及原因（`App/Views/BookshelfView.swift:499`、`App/DI/Container.swift:491`）。
- 读取：GRDB `ValueObservation` → `AsyncStream`（`Sources/LegadoCore/Data/Database.swift:41-43`），视图 `.task` 订阅。
- 写入：MainActor 直接调 Repository（`try?`）。
- 网络/规则：经 `container.webBookContext()` 传入异步 API（`App/Views/SearchView.swift:304`、`App/Views/ExploreView.swift:254`、`App/Views/BookDetailView.swift:197-200`）。

## 8. 当前状态与限制

- 本目录无 TODO/FIXME；空态统一用 `PlaceholderView`，不存在整页占位 Tab。
- 书源分组是字符串派生集合：新建分组不持久化（`App/Views/SourceGroupManageView.swift:59-68`），只有改名/删除会批量更新书源。
- 书源规则编辑仅原文 TextEditor，无字段级规则构建器（`App/Views/BookSourceEditView.swift:112-120`）。
- 配置中心自述“按书源规则生成封面将在 v2 提供”（`App/Views/ConfigSettingsView.swift:150`）；关于页记载“查词/朗读选中已暂停，后续版本恢复”（`App/Views/AboutView.swift:48`）。
- 内置浏览器对 Cloudflare 挑战只检测/提示、不自动绕过（`App/Views/WebBrowserView.swift:11-18`、`:276-295`）；验证码为本地 mock（`App/Views/SourceLoginView.swift:115-126`）。
- Explore 控件仅支持 text/select/toggle，其余类型忽略（`App/Views/ExploreView.swift:186-211`）。
- RSS 正文为 WebView 渲染（`App/Views/RssViews.swift:558`），文章内容仍是文本转义后拼 HTML，不是完整 HTML 规则解析。
- RSS 分类刷新以请求代次 + 固定 `sort` 写入：切分类后旧请求返回会被丢弃，删除+写入在单事务内（`App/Views/RssViews.swift:504-530`；`Sources/LegadoCore/Data/Repositories/RssRepository.swift:83-94`）。

## 9. 关键文件索引

| 文件 | 职责 |
|---|---|
| `App/Views/RootTabView.swift` | 四 Tab 根容器、首启与全局浮层 |
| `App/Views/BookshelfView.swift`、`App/Views/BookManageViews.swift` | 书架展示、批量管理、编辑、远程导入 |
| `App/Views/SearchView.swift` | 多源聚合搜索 |
| `App/Views/ExploreView.swift` | 发现页（exploreKinds/分页） |
| `App/Views/BookDetailView.swift`、`App/Views/ChangeSourceView.swift` | 详情、换源 |
| `App/Views/SourceManagementView.swift`、`App/Views/BookSourceEditView.swift`、`App/Views/BookSourceImportViews.swift`、`App/Views/SourceGroupManageView.swift` | 书源管理全链路 |
| `App/Views/RuleViews.swift`、`App/Views/RuleSubViews.swift` | TXT/词典规则、规则订阅 |
| `App/Views/RssViews.swift`、`App/Views/RssEditViews.swift` | RSS 阅读与编辑 |
| `App/Views/SettingsView.swift`、`App/Views/MyDataViews.swift`、`App/Views/ToolViews.swift` | 设置、数据导出、备份/WebDAV |
| `App/Views/FullTextSearchView.swift`、`App/Views/WebBrowserView.swift` | 全文搜索、内置浏览器与 CF 挑战提示 |
| `App/Views/BookSourceDebugView.swift`、`App/Views/SourceLoginView.swift` | 书源调试、登录与 Cookie 抓取 |
| `App/Views/ConfigSettingsView.swift`、`App/Views/FileManageView.swift`、`App/Views/WelcomeView.swift` | 配置中心、文件管理、欢迎页 |
