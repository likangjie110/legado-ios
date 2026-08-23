# legado-ios 剩余功能分阶段实现计划

## Goal

把 `docs/gap-analysis.md` 中仍未完成的功能，按「阅读器 → 书详情页 → 书架 → 系统/增强」分 4 个阶段逐步实现。每个切片必须有实际测试验收：Core 单测（`swift test`）+ 阅读器/App 层 XCUITest（`xcodebuild test -only-testing:LegadoUITests/...`）+ 构建，视觉类再加模拟器截图 OCR 或像素断言。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/`（Swift 5 语义，`swift test` 直接验证）
- App：`App/Views/`（SwiftUI），XCUITest 目标 `LegadoUITests`
- 现有 authority docs：`docs/gap-analysis.md`、`docs/testing.md`（6.5 UI 测试必须）、`AGENTS.md`

## TDD Route

- Mode: off
- Decision: skipped
- Strict authority: not applicable
- Test posture: post-change regression + 每切片新增/更新 XCUITest 验收
- Verification: 见各任务 `验收` 栏

## Compatibility Boundary

- 不改 Core 公开契约的既有行为（新增 API 用默认参数，不破坏现有调用）。
- 不破坏现有 XCUITest 无障碍标识；改动 UI 时同步更新测试。

---

## Phase 1 — 阅读器核心体验收尾

### 1.1 翻页动画补「无动画」模式
Files: `App/Views/Reader/ReaderView.swift`、`Tests/LegadoUITests/LegadoUITests.swift`
- 状态：`reader_page_animation` 增 2 = 无动画（0 滑动 / 1 覆盖 / 2 无动画）。
- 无动画：`coverPager` 用 `.transition(.identity)` + 去掉动画，或直接用 `.id(currentPage)` 无 transition。
- 验收：build；`testReaderNoAnimationPageMode`（设置切「无动画」→ 右区点击 → 正文变化，无明显动画断言以像素/文本变化为准）。

### 1.2 TTS 朗读控制条（上一段/下一段）
Files: `Sources/LegadoCore/Tts/TtsController.swift`、`App/Views/Reader/ReaderView.swift`、`Tests/LegadoCoreTests/TtsControllerTests.swift`、`Tests/LegadoUITests/LegadoUITests.swift`
- Core：`TtsController` 增 `public func jump(to index: Int)`（切段并朗读）与 `public var segmentCount: Int`。
- UI：朗读状态徽标下加「上一段/下一段」按钮（accessibilityLabel）。
- 验收：`swift test --filter TtsControllerTests`；`testReaderTTSControls`（点朗读 → 出现上一段/下一段）。

### 1.3 音量键翻页（v1 逻辑 + 手动说明）
Files: `Sources/LegadoCore/Reader/VolumePageTurner.swift`（新增，纯逻辑）、`Tests/LegadoCoreTests/VolumePageTurnerTests.swift`
- 逻辑：音量变化事件 → 决定向前/向后翻页（可注入方向），防抖。
- App 接线：`AVAudioSession` 音量通知触发；模拟器无实体音量键，验收以单测为准 + 真机手动步骤说明。
- 验收：`swift test --filter VolumePageTurnerTests`；build。

---

## Phase 2 — 书详情页增强

### 2.1 封面模糊背景 + 换封面/看原图入口
Files: `App/Views/BookDetailView.swift`
- 顶部封面区域背景用封面图 `.blur(radius: 30)`；长按封面进入全屏查看。
- 验收：`testBookDetailCoverBlur`（详情页出现模糊背景标识/封面元素）。

### 2.2 目录区（前 N 章 + 查看全部）
Files: `App/Views/BookDetailView.swift`
- 详情页加载章节列表，展示前 5 章，「查看全部」进目录 sheet。
- 验收：`testBookDetailTocSection`（出现「目录」标题与前 5 章、「查看全部」）。

### 2.3 底部操作菜单（换源/加入书架/开始阅读/分享/刷新）
Files: `App/Views/BookDetailView.swift`
- 底部安全区内放操作条，替代/增强现有两个按钮。
- 验收：`testBookDetailActionBar`（五个入口存在且可点）。

---

## Phase 3 — 书架顶栏补全

### 3.1 顶栏菜单补全（搜索/更新目录/缓存导出/书架布局）
Files: `App/Views/BookshelfView.swift`
- 顶栏 `Menu` 增「搜索」「更新目录」「缓存导出」「书架布局」入口，复用现有功能。
- 验收：`testBookshelfTopMenuEntries`。

### 3.2 未读角标 + 更新中旋转图标
Files: `App/Views/BookshelfView.swift`、Core 如有需要
- 刷新时行内旋转图标；有未读章时角标。
- 验收：`testBookshelfRefreshIndicators`（结构存在性）。

---

## Phase 4 — 系统 / 增强（按发布节奏）

- 4.1 设置中心其他项（语言/UA/Hosts/自动刷新书架/预下载章数）。
- 4.2 书源分组管理 UI。
- 4.3 RSS 分页加载 + 布局样式 1/3。
- 4.4 导出书籍自定义章节范围/文件名 JS/WebDAV 上传。
- 4.5 Share Extension（系统分享接收）。
- 4.6 书详情页/阅读页剩余（探索页 exploreKinds、书签添加弹框、横竖屏锁定、仿真卷页评估）。

> Phase 4 每项开工前再按本计划模板补细化任务与验收；不在本轮一次性展开。

## Risks / Rollback

- 每切片独立提交（git）为回滚单位。
- TTS `jump` 是新增 API，默认行为兼容。
- 音量键在模拟器不可验证，明确标注真机手动步骤。

## Verification Gates（每切片必须）

1. `swift test`（涉及 Core 时）
2. `xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build`
3. 对应 `xcodebuild test -only-testing:LegadoUITests/...`
4. 视觉/像素类：模拟器截图 OCR 或 `contentTextPixelRatio()`
