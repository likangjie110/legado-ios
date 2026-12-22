# 09 备份、同步与导出（Backup）

> 状态：已核实（2026-12-22，基于当前工作区源码与恢复/WebDAV 回归）
> 来源：`Sources/LegadoCore/Backup/`（12 文件、约 1019 行）；`Tests/LegadoCoreTests/P4P5Tests.swift`、`P5RemainderTests.swift` 等
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

数据库 JSON 全量备份/恢复、Android zip 迁移、WebDAV 上传与调度、章节/音频下载、TXT/EPUB/书签导出、导出命名、阅读进度同步。不依赖 UIKit，仅通过 `AppDatabase`/Repository/`HttpClient`/`WebBook` 工作。

## 2. JSON 备份与恢复

- `BackupManager.export` 读取 books/chapters/bookSources/bookGroups 四表，输出 `{version:1, exportedAt: 秒, ...}` 的 pretty+sorted JSON（`Sources/LegadoCore/Backup/BackupManager.swift:9-28`）。
- 恢复端 `Decodable` 只要求四数组存在，完全忽略 `version/exportedAt`，不校验版本（`BackupManager.swift:43-50`）。
- 写库顺序 groups → sources → books → chapters；前三者 `grdbUpsert`，章节 `grdbInsert(.replace)`（`BackupManager.swift:52-71`）。
- `RestoreCategory` 可跳过类别，返回导入书籍数，忽略 books 时为 0（`BackupManager.swift:32-34`、`:73`）。策略是“主键幂等覆盖”，无 schema 迁移/版本拒绝。
- `BookshelfJSON` 面向书架：`currentVersion=1`、毫秒 `exportedAt`；decode 支持完整 Payload 或裸 `[Book]`，`version > 1` 抛 `unsupportedVersion`（`BookshelfJSON.swift:5`、`:47-60`）；merge 以 `bookUrl` 为键、导入覆盖、保持旧后新顺序（`:63-76`）。

## 3. Android 备份兼容

- `importZip` 分两阶段（`Sources/LegadoCore/Backup/AndroidBackupImporter.swift:24-71`）：
  1. 逐文件按 `lastPathComponent` 匹配并解密/解析到内存计划（`:31-43`、`:85-137`）；任一已识别文件不可读、无法解密或 JSON 非法直接抛 `BackupError`，不写库。
  2. 全部记录在**单个 `dbQueue.write` 事务**提交（`:45-61`）；任一写入失败整体回滚。
  匹配文件：`bookSource(s).json`、`bookshelf/book/books.json`、`bookGroup(s).json`、`txtTocRule.json`、`httpTTS.json`、`replaceRule.json`、`searchHistory/search_keywords.json`；目录层级不影响匹配。
- `decryptOrPlain`：UTF-8 且去空白后以 `[` 开头视为明文，否则 AES 解密并要求解密结果同样以 `[` 开头，失败返回 nil（`:139-150`）；错误带文件名与原因（`LocalizedError`，`:170-183`）。
- 书源保留字段兼容映射，但顶层必须是数组，解析条数必须等于原成员数且 URL 非空白；任一无效成员使整次恢复失败，不提交其他文件（`Sources/LegadoCore/Backup/AndroidBackupImporter.swift:152`；`Tests/LegadoCoreTests/AndroidBackupImporterTests.swift:8`）。
- `Book` 等模型无 `CodingKeys`，字段名与 Android JSON 同名直映。
- AES：密钥 = `MD5(密码或空)` 十六进制前 16 字符的 ASCII 字节，AES/ECB/PKCS7，CommonCrypto（`AndroidBackupAES.swift:10-14`、`:21-38`）。
- 无备份版本校验；`skippedFiles` 字段保留但当前不写入（严格模式直接抛错）。

## 4. WebDAV

- `WebDavClient` 方法集：`PROPFIND Depth:1`（接受 207/200）、`PUT`、`GET`、`MKCOL`（405 视为已存在）、`DELETE`，其余按 2xx 判定；每个请求注入 Basic Auth（`WebDavClient.swift:45-83`、`:116-122`）。
- 传输安全：默认 `HttpClient(tlsPolicy: .standard)`（系统证书校验，不复用书源 trustAll）；默认拒绝 `http://`，仅 `WebDavConfig.allowInsecureHTTP == true` 时放行（`WebDavClient.swift:28-42`、`:85-111`）；App 设置页提供显式开关（`App/Views/ToolViews.swift:253`）。
- 列目录通过 `rawUpload(method: "PROPFIND")` 设置真实请求方法，保留 `Depth: 1` 与 Basic Auth（`Sources/LegadoCore/Backup/WebDavClient.swift:47`）；Fuzi 解析 multistatus，无重试、ETag、MOVE。
- multistatus 文档通过 `MarkupDocumentParser` 保持 UTF-8 缓冲生命周期，Release 不再因临时指针失效返回 parse 错误（`Sources/LegadoCore/Backup/WebDavClient.swift:129`；`Sources/LegadoCore/Engine/MarkupDocumentParser.swift:15`；`Tests/LegadoCoreTests/MarkupParsingTests.swift:15`）。
- `WebDavBackupScheduler` 持久化启用、间隔、保留数与 lastRun，首次立即执行（`WebDavBackupScheduler.swift:28`、`:46`）；清理仅接受 `legado-<数字>.json`，去重后按时间戳保留最新 N 份，进度及无关文件不参与计数或删除（`Sources/LegadoCore/Backup/WebDavBackupScheduler.swift:62`）。
- App 执行器每 60s 检查，导出后 `MKCOL /legado-backup/`、`PUT legado-<ms>.json`，再 `PUT legado-progress.json`，LIST 后按策略 DELETE，失败静默（`App/WebDavAutoBackup.swift:22-68`）。

## 5. 下载与导出

- `ChapterDownloader` 逐章顺序执行：进度回调 → `contentStore.exists` 跳过 → `WebBook.getContentAwait` 取正文 → 保存（`ChapterDownloader.swift:14-33`）。
- `AudioBookDownloader` 用 `HttpClient.rawData` 下载到 `Documents/audio/<safeName>/<index>.mp3`，非空文件视为已下载，单章失败跳过；`safeName` 防目录越界（`AudioBookDownloader.swift:45-83`）。
- `BookExporter` TXT：书名/作者/简介头、章节按 index 排序、空正文跳过、可选替换规则与章节名（`BookExporter.swift:20-49`）；EPUB 用 ZIPFoundation 生成 mimetype（首项不压缩）、container.xml、`OEBPS/Text/chapter-N.xhtml`、content.opf（`:54-114`），XML 转义（`:174-180`）。
- `BookmarkExporter` 输出 Codable JSON 或按书名分组、章节/时间排序的 Markdown（`BookmarkExporter.swift:7-25`）。
- `ExportFileName` 用 JavaScriptCore 求值 `name/author/epubIndex`，空/异常/`undefined`/`null`/非法字符回退安全书名，再拼扩展名（`ExportFileName.swift:19-41`）。

## 6. 进度同步

- `ProgressEntry` 含 `bookUrl/name/durChapterIndex/durChapterTitle/durChapterPos/lastReadMs`；entries 过滤空 `bookUrl`，`lastReadMs = max(durChapterTime, 0)`（真实阅读时间；不用查更/最新章节时间冒充）（`ProgressSync.swift:6-47`）。
- merge 按 `bookUrl` 聚合，`lastReadMs` 大者胜，时间相同保留本地，输出按 URL 排序（`ProgressSync.swift:51-64`）；apply 更新已存在书籍的 `durChapterIndex/durChapterTitle/durChapterPos` 与 `durChapterTime`（取条目时间），未命中跳过（`:68-79`）。
- 阅读器 `saveProgress` 每次落库都写入 `durChapterTime = now(ms)`（`App/Views/Reader/ReaderContainerView.swift:697-712`）。
- 自动备份上传该文件；WebDAV 页面“同步阅读进度”执行 GET → merge → apply（`App/Views/ToolViews.swift:367-380`）。

## 7. 依赖

- Backup → GRDB/`AppDatabase`/Records、ZIPFoundation、Fuzi、CommonCrypto/CryptoKit、JavaScriptCore。
- Android 导入 → Data 的 Book/Source/System/Search Repository、`WebBook.BookSourceImporter`。
- 下载 → `WebBook.getContentAwait`、`Parsers.ChapterContentStore`；导出 → `Parsers.ContentProcessor`；WebDAV → `Http.HttpClient`。

## 8. 当前状态与限制

- `BackupManager.swift:4` 注释仍写“Android AES zip 兼容留待后续”，实际 importer 已实现——陈旧注释。
- JSON 导入无版本校验且四数组必填；Android 导入无版本/字段迁移，已识别文件解析失败会整体失败（不部分导入），`skippedFiles` 不再使用。
- WebDAV 无重试/冲突处理；进度文件及其他非备份文件始终保留（`Sources/LegadoCore/Backup/WebDavBackupScheduler.swift:63`）。
- WebDAV 默认标准 TLS 且拒绝明文 HTTP；开启明文需用户显式开关，Basic 凭证仍会以明文传输（已在设置页警示）。
- 自动备份：进程内 60s 轮询只在 App 活跃时执行；系统后台由 `BGAppRefreshTask`（identifier `io.legado.app.autobackup`，`UIBackgroundModes` 含 `fetch`）尽力唤醒执行同一批任务（`App/BackgroundTasksCoordinator.swift`、`project.yml`）。后台唤醒时机由系统决定，仍不保证准点。

## 9. 测试覆盖

- `P4P5Tests.swift:125`：BackupManager 往返；`:180`：WebDavClient（multistatus/PUT BasicAuth/非 207）；`:261`：ChapterDownloader（下载/跳过）。R3 定向回归同时覆盖迁移、WAL 快照、Widget 只读、收件箱消费与失败重试，共 40 tests / 4 suites 通过（`Tests/LegadoCoreTests/AppGroupTests.swift:1`、`MigrationTests.swift:1`、`ShareInboxConsumerTests.swift:1`、`ShareImportInboxTests.swift:1`）。
- `BackupManagerIgnoreTests` 4 例（类别忽略/默认兼容/幂等）；`BookshelfJSONTests` 5 例；`WebDavBackupSchedulerTests` 9 例。
- `P5RemainderTests:8`：AES；`:38`：Android 导入（明文+加密、错密码整体失败）；`AndroidBackupImportTransactionTests`：多文件导入/非法文件整体回滚/未知文件忽略。
- `BookExporterTests` TXT/EPUB/Bookmark；`ExportFileNameTests` 15 例；`ProgressSyncTests` 11 例（真实阅读时间/平局/多设备冲突）；`WebDavSecurityTests`（http 默认拒绝/显式放行/标准 TLS）；`AudioBookDownloaderTests` 2 例。
- UI 测试：`testBackupExportMessage:447`、`testWebDavSettingsStructure:457`、`testWebDavInsecureHTTPRejected`（http 地址在发请求前被拒绝，含明文开关存在性）。
- 缺口：`WebDavAutoBackup` 执行器、损坏 zip/多版本 Android 备份无直接测试；真实 WebDAV 服务与签名设备链路仍需发布前验证。
- `BackupRestoreFailureTests.swift`：3 例（损坏 JSON、缺必需字段、空 payload —— 解析失败发生在写事务前，既有数据不变）。

## 10. 关键锚点

- `Sources/LegadoCore/Backup/BackupManager.swift:9` — 四表 JSON 导出
- `BackupManager.swift:43` — 忽略类别导入/upsert
- `Sources/LegadoCore/Backup/BookshelfJSON.swift:47` — 版本与裸数组解码
- `BookshelfJSON.swift:63` — `bookUrl` 合并
- `Sources/LegadoCore/Backup/AndroidBackupImporter.swift:24` — zip 导入入口（两阶段）
- `AndroidBackupImporter.swift:31` — 解析校验阶段
- `AndroidBackupImporter.swift:45` — 单事务提交
- `AndroidBackupImporter.swift:139` — 明文/AES 判定
- `Sources/LegadoCore/Backup/AndroidBackupAES.swift:10` — MD5 密钥派生
- `AndroidBackupAES.swift:21` — AES-ECB/PKCS7 解密
- `Sources/LegadoCore/Backup/WebDavClient.swift:37` — 默认标准 TLS
- `WebDavClient.swift:95` — `validateBaseURL`（https/http 策略）
- `WebDavClient.swift:45` — PROPFIND 列目录
- `WebDavClient.swift:116` — Basic Auth 头
- `WebDavClient.swift:125` — multistatus 解析
- `Sources/LegadoCore/Backup/ProgressSync.swift:35` — 进度条目（durChapterTime）
- `ProgressSync.swift:69` — 合并后回写（含 durChapterTime）
- `Sources/LegadoCore/Backup/WebDavBackupScheduler.swift:46` — `shouldRun`
- `WebDavBackupScheduler.swift:62` — 保留策略
- `Sources/LegadoCore/Backup/ChapterDownloader.swift:14` — 全章下载
- `Sources/LegadoCore/Backup/AudioBookDownloader.swift:45` — 音频逐章下载
- `Sources/LegadoCore/Backup/BookExporter.swift:20` — TXT 导出
- `BookExporter.swift:54` — EPUB 导出
- `Sources/LegadoCore/Backup/BookmarkExporter.swift:12` — Markdown 导出
- `Sources/LegadoCore/Backup/ExportFileName.swift:19` — JS 文件名求值
- `Sources/LegadoCore/Backup/ProgressSync.swift:35` — 进度条目生成
- `App/WebDavAutoBackup.swift:22` — 60s 自动备份循环
