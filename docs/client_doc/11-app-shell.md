# 11 App 壳层、依赖注入与全局服务

> 状态：已核实（2026-12-22，基于当前工作区源码与启动失败/重试 UI 回归）
> 来源：`App/*.swift`、`App/DI/Container.swift`、`App/DI/ReplaceRuleExecutorStore.swift`、`App/DI/TtsViewModel.swift`、`App/DI/CookieProviderBox.swift`、`App/Services/BookshelfRefresh.swift`、`App/Theme/AppTheme.swift`；README.md；docs/roadmap.md
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

App 壳层负责进程启动、依赖容器构建、路由/深链分发、全局单例服务（网络监听、音频会话、锁屏信息、壁纸、自动备份/刷新）与主题解析。它不承载书源规则、分页算法等业务逻辑——这些位于 `Sources/LegadoCore/`，壳层只做 SwiftUI 接线。

## 2. 启动链路

- `LegadoApp` 持有 `AppStartup`，音频会话在 `init()` 配置；启动状态为 loading、ready(container/router) 或 failed(message)（`App/LegadoApp.swift:6`、`App/DI/AppStartup.swift:6`）。
- 仅持久库成功打开后才挂载 `RootTabView` 并注入容器与路由；失败显示错误与重试，不提供可写书架（`App/LegadoApp.swift:22`、`:33`）。
- 成功界面出现和回前台时异步消费 Share 文件；前台激活另补跑自动任务并排期后台刷新；本地文件 security scope 覆盖整个后台导入（`App/LegadoApp.swift:40`、`:48`、`:66`）。
- `LegadoAppDelegate` 经 `@UIApplicationDelegateAdaptor` 接入：`willFinishLaunching` 按 `app_language` 写 `AppleLanguages`（重启生效）并注册 `BGTaskScheduler` 后台刷新，`supportedInterfaceOrientationsFor` 返回 `LegadoOrientation.current`（`App/LegadoAppDelegate.swift:19-35`）。
- `AppContainer.load()` 只缓存成功容器；私有可抛错构造器迁移 App Group 旧库、打开持久库，成功后才装配 Repository 和服务；失败传给 `AppStartup.retry`，不回退内存库（`App/DI/Container.swift:11`、`:51`、`App/DI/AppStartup.swift:16`）。
- 初始化后半段：安装默认书源/TXT 规则、按 `-uitest-seed-*` 预置测试数据，启动 `WebDavAutoBackup`、`ShelfAutoRefresher`、`RuleSubAutoRefresher` 三个常驻执行器（进程内轮询只在 App 活跃时执行），并按 `cleanup_cache_on_launch` 异步清缓存（`App/DI/Container.swift:105-162`）。
- WebServer 不在启动时自动开启，由设置页手动 start/stop。

## 3. 依赖注入与响应式数据流

- 视图通过 `@EnvironmentObject` 获取成功装配的容器与显式注入的路由；Web 服务页也显式传入该容器（`App/LegadoApp.swift:35`、`App/AppRouter.swift:24`、`App/Views/ToolViews.swift:10`）。
- `AppContainer` 持有 `database`、`httpClient`、`books`、`sources`、`search`、`bookmarks`、`rss`、`cache`、`system`、`contentStore`、`tts`、`localPassword` 等（`App/DI/Container.swift:18-43`），并提供 `webBookContext()` 给网络/规则异步 API（`App/DI/Container.swift:423`、`App/Views/SearchView.swift:304`）。
- 读取侧统一走 GRDB `ValueObservation` 包装的 `AsyncStream`（`Sources/LegadoCore/Data/Database.swift:41-43`），视图在 `.task { for await ... }` 中订阅（`App/Views/BookshelfView.swift:115-125`、`App/Views/SourceManagementView.swift:196-200`、`App/Views/RssViews.swift:98-102`）。
- 写入侧直接在 MainActor 调仓库并用 `try?`（`App/Views/BookshelfView.swift:141`、`App/Views/SearchView.swift:401`）。
- 跨页状态仅 `AppRouter` 的 `@Published`（tab / 深链 / pendingSearchText）与 `@AppStorage`/UserDefaults；无 ViewModel 层，页面以本地 `@State` 为主（`App/AppRouter.swift:11-20`）。

## 4. 路由与深链

- `AppRouter` 发布 `selectedTab`、`pendingOpenURL`、`importMessage`、`pendingOpenBook`、`pendingSearchText`（`App/AppRouter.swift:12-20`）。
- `handle(url:)` 按 host 分发（`App/AppRouter.swift:40-82`）：
  - `bookshelf` / `search` / `explore` / `settings` → 切 Tab；
  - `import` → 支持 `url`/`src` 与路径类型 `bookSource|rssSource|replaceRule|txtTocRule|dictRule|httpTTS|theme|readConfig`；
  - `open` → 弹外链确认；
  - `read?url=` → 查库取书、`pendingOpenBook`、刷新 Widget（`App/AppRouter.swift:65`）；
  - `addToBookshelf` → 按 URL 匹配书源拉详情入架（`App/AppRouter.swift:85-99`）；
  - 未知 host 回书架。
- 远程内容抓取/类型识别在 `App/AppRouter.swift:103-132`；主题导入写 `AppTheme.currentHex`（`App/AppRouter.swift:135-148`）。
- 文件 URL 不走 Router：`LegadoApp.handleOpenURL` 对 txt/text/md/epub 开启安全作用域并异步调用 `importLocalFile`（解析/写库在后台任务，scope 覆盖整个任务；`App/LegadoApp.swift:44-57`、`App/DI/Container.swift:491-512`）。Share 收件箱同理异步消费（`App/DI/Container.swift:467-481`）。
- URL scheme `legado` 由 XcodeGen 注册（`project.yml:52-54`）；未发现 Universal Link/Associated Domains。
- UI 侧联动：`TabView(selection: $router.selectedTab)`（`App/Views/RootTabView.swift:40-53`）；`pendingOpenBook` 用 fullScreenCover 打开阅读器（`App/Views/RootTabView.swift:80-94`）；`pendingOpenURL` 确认后 `UIApplication.open`（`App/Views/RootTabView.swift:110-125`）；`importMessage` 用 toast 展示（`App/Views/RootTabView.swift:95`）。
- `-uitest-deeplink` 启动参数由 `handleLaunchArgumentIfPresent()` 消费（`App/AppRouter.swift:29-37`；调用点 `App/Views/RootTabView.swift:55-57`）。

## 5. 全局服务

| 服务 | 职责 | 关键锚点 |
|---|---|---|
| `WifiMonitor` | `NWPathMonitor` 单例，`@Published isOnWiFi`，供“仅 WiFi 加载封面”策略使用 | `App/NetworkMonitor.swift:8-24` |
| `AudioSessionManager` | `.playback + .spokenAudio + .duckOthers` 并激活，启动时调用 | `App/AudioSessionManager.swift:9-19` |
| `AudioNowPlayingManager` | 锁屏/控制中心 Now Playing；远程 play/pause/next/previous 闭包由播放视图注入 | `App/AudioNowPlayingManager.swift:11-62`、`App/Views/Media/MediaViews.swift:106-111` |
| `WallpaperStore` | JPEG 写 `Documents/wallpaper.jpg`，路径存 `wallpaper_path` | `App/WallpaperStore.swift:9-58` |
| `WebDavAutoBackup` | 每 60s 轮询（仅前台）；导出 JSON/编码在后台任务，上传 `/legado-backup/` 与阅读进度，按保留策略删旧文件，失败静默；后台由 `BGAppRefreshTask` 调用 `runNow(allowInBackground: true)` | `App/WebDavAutoBackup.swift:36-89` |
| `BackgroundTasksCoordinator` | 注册/排期 `BGAppRefreshTask`（identifier `io.legado.app.autobackup`），到期执行 `runAutoTasksNow(allowInBackground: true)`，expirationHandler 取消工作 | `App/BackgroundTasksCoordinator.swift:15-42` |
| `WebServerController` | 手动启停局域网服务，构建书架/书源/RSS/阅读配置/替换规则/图片代理 API 路由，端口取 `web_port` | `App/WebServerController.swift:19-45,84-258,326-352` |
| `RuleSubAutoRefresher` | 每 60s 轮询（仅前台），按订阅 `autoUpdate`/`updateInterval` 应用规则订阅；后台刷新共用 `runNow` | `App/RuleSubAutoRefresher.swift:17-56` |
| `ShelfAutoRefresher` | 每 60s 轮询（仅前台），按 `ShelfAutoRefreshPolicy` 选到期网络书刷新；书架全表读取在后台任务 | `App/ShelfAutoRefresher.swift:17-57` |
| `BookshelfRefresh` | 手动下拉与自动刷新共用；`refreshOne` 拉目录存书+章节，`refreshAll` 用 TaskGroup 并行 | `App/Services/BookshelfRefresh.swift:7-46` |
| `QRCode` | CoreImage 生成二维码，供书源分享 | `App/QRCode.swift:10-23` |

## 6. 主题

- `AppTheme` 提供 9 个预设强调色，日/夜独立存 `accent_color` / `accent_color_dark`；`AccentThemePolicy.resolveHex` 按深浅模式取色，非法 hex 回退系统 `Color.accentColor`（`App/Theme/AppTheme.swift:14-50`）。
- `RootTabView` 用其计算全局 `.tint`（`App/Views/RootTabView.swift:54`）。
- 阅读器主题（四套纸色）在 `App/Views/Reader/ReaderTheme.swift:5-41`，见 `13-reader-ui.md`。

## 7. 当前状态与限制

- 三个自动刷新器有前台轮询及 `BGTaskScheduler` 补跑；挂起时由系统择机调度，不保证准点，打开数据库失败的后台任务返回失败（`App/BackgroundTasksCoordinator.swift:35`）。
- 版本 0.6.0/build 6，iOS 16+，Swift 5 语言模式，iPhone/iPad（`App/Info.plist:75-76`、`:88-89`；`project.yml:6-7`）。
- App Group `group.io.legado.app` 真机需开发者账号启用；模拟器任意 ID 可用（`Sources/LegadoCore/Data/AppGroup.swift:19-20`）。
- 仅自定义 URL scheme，无 Universal Link。
- DB 打开失败进入可重试错误界面；Core 迁移不自动清库，失败不产生可写临时书架（`App/DI/AppStartup.swift:16`、`Sources/LegadoCore/Data/Migrations.swift:12`）。
- `project.yml` 注明 iOS `LegadoCoreTests` bundle 存在 GRDB/ZIPFoundation 链接问题，未进 scheme（`project.yml:193`）。

## 8. 关键文件索引

| 文件 | 职责 |
|---|---|
| `App/LegadoApp.swift` | App 入口、注入、URL/分享消费 |
| `App/LegadoAppDelegate.swift` | 语言与方向 |
| `App/DI/Container.swift` | 依赖容器与启动副作用 |
| `App/DI/ReplaceRuleExecutorStore.swift` | 替换规则 JS 执行器缓存、超时弃用与重建上限 |
| `App/DI/TtsViewModel.swift` | TTS SwiftUI 状态、高亮映射与定时停止 |
| `App/DI/CookieProviderBox.swift` | 网络线程安全读取书源 Cookie |
| `App/AppRouter.swift` | 深链路由与导入分发 |
| `App/Views/RootTabView.swift` | 根容器与首启流程 |
| `App/NetworkMonitor.swift`、`App/AudioSessionManager.swift`、`App/AudioNowPlayingManager.swift`、`App/WallpaperStore.swift` | 系统能力单例 |
| `App/WebDavAutoBackup.swift`、`App/RuleSubAutoRefresher.swift`、`App/ShelfAutoRefresher.swift`、`App/Services/BookshelfRefresh.swift`、`App/BackgroundTasksCoordinator.swift` | 自动任务（前台轮询 + 系统后台刷新）与书架刷新 |
| `App/WebServerController.swift` | 局域网服务 API 组装 |
| `App/Theme/AppTheme.swift` | 强调色/日夜策略 |
