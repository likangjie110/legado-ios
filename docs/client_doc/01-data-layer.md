# 01 数据层（GRDB / Records / Repositories）

> 状态：已核实（2026-10-31，基于当前工作区源码与 R3 定向回归）
> 来源：`Sources/LegadoCore/Data/`、`Sources/LegadoCore/Resources/schema-v1.sql`；`Tests/LegadoCoreTests/MigrationTests.swift` 等
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

纯 Swift 数据层：Records 映射 Android Room 实体，Repositories 封装 GRDB 读写，Database/Migrations 管理连接与 schema，AppGroup 负责主 App 与 Widget 共享库。只依赖 GRDB、Foundation、CryptoKit，不依赖 UIKit/SwiftUI；上层 App、Widget、Backup、Reader、WebBook 均依赖该层。

## 2. Schema 与迁移

- `schema-v1.sql` 声明由 Android Room v89 生成（`Sources/LegadoCore/Resources/schema-v1.sql:1-2`）；迁移链到 v4，新增 Share 导入收据（`Sources/LegadoCore/Data/Migrations.swift:35`）。
- 规模：21 张业务表、1 张内部收据表、1 个视图、13 个具名索引；收据与导入记录同事务提交，独立于用户缓存清理（`Sources/LegadoCore/Resources/schema-v1.sql:6`、`Sources/LegadoCore/Data/Migrations.swift:35`）。
- 关键主键：`books.bookUrl`、`book_sources.bookSourceUrl`、`chapters(url, bookUrl)`、`searchBooks.bookUrl`、`rssArticles(origin, link, sort)`、`rssStars(origin, link)`、`readRecord(deviceId, bookName)`（`schema-v1.sql:6`、`:9`、`:11`、`:16`、`:27`、`:30`、`:32`）。
- 外键：`chapters.bookUrl → books.bookUrl ON DELETE CASCADE`；`searchBooks.origin → book_sources.bookSourceUrl ON DELETE CASCADE`（`schema-v1.sql:11`、`:16`）。`bookmarks` 与全部 `rss*` 表无外键。
- 索引：`books(name, author)`、`chapters(bookUrl, index)`、`searchBooks(bookUrl)` 等唯一索引（`schema-v1.sql:7`、`:13`、`:17`）。
- 特殊列：`books.type` 为路由语义 0 文本/1 音频/2 图片/3 视频，兼容旧值 4（`Sources/LegadoCore/Data/Records/Book.swift:20`、`:119-131`）；`books.group` 为分组位掩码（`Book.swift:22`；`BookshelfSorter.swift:16-19`）；`variable`、`readConfig` 存 JSON 字符串（`Book.swift:38-41`）。
- 书源 `header` 与 `rule*` 均为 JSON 文本（`Sources/LegadoCore/Data/Records/BookSource.swift:18-46`）；视图 `book_sources_part` 用计算列 `hasLoginUrl/hasExploreUrl` 提供轻量列表（`schema-v1.sql:40-43`）。
- 迁移：v1 执行 bundle SQL，v2/v3 补列，v4 新增 `share_import_receipts`；所有构建均关闭自动清库，失败向调用方抛错（`Sources/LegadoCore/Data/Migrations.swift:10`、`:12`、`:35`）。历史夹具独立于现行 schema，升级前断言待迁移列不存在，升级后验证书籍、书源和书签保留（`Tests/LegadoCoreTests/MigrationTests.swift:91`、`Tests/Fixtures/legacy-v1.sql:1`）。

## 3. 连接与共享容器

- `Database.open` 创建 `DatabaseQueue`，启用外键，以 `inDatabase` 设置 WAL 与 `busy_timeout=5000`（`Sources/LegadoCore/Data/Database.swift:15-24`）；`inMemory` 供测试（`:27-32`）；`init` 统一执行迁移（`:34-37`）。
- 单个 `DatabaseQueue`（非 `DatabasePool`），读写均经 `read/write` 串行化，无读写分离；`saveChapters` 在单次 `write` 内批量写入（`Sources/LegadoCore/Data/Repositories/BookRepository.swift:93-99`）。`AppDatabase` 标记 `@unchecked Sendable`（`Database.swift:9`）。
- `AppGroup.sharedDatabaseURL` 优先 App Group 容器，回退 Application Support；主 App 可创建父目录，Widget 使用只解析位置的私有入口（`Sources/LegadoCore/Data/AppGroup.swift:28-45`）。
- 启动打开数据库前调用 `try AppGroup.migrateLegacyDatabase(fileManager:)`；可测核心 `migrateDatabase(from:to:fileManager:)` 同样为 `throws`。无 App Group、无旧库或源目标相同则不迁移；目录、SQLite、快照及安装失败都向启动调用方抛错，不能吞错后继续建空库（`Sources/LegadoCore/Data/AppGroup.swift:50-71`、`:78-101`；`App/DI/Container.swift:94`）。
- 已有目标不凭文件存在跳过：只有合法 `books` 表且含 `bookUrl`/`name` 字段才视为已初始化，即使表为空也不覆盖。零字节、无业务 schema 的 SQLite 和空 `grdb_migrations` 目标允许修复；其他用户对象缺少合法 `books`、有迁移记录却无业务表、损坏或不可读取的目标会抛错，保留文件。旧库同样检查必需字段并执行 `quick_check`，兼容旧版其余列尚未补全的书表（`Sources/LegadoCore/Data/AppGroup.swift:105-150`）。
- 迁移读取旧库已提交 WAL，经 SQLite backup 写入目标同目录的临时数据库，再切为 DELETE journal、验证快照、关闭连接后安装。安装前重新检查目标；仅空目标清理旧 sidecar，已存在目标用 `replaceItemAt`，缺失目标移动完整快照。旧库主文件及 WAL 不逐个搬移，成功后仍保留为备份；失败只清理临时快照，可再次重试（`Sources/LegadoCore/Data/AppGroup.swift:56-101`）。启动迁移应先于任何共享库写连接，同进程调用由锁串行化（`:25`、`:60-61`）。
- Widget 的 `recentReading(databaseURL:)` 和 `coverURL(forBook:databaseURL:)` 都使用 `Configuration.readonly = true`，不创建缺失数据库或父目录，不做 schema 迁移；缺表/无记录/读取失败返回空态或 nil，可读取主 App 尚未 checkpoint 的已提交 WAL（`Sources/LegadoCore/Data/AppGroup.swift:34-39`、`:153-157`、`:176-212`）。
- Share 收件箱的宽松读取入口与严格消费入口共用 `taskURLs(in:)`：统一筛选 `.txt` 任务、按文件名排序，并在目录不存在时返回空数组；严格入口仍把目录读取错误交给 `ShareInboxConsumer` 报告（`Sources/LegadoCore/Data/ShareImportInbox.swift:37-50`、`:74-100`）。

## 4. Records 分组

- **Book**：`Book` 与 `Chapter`；`start/end` 字节偏移支持大文件分段（`Sources/LegadoCore/Data/Records/Book.swift:135-153`）；`Book+ReadConfig` 把 `useReplaceRule` 存入 `readConfig` JSON（`Book+ReadConfig.swift:10-29`）。
- **BookSource**：`BookSource`、投影 `BookSourcePart`、`BookGroup`（`BookSource.swift:125-176`）；`groupId` 为位标志，内置组取负值（`:144`）。
- **Rss**：`RssSource`、`RssArticle`、`RssReadRecord`、`RssStar`；后三者为复合主键（`Rss.swift:5`、`:147`、`:199`、`:239`）。
- **Search**：`SearchBook`、`SearchKeyword`、`ReplaceRule`、`Bookmark`；自增主键回填见 `Search.swift:133-135`，`Bookmark.bookUrl` 为 v2 新列（`:139-143`）。
- **System**：`TxtTocRule`、`ReadRecord`、`HttpTTS`、`Cache`、`Cookie`、`RuleSub`、`DictRule`、`KeyboardAssist`、`Server`（`System.swift:5-230`）。

## 5. Repositories

7 个 Repository 均为持有 `DatabaseQueue` 的 struct：

| Repository | 职责 | 关键点 |
|---|---|---|
| `BookRepository` | 书架/章节 | `flowBooks(inGroup:)` 位掩码查询、`saveBook` upsert、删书依赖 FK 级联、`saveChapters` 单事务批量（`BookRepository.swift:15-105`） |
| `BookSourceRepository` | 书源/分组 | `flowAll/flowParts`、分组去重/重命名/清空/批量设置（`:15-139`） |
| `BookmarkRepository` | 书签 | 按 name+author 或优先 bookUrl 查询、`flowAllBookmarks`、按 bookUrl 手动删除（`BookmarkRepository.swift:13-72`） |
| `CacheRepository` | KV/Cookie | 带 deadline 的 KV；`get` 惰性判过期，`cleanupExpired` 批量删除（`CacheRepository.swift:14-44`） |
| `RssRepository` | RSS | 源、文章、已读、星标；`flowArticles/flowStars`（`RssRepository.swift:14-105`） |
| `SearchRepository` | 搜索 | 搜索结果、关键词、替换规则；`flowKeywords` 限 50 条（`SearchRepository.swift:15-95`） |
| `SystemRepository` | 系统设置 | TTS、TXT 目录规则、阅读记录、规则订阅、词典、键盘辅助、Server（`SystemRepository.swift:15-149`） |

- 响应式：`DatabaseQueue.stream` 包装 `ValueObservation.tracking`，先推初值后推变更，错误时 finish，取消时 cancel（`Database.swift:42-52`）；测试仅验证初值（`BookRepositoryTests.swift:94-99`）。
- `PersistableSupport` 为 `MutablePersistableRecord` 提供非 mutating 的 `grdbInsert/grdbUpsert/grdbSave`，内部拷贝记录，便于在 Repository 的 `let` 参数上调用（`PersistableSupport.swift:6-20`）。

## 6. 跨模块依赖

- 数据层只依赖 GRDB/Foundation/CryptoKit（`Package.swift:19`、`:28`），不反向依赖业务模块。
- 使用方：`AppContainer` 创建 `AppDatabase` 与全部 Repository（`App/DI/Container.swift:87-118`）；Widget 仅用 `AppGroup` 只读查询（`Widget/LegadoWidget.swift:33-35`）；`BackupManager` / `AndroidBackupImporter` 直接使用 `AppDatabase` 与 Repository；`ProgressSync` 写 `BookRepository`（`ProgressSync.swift:68`）；`ReadRecordTracker` 写 `SystemRepository`；WebBook 的 `DefaultData` / `ImportService` / `BookSourceImporter` 依赖书源、RSS、搜索、系统 Repository。
- App 视图直接使用排序器与 `ColorHex`（`App/Views/BookshelfView.swift:37`；`App/Theme/AppTheme.swift:46`）。

## 7. 当前状态与限制

- Data 目录与 schema 中 grep 无 TODO/FIXME。
- 仅 `DatabaseQueue`，无 `DatabasePool`；单进程读写串行，无并发读。
- Widget 只读连接使用 1 秒 busy timeout，锁超时或其他读取失败仍表现为空态。启动迁移检查既有目标时若只读打开空 WAL 库返回 `SQLITE_CANTOPEN`，允许 SQLite 通过可写连接恢复 WAL 状态后检查 schema；此恢复不用于 Widget（`Sources/LegadoCore/Data/AppGroup.swift:109-117`、`:153-157`、`:176-187`）。
- `bookmarks` 无 FK，删除靠手动 `deleteBookmarks`；注释称“级联”，实为应用层清理（`BookmarkRepository.swift:65-72`）。
- `rss*` 无 FK，`deleteSource` 只删源，文章/已读/星标可能成为孤儿（`RssRepository.swift:39-43`；`schema-v1.sql:23-30`）。
- 负值内置分组无法用位掩码 SQL 表达，`flowBooks(inGroup:)` 只支持正分组，内置组过滤在内存完成（`BookRepository.swift:22-29`；`BookshelfSorter.swift:25-42`）。
- 新库 schema 已含 `coverRule`，v3 迁移对新库为 no-op；v1 的 `bookmarks` 不含 `bookUrl`，v2 才补（`schema-v1.sql:9`、`:25`；`Migrations.swift:23-35`）。
- `LocalPassword` 为无盐 SHA-256 存 UserDefaults，注释自称 v1（`LocalPassword.swift:41-44`）。
- 注释与代码轻微不一致：`BookshelfSorterTests.swift:119` 称“`\u{FFFF}` 垫底”，实现是空作者分支排序（`BookshelfSorter.swift:68-79`）。

## 8. 测试覆盖

- `MigrationTests.swift:6-130`：21 表、视图、≥10 索引、chapters 外键级联、迁移幂等、v2 `bookUrl`、v1 旧库升级（数据保留 + v2/v3 补列）。
- `BookRepositoryTests.swift:14-99`：upsert 往返、章节批量、复合键 REPLACE、删书级联、位掩码、flow 初值。
- `SourceRepositoryTests.swift:14-55`：书源存取、Part 视图计算列、分组 CRUD。
- `CacheRepositoryTests.swift:15-47`：TTL、过期清理、Cookie。
- `BookSourceGroupTests.swift:18-53`：分组去重、重命名/清空、批量设置。
- `AppGroupTests.swift:15-331`：真实 SQLite/WAL 快照；Widget 先读不建库；四种已有空目标修复；有效目标不覆盖；异常目标/旧库必需字段拒绝；旧版字段兼容；关闭 WAL 库迁移；目录与安装失败保留主文件/WAL并可重试；Widget 最近阅读与封面空态。
- `BookshelfSorterTests.swift:26-122`、`BookSourceSorterTests.swift:22-73`：6/7 种排序。
- `ColorHexTests.swift:8-50`、`LocalPasswordTests.swift:13-54`。
- 集成：`ProgressSyncTests`、`ReadRecordTrackerTests`、`DefaultDataImportTests`、`ImportServiceTests`、`BackupManagerIgnoreTests`、`P3AndP4Tests`、`P4P5Tests`、`P5RemainderTests`、`BookSourceImportTests`。

## 9. 关键锚点

- `Sources/LegadoCore/Resources/schema-v1.sql:6` — books 主键与 type/group/variable/readConfig
- `schema-v1.sql:11` — chapters 复合主键与外键 CASCADE
- `schema-v1.sql:16` — searchBooks 外键与唯一索引
- `schema-v1.sql:40` — `book_sources_part` 视图
- `schema-v1.sql:27` — rssArticles 复合主键
- `Sources/LegadoCore/Data/Database.swift:15` — `open` 创建 DatabaseQueue
- `Database.swift:20` — WAL 与 busy_timeout
- `Database.swift:42` — ValueObservation → AsyncStream
- `Sources/LegadoCore/Data/Migrations.swift:12` — 非破坏性增量迁移
- `Migrations.swift:23` — v2 补 `bookmarks.bookUrl`
- `Sources/LegadoCore/Data/AppGroup.swift:28` — 共享数据库 URL 与回退
- `AppGroup.swift:50` — 可抛错的启动迁移
- `AppGroup.swift:58` — 旧库含 WAL 快照与原子安装
- `AppGroup.swift:106` — 空目标修复与合法 books 判定
- `AppGroup.swift:176` — Widget 只读 `recentReading`
- `Sources/LegadoCore/Data/ShareImportInbox.swift:94` — 共享任务文件枚举与排序
- `Sources/LegadoCore/Data/Records/Book.swift:119` — type 路由语义
- `Sources/LegadoCore/Data/Records/BookSource.swift:125` — `BookSourcePart` 投影
- `Sources/LegadoCore/Data/Records/Search.swift:139` — Bookmark 与 v2 `bookUrl`
- `BookRepository.swift:22` — 分组位掩码查询
- `BookRepository.swift:93` — 章节批量单事务
- `BookSourceRepository.swift:85` — 分组重命名
- `CacheRepository.swift:37` — 过期缓存清理
- `PersistableSupport.swift:6` — 非 mutating 持久化包装
- `BookshelfSorter.swift:25` — 内置/自定义分组过滤
- `LocalPassword.swift:41` — SHA256 摘要
- `App/DI/Container.swift:87` — App Group 迁移与容器装配
- `Widget/LegadoWidget.swift:34` — Widget 读取共享库
- `Tests/LegadoCoreTests/MigrationTests.swift:14` — schema 断言
