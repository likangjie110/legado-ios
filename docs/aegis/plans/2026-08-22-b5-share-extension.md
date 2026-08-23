# Batch B · B5：Share Extension（系统分享接收）

## Goal

新增系统分享接收扩展（Android `SharedReceiverActivity` 等价）：用户从 Safari / 其它 App 分享文本或 URL 到「Legado」，App 接收后自动识别（书源 JSON / RSS / 规则 / `legado://` / 普通文本）并导入或打开。

> **范围/前提声明（重要）**：需要新增一个 iOS app-extension target（`NSExtensionPointIdentifier: com.apple.share-services`）+ 新 entitlements（默认 App Group）+ 修改 `project.yml`（xcodegen target）。**真机分发/运行需 Apple Developer 证书签名**；模拟器可构建但系统分享面板在模拟器可用性有限。因此 B5 涉及**构建/分发形态与授权边界**，实现前需确认签名与分发决策。

## Architecture / Tech Stack

- 新 target：`LegadoShare`（`type: app-extension`，`NSExtensionPointIdentifier: com.apple.share-services`），`sources: Share/`，依赖 `LegadoCore`。
- Share 扩展主体：`Share/ShareViewController.swift`（`SLComposeServiceViewController` 子类，或 SwiftUI + 确认）接收 `NSExtensionItem` 的文本/URL，经 App Group 写共享容器/或直接打开 `legado://` URL 唤醒主 App。
- 主 App：`AppRouter` 已处理 `legado://` 深链（`import/read/bookshelf/...`），复用 `Container.importContent` 识别导入；Share 扩展把内容编码进 `legado://import?text=...` 深链打开主 App。
- `project.yml`：加 `LegadoShare` target + scheme 依赖。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 4. P2「系统分享接收（Share Extension，v4）」；`docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B5
- `project.yml`（既有 `LegadoWidget` app-extension 可作为 target 模板）
- `App/AppRouter.swift`（`legado://` 深链路由）

## Compatibility Boundary

- 不改既有 `legado://` 深链格式；复用 `AppRouter`/`Container.importContent`。
- 新增 target 不破坏既有 App/Widget 构建。
- 模拟器可构建；设备分发需签名证书（外部条件）。

## TDD Route / Requirement Ready Check

- Requirement source: gap-analysis 4。
- **Open blocker**：Apple 签名证书 + 分发决策（本机是否有开发者账号/证书）。无签名则无法上设备验证、无法 TestFlight。
- Decision: **needs-user-decision**（签名/分发）+ **needs-source**（分享内容类型清单与识别优先级）。

## 建议首切片（B5-1/B5-2 已实施）

- **B5-1（已实施）**：`project.yml` 新增 `LegadoShare` target（`com.apple.share-services`，activation rule 支持文本 + Web URL，App Group entitlement `group.io.legado.app`）；主 App 依赖 `LegadoShare embed: true`；scheme 构建目标含 `LegadoShare`。
- **B5-2（已实施）**：`Share/ShareViewController.swift`（UIViewController）读取 `NSExtensionItem` 的 URL / 纯文本 → 编码进 `legado://import?url=<percent-encoded>` 深链，`extensionContext.open` 唤起主 App。主 App `AppRouter` 已有 `import?url=` 处理（+ `container.importContent` 自动识别全类型），故无需改 AppRouter。
- **B5-3（已实施）**: 扩展内识别导入改为 **App Group 共享文件兜底**：`ShareViewController` 把分享内容写入 `group.io.legado.app` 容器的 `legado-share-import.txt`，再 `extensionContext.open("legado://import")` 唤醒主 App；主 App `LegadoApp` 在 `scenePhase == .active` 调 `container.importShareFile()`（读取文件 → `container.importContent` 自动识别全类型 → 删除文件 → 置 `router.importMessage`/`selectedTab`）。不再依赖 URL 携带大内容（规避长度/唤起限制）。
- **B5-4（已实施）**: 普通文本兜底。`ShareViewController` 启发式分流：识别导入类型（含 `bookSourceUrl`/`rssSource`/`replaceRule`/`txtTocRule`/`dictRule`/`httpTTS`/`#L:`/`legado://`，或 `{`/`[` 开头且 `JSONSerialization` 可解析）→ 写共享文件 + `legado://import`；`http(s)://` → `legado://addToBookshelf?url=`；其文本 → `legado://search?q=`。`AppRouter` 加 `pendingSearchText` + `search?q=` 处理；`SearchView.consumePendingSearch` 预填并触发搜索（onAppear + onChange，幂等）。`openDeepLink` 用 `URLComponents` 正确编码 query。`isImportContent` 对 `[综漫] 完美世界` 这类非 JSON 文本不再误判。
- **设备/TestFlight 分发**：需 Apple 证书（外部条件，待）。

## 验证（B5-4）
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build  # SUCCEEDED
```
> 规格/质量评审各 PASS；真实「分享面板 → 导入/加书架/搜索」为手动验证；设备分发需签名证书。

## Verification（B5-1/B5-2 已达成）
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build  # SUCCEEDED
```
> 模拟器构建通过；真实「系统分享面板 → 唤起主 App 导入」需在模拟器/真机手动验证（分享面板对扩展的唤起在自动化环境不稳定）。真机/TestFlight 分发需 Apple 证书（外部条件）。

## Risks / Blockers

- **签名/分发**：真机与 TestFlight 需要 Apple Developer 证书；当前仅验证模拟器构建。
- **扩展唤起主 App**：`extensionContext.open(legado://)` 依赖主 App 注册的 `legado` scheme；若用户未授予或分享面板限制，需改用「App Group 共享容器 Pre-write + 主 App 前台读取」路径（B5-3）。
