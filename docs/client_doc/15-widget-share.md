# 15 Widget 与 Share 扩展

> 状态：已核实（2026-12-22，基于当前工作区源码与 R3 定向回归）
> 来源：`Widget/LegadoWidget.swift`、`Share/`、`Sources/LegadoCore/Data/ShareImportInbox.swift`、`ShareInboxConsumer.swift`、`Sources/LegadoCore/WebBook/ImportService.swift`、`RuleSubscriptionService.swift`、`App/LegadoApp.swift`、`App/DI/Container.swift`
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. Widget（WidgetKit）

- `LegadoWidget`（kind `LegadoWidget`，small/medium）用 `StaticConfiguration`；Timeline 只有单条 entry，`policy: .atEnd`（`Widget/LegadoWidget.swift:128-138`、`:25-30`）。
- 数据源：主 App 与 Widget 共用的 App Group `group.io.legado.app` 数据库；`AppGroup.recentReading()` 只读查询最近有进度书籍，`coverURL(forBook:)` 取封面。两入口只解析路径并设置 `Configuration.readonly = true`，不会创建缺失的数据库/父目录，不迁移或建表；主 App 保持连接时也可读取已提交 WAL（`Widget/LegadoWidget.swift:33-37`；`Sources/LegadoCore/Data/AppGroup.swift:34-39`、`:153-157`、`:176-212`）。
- 主 App 打开共享库前调用可抛错的 `AppGroup.migrateLegacyDatabase`：已有零字节或无业务 schema 目标仍会恢复旧库，合法 `books(bookUrl,name,…)` 目标保留。其他用户表存在却缺少合法 `books` 时抛错阻止启动继续，避免以空书架掩盖不一致。迁移使用含 WAL 的一致快照，验证后安装，旧库始终保留，失败向启动调用方传播（`Sources/LegadoCore/Data/AppGroup.swift:50-101`、`:105-150`）。
- 封面用 URLSession 拉取并带内存缓存，失败为 nil（`Widget/LegadoWidget.swift:50-61`）。
- 深链：优先 `legado://read?url=<bookUrl>`，否则 `legado://bookshelf`（`Widget/LegadoWidget.swift:70-77`）。URL 由 Core `AppLink.readBook` 用 `URLComponents`/`URLQueryItem` 生成（`Sources/LegadoCore/AppLink.swift:12-20`），`&`/`=` 等保留字符会正确转义，含查询参数的书籍 URL 不再被截断；App 端 `AppRouter` 用同一 `AppLink.queryValue` 解析（`App/AppRouter.swift:150-153`）。
- 刷新：主 App 打开书后、阅读器进章/存进度时 `WidgetCenter.reloadAllTimelines()`（`App/AppRouter.swift:72`；`App/Views/Reader/ReaderContainerView.swift:338`、`:666`）。

## 2. Share 扩展

- 激活规则仅“文本 + 最多 1 个网页 URL”（`Share/Info.plist:25-34`）。
- `processInput` 先取 URL，再退纯文本（`Share/ShareViewController.swift:19-41`）。
- `forward` 启发式分流（`Share/ShareViewController.swift:44-69`、`:100-108`）：
  - 结构化导入内容 → 原子写入 App Group `ShareInbox/share-<ms>-<uuid>.txt` 独立任务文件，再打开 `legado://import`；
  - http(s) URL → `legado://addToBookshelf?url=`；
  - 普通文本 → `legado://search?q=`。
- 扩展直接编译 Core 的同一份 Foundation 收件箱源文件，不链接整套 Core，也不复制文件保存实现（`project.yml:112-117`；`Share/ShareViewController.swift:114-117`）。`enqueue(text:in:now:) throws -> URL` 接受可选容器 URL：容器缺失、目录创建或写入失败均抛错；成功返回前完成原子写入（`Sources/LegadoCore/Data/ShareImportInbox.swift:28-34`）。
- 扩展入队失败会展示错误，关闭时 `cancelRequest(withError:)`；失败分支不会调用 `completeRequest` 或继续唤起导入深链。唤起主 App 失败同样展示错误，已保存的任务仍留待主 App 处理（`Share/ShareViewController.swift:55-61`、`:81-90`、`:120-143`）。
- `ShareInboxConsumer(importService:).consume(in:) -> Report` 在 Core 完成扫描、解析、提交和清理；同一规范化容器路径在进程内实行 single-flight，不同消费者实例也共享门控，重叠调用返回 `isBusy = true`（`Sources/LegadoCore/Data/ShareInboxConsumer.swift:23-39`、`:69-78`）。单个文件中的数据整批提交；文件之间独立处理，某文件失败不阻止其他文件（`:49-64`；`Sources/LegadoCore/WebBook/ImportService.swift:90-107`）。正式消费者与兼容读取 API 共用 `ShareImportInbox.taskURLs(in:)` 的 `.txt` 筛选和排序逻辑，避免扫描口径分叉（`Sources/LegadoCore/Data/ShareImportInbox.swift:39-50`、`:74-100`）。
- 内容与专用 `share_import_receipts` 收据在同一 SQLite 事务内写入；收据键由任务路径和内容的 SHA-256 生成，缓存清理不会影响它。提交/读取失败保留文件；任务删除失败保留收据，重试仅清理已提交任务，不重复插入无 `id` 规则。任务删除成功后才清理收据，收据清理失败只留下无害记录。事务内还检查任务文件是否存在，防止文件/收据清理完成后旧快照重复入库（`Sources/LegadoCore/WebBook/ImportService.swift:36-49`、`:95-117`；`Sources/LegadoCore/Data/ShareInboxConsumer.swift:51-63`）。
- `Report.imported` 是本次实际提交条数，`processed` 是成功清理的任务数，`failures` 包含任务 URL 与错误，`isEmpty` 表示无处理结果；删除失败时 `imported` 可大于 0，随后只做清理的重试返回 `imported = 0`（`Sources/LegadoCore/Data/ShareInboxConsumer.swift:5-18`、`:51-63`）。
- 旧固定文件 `legado-share-import.txt` 在消费前先原子移动为独立任务；崩溃或导入失败后仍可扫描重试，后续相同文本的新投递拥有新任务身份。旧 `pendingItems` 读取 API 保留；正式消费者使用会报告目录/文件读取错误的入口（`Sources/LegadoCore/Data/ShareImportInbox.swift:39-54`、`:62-92`）。
- 主 App 前台激活时调用异步 `container.importShareFile()`，后台执行 Core 消费，结果写入 `router.importMessage`；App 层只负责调度和展示（`App/LegadoApp.swift:41-48`；`App/DI/Container.swift:467-481`）。
- 订阅应用复用 `RuleSubscriptionService(importService:).apply(text:type:) -> (applied: Int, error: String?)`，类型为 0 书源、1 RSS、2 正文替换、3 TXT 目录；解析/保存/提交失败返回 0 和错误，不写订阅元数据。普通导入继续兼容单对象/数组及书源、RSS 的宽松解析（`Sources/LegadoCore/WebBook/RuleSubscriptionService.swift:3-23`；`Sources/LegadoCore/WebBook/ImportService.swift:27-29`、`:57-86`、`:131-136`）。

## 3. 当前状态与限制

- Share 只支持文本/单 URL；投递和旧通道兼容范围见 `Share/ShareViewController.swift:19-41`、`Sources/LegadoCore/Data/ShareImportInbox.swift:28-34`、`:62-74`。
- Core 测试覆盖六类导入的真实 SQLite `query_only` 拒写与触发器回滚，以及双消费者、无 `id` 规则、缓存清理、删除失败、收据失败、旧文件、读取失败生命周期；R3 定向回归为 40 tests / 4 suites，全量 Core 为 753 tests / 129 suites（`Tests/LegadoCoreTests/ImportServiceFailureTests.swift:7-54`；`Tests/LegadoCoreTests/ShareInboxConsumerTests.swift:7`；`Tests/LegadoCoreTests/RuleSubscriptionServiceTests.swift:9-65`）。
- Share 扩展共用的入队实现有自动化失败测试，UIKit 错误弹窗与系统分享面板仍需模拟器/真机验证（`Tests/LegadoCoreTests/ShareImportInboxTests.swift:72-89`；`Share/ShareViewController.swift:128-133`）。
- 仅自定义 URL scheme，无 Universal Link/Associated Domains。
- Widget 只读连接的 busy timeout 为 1 秒；锁超时、缺表等读取失败会表现为空态。启动迁移的空 WAL 恢复分支只用于主 App 的既有目标检查，Widget 不会退回可写连接（`Sources/LegadoCore/Data/AppGroup.swift:109-117`、`:153-157`、`:176-187`）。
- 数据库迁移回归用真实 SQLite/WAL，覆盖 Widget 先读、已有空目标兼容、合法目标保护、必需字段、不一致目标及安装失败重试；失败保留旧库主文件与已提交 WAL（`Tests/LegadoCoreTests/AppGroupTests.swift:15-255`）。
- App Group 真机需开发者账号启用，模拟器任意 ID 可用（`Sources/LegadoCore/Data/AppGroup.swift:19-20`）。

## 4. 关键锚点

- `Widget/LegadoWidget.swift:33` — Widget 读共享库最近阅读
- `Widget/LegadoWidget.swift:70` — Widget `legado://read` 深链（`AppLink` 生成）
- `Sources/LegadoCore/AppLink.swift:12` — 深链 URLComponents 编解码
- `Tests/LegadoCoreTests/AppLinkTests.swift:5` — 含 `&`/`=`/空格 bookUrl 往返
- `Sources/LegadoCore/Data/AppGroup.swift:50` — 启动迁移失败抛错
- `Sources/LegadoCore/Data/AppGroup.swift:58` — 旧库含 WAL 快照与完整安装
- `Sources/LegadoCore/Data/AppGroup.swift:106` — 已有空目标修复、不一致目标拒绝
- `Sources/LegadoCore/Data/AppGroup.swift:176` — Widget 只读查询，不创建缺失数据库
- `Share/ShareViewController.swift:44` — 分享内容启发式分流
- `Share/ShareViewController.swift:114` — 可靠入队，错误展示后取消扩展请求
- `Sources/LegadoCore/Data/ShareImportInbox.swift:28` — 可抛错 enqueue
- `Sources/LegadoCore/Data/ShareImportInbox.swift:64` — 旧固定文件认领
- `Sources/LegadoCore/Data/ShareImportInbox.swift:94` — 任务文件统一枚举与排序
- `Sources/LegadoCore/Data/ShareInboxConsumer.swift:32` — single-flight 消费与 Report
- `Sources/LegadoCore/WebBook/ImportService.swift:95` — 内容与专用收据同事务
- `Sources/LegadoCore/WebBook/RuleSubscriptionService.swift:13` — 可测订阅应用
- `App/LegadoApp.swift:47` — 前台激活消费 Share 文件
- `App/DI/Container.swift:467` — `importShareFile` 后台调度 Core 消费
- `project.yml:117` — Share target 共享 Foundation 入队源文件
- `project.yml:52` — 注册 `legado` URL scheme
