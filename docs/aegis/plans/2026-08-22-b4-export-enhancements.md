# Batch B · B4：导出增强

## Goal

增强书籍导出能力（Android `ExportBookService`）。分为三个切片：
- **B4-1 导出到 WebDAV（✅ 已实施）**：导出全部书籍到本机或上传到 WebDAV `/legado-export/`。
- **B4-2 自定义章节范围**：导出单本书时选择起止章节。
- **B4-3 文件名 JS**：用 JS 规则生成导出文件名（重；依赖 JS 引擎集成，后续）。

> 当前进度：B4-1 已上线；B4-2 / B4-3 待各自子切片。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/Backup/BookExporter.swift`（既有 `exportTxt`/`exportEpub` 已接受任意章节子集，范围过滤由上层做）；`Sources/LegadoCore/Backup/WebDavClient.swift`（既有 `put`/`mkdir`，B4-1 复用）。
- App：`App/Views/MyDataViews.swift`（`CacheSettingsView` 导出菜单 + `generateExports`/`exportAll`/`exportToWebDav`）。
- 配置：WebDAV 地址/账号/密码从 UserDefaults `webdav_url`/`webdav_user`/`webdav_pass` 读取（与 `WebDavAutoBackup` 一致）。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.5 数据/备份/导出「导出书籍：…到 WebDAV、图片导出」
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B4
- `Sources/LegadoCore/Backup/BookExporter.swift`、`WebDavClient.swift`

## Compatibility Boundary

- 不改 `BookExporter` 公开方法（保留 `exportTxt`/`exportEpub` 签名）；不改 `WebDavClient`。
- 本机导出行为不变（仍写 Documents；文件名/内容一致）；只新增 WebDAV 上传路径与菜单重组。
- 未配置 WebDAV 时点「到 WebDAV」给出提示，不影响本机导出。

## TDD Route

- Mode: off
- Decision: skipped
- Strict authority: not applicable
- Test posture: post-change regression（build + 既有缓存管理 UI 测试）
- Reason: B4-1 的 WebDAV 上传走网络（不可确定性单测）；`BookExporter`/`WebDavClient` 已有单测覆盖。按最小改动 + 回归处理。
- Verification: `xcodegen generate && xcodebuild build`；`xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testCacheSettings`。

## Scope Check

- **Fact**：`BookExporter` 已支持任意章节子集（上层传 `chapters`）；`WebDavClient.put/mkdir` 已存在且被 `WebDavAutoBackup` 使用。
- **Assumption**：WebDAV 上传目录固定为 `/legado-export/`（与自动备份 `/legado-backup/` 分开）。
- **Unknown**：B4-2 章节范围 UI 的交互形式、B4-3 文件名 JS 的作用范围（均留各自子切片）。
- **Decision**：code-change（B4-1）。

### Change Necessity
- User-visible need: Android 可把导出书籍上传 WebDAV，iOS 只能写本机。
- No-change option: 无。
- Why code change necessary: 需在导出 UI 接 WebDAV 上传。
- Minimum change boundary: `CacheSettingsView`（导出菜单 + 两个输出路径）+ 复用 `WebDavClient`。
- Decision: code-change

### Existence Check
- New surface: 无新类；复用 `WebDavClient`。
- Decision: reuse-existing

### Architecture Integrity Lens
- Invariant: 导出数据生成与输出分离（`generateExports` 统一，本机/WebDAV 复用，不复制逻辑）。
- Canonical owner: `BookExporter`（生成）+ `WebDavClient`（传输）。
- Verdict: pass

### Plan Pressure Test
- Owner/contract: 不改 Core；`WebDavClient` 复用。
- Verification: build + 既有 cache UI 测试。
- Result: proceed

## Tasks

### B4-1（已实施）导出到 WebDAV
- `CacheSettingsView` 导出菜单改为嵌套：`导出为 TXT/EPUB` → `到本机` / `到 WebDAV`。
- 抽 `generateExports(format) -> [(name, Data)]`（遍历书架、取本地/缓存正文、整本导出）。
- `exportAll`：写 Documents；`exportToWebDav`：读 `webdav_url`，`WebDavClient.mkdir("/legado-export/")` + `put(...)`，未配置给提示，失败给错误。

**Verification（已完成）**
```bash
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build   # SUCCEEDED
xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testCacheSettings     # passed
```

### B4-2（已实施）自定义章节范围
- `CacheSettingsView` 加「导出单本（自定义章节范围）」入口；新增 `BookRangeExportView` sheet：选书 → 起/止章节 Picker → TXT/EPUB → 写 Documents（文件名 `书名-第x-y章.格式`）。
- 复用 `BookExporter`（传章节子集），未改 Core。
- 验证：build；`testRangeExport`（`-uitest-seed-reader` 种子书 2 章，导出成功提示）。`testCacheSettings` 回归通过。

### B4-3（已实施）文件名 JS
- Core `Sources/LegadoCore/Backup/ExportFileName.swift`（`apply(js:name:author:epubIndex:suffix:)`）：js 空 → 默认 `书名.ext`（`/\:*?"<>|` 全替换 `-`，空书名兜底「未命名」）；js 非空 → JSContext 求值（bindings name/author/epubIndex，`ctx.exception`/`undefined`/`null`/非法字符均回退默认）。`ExportFileNameTests`（14 用例）。
- App：`book_export_file_name`（`@AppStorage`，`CacheSettingsView` + `ConfigSettingsView` 双入口）；`generateExports`（全部/WebDAV）与 `BookRangeExportView` 改用该 `apply`（默认文件名与旧行为一致，不含作者）。
- 验证：`swift test --filter ExportFileName`（14 全绿）、build SUCCEEDED、`testCacheSettings`+`testRangeExport` 回归通过。

## Risks / Rollback

- 每切片一次提交；B4-1 独立可回滚（只动 `CacheSettingsView`）。
- WebDAV 上传失败不会影响本机导出（两条路径独立）。

## Retirement / Self-Review

- 无旧路径退役；`exportAll` 被拆成 `generateExports`+`exportAll`（逻辑等价，本机导出行为一致）。
- `BookExporter`/`WebDavClient` 未改；B4-2/B4-3 未实现，不宣称完成。
