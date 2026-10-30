# 阅读器 UI 对齐番茄小说（P0–P3）

## Goal

把阅读页交互/视觉对齐成熟商业产品番茄小说的「沉浸式唤出菜单」模型，分 P0–P3 逐步落地：

- P0：底部菜单图标栏 + 左下角全书进度百分比。
- P1：顶部栏默认隐藏、随中央唤出；设置面板补段距/页边距/字体。
- P2：主题纸纹理与暖色点缀。
- P3：翻页动画增强（覆盖翻页 v1；仿真卷页列为 follow-up）。

本轮从 P0.1 底部菜单图标栏开始。

## Architecture

- `App/Views/Reader/ReaderView.swift`：阅读器单章视图，owns 底部 chrome、点击区、分页、翻页、主题。
- `App/Views/Reader/ReaderContainerView.swift`：章节加载/进度/TTS/目录/书签接线，owns `tts`、`onOpenTOC`、`onToggleBookmark`、`onPrevChapter/onNextChapter`。
- `App/Views/Reader/ReaderTheme.swift`：主题色（P2 用）。
- `Sources/LegadoCore/Reader/`：`PageLayoutEngine`、`ReaderTapZone`、`ReaderAutoPager`、`ChineseConverter`（只读，不动 Core 契约）。

Tech Stack：SwiftUI / iOS 16+ / Swift 5。

## Baseline / Authority Refs

- `docs/gap-analysis.md`（进度条/点击区/翻页模式现状）
- `docs/ux-optimization.md`、`docs/ux-optimization-phase2.md`（历史决策）
- 现有 `ReaderView.swift` 的 `readerChromeBar` / `showChrome` / 点击区为 canonical owner。

## Compatibility Boundary

- 不改变 `ReaderContainerView` 传给 `ReaderView` 的闭包契约（`onOpenTOC`、`onToggleBookmark`、`onPrevChapter/onNextChapter`、`tts`）。
- 不改 Core 层公开 API（`ReaderProgress`、`ReaderTapZone`、`ReaderAutoPager`、`ChineseConverter`）。
- 不破坏现有 XCUITest 标识：`更多`、`阅读设置`、`目录`、`自动翻页`、`停止自动翻页`、`关闭`、`按页`/`按章` 需保留或同步更新测试。

## TDD Route

- Mode: off
- Decision: skipped
- Strict authority: not applicable
- Test posture: post-change regression（build + 现有/新增 XCUITest + 像素 OCR）
- Reason: UI 布局与交互改动，无纯逻辑契约可先行 RED；按 Aegis off 模式做最小改动 + 比例回归。
- Verification: `xcodebuild build`；`testReaderTapZonesAndProgress`、`testReaderWholeBookPages`、`testReaderAutoPage`、`testReaderChineseConvert`、`testTOCBookmarkEdit`；模拟器 OCR 像素验证底部菜单。

## Change Necessity

- User-visible need: 底部菜单要图标化（目录/进度/亮度/Aa/自动/听书/书签），对齐番茄成熟交互。
- No-change / non-code option: 无（当前底部只有进度+自动+关闭，无法满足）。
- Why code change is necessary: 需重写 `readerChromeBar` 结构并新增亮度/图标项。
- Minimum change boundary: `App/Views/Reader/ReaderView.swift` 内 `readerChromeBar` 与相关 `@State`；`ReaderSettingsView` 补设置项。
- Decision: code-change

## Files

- modify: `App/Views/Reader/ReaderView.swift`
- modify: `App/Views/Reader/ReaderTheme.swift`（P2）
- modify: `App/Views/Reader/ReaderContainerView.swift`（如需顶部栏隐藏接线，P1）
- modify: `Tests/LegadoUITests/LegadoUITests.swift`（同步 UI 标识断言）

## Tasks

### P0.1 底部菜单图标栏（本轮执行）

Files: `App/Views/Reader/ReaderView.swift`。

Why: 对齐番茄底部图标菜单，高频操作一键可达。

Steps:
1. 在 `ReaderView` 增加 `@State private var brightness = UIScreen.main.brightness`。
2. 重写 `readerChromeBar` 为三行：
   - 进度行：上一章 | `progressLabel` + `Slider` | 下一章（保留现有逻辑）。
   - 模式行：`Picker("进度", selection: $progressModeRaw)` 按页/按章 + 亮度小滑杆（`UIScreen.main.brightness = brightness`）。
   - 图标行：目录（`onOpenTOC`）、Aa（`showSettings = true`）、听书（`tts?.toggle()`）、书签（`onToggleBookmark`）、自动（`toggleAutoPage`）、关闭（`showChrome = false`）。
3. 图标行使用 `Label` 图标+文字，accessibilityLabel 与现有测试兼容（目录/自动翻页/停止自动翻页/关闭）。
4. 亮度滑杆 accessibilityLabel `亮度`。

Verification:
- `xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build`
- 模拟器 OCR：点中央后底部出现「目录/Aa/听书/书签/自动/关闭/亮度」。
- `testReaderTapZonesAndProgress`、`testReaderWholeBookPages` 通过。

### P0.2 左下角全书进度百分比

Files: `App/Views/Reader/ReaderView.swift`。

Steps:
1. 新增 `@AppStorage("reader_show_global_progress") private var showGlobalProgress = true`。
2. 隐藏态（`!showChrome`）在 `.overlay(alignment: .bottomLeading)` 显示 `全书 X%`（`ReaderProgress.sliderValue(page: globalPageOffset + currentPage, pageCount: totalBookPages)` → 百分比）。
3. `ReaderSettingsView` 增加 `Toggle("左下角显示全书进度", isOn: $showGlobalProgress)`。

Verification: build + `testReaderWholeBookPages`；OCR 隐藏态左下角出现百分比。

### P1.1 顶部栏默认隐藏

Files: `App/Views/Reader/ReaderView.swift`（`.toolbar` 区域）。

Steps:
1. 用 `showChrome` 控制 `.toolbar` 内 ToolbarItem 的显隐（`ToolbarItem` 包 `if showChrome` 或在按钮 opacity/hidden 处理；SwiftUI 推荐条件 ToolbarItem）。
2. 顶部返回由系统导航栏保留，不隐藏；只隐藏右侧操作项（目录/朗读/自动/更多/设置）到 `showChrome`。

Verification: build + 现有 reader 测试（测试在中央点击后交互，不影响）。

### P1.2 设置面板补段距/页边距/字体

Files: `App/Views/Reader/ReaderView.swift`（`ReaderSettingsView`）。

Steps:
1. 新增 `@AppStorage("reader_paragraph_spacing")`（0–20pt）、`@AppStorage("reader_page_margin")`（10–40pt）、`@AppStorage("reader_font_family")`（系统/宋体/楷体 枚举）。
2. `ReaderPageView` 与滚动模式 `Text` 应用段距/页边距；`PageLayoutEngine` 调用传入对应 inset（仅页边距，段距影响行高需谨慎——v1 只作用 UI 展示，分页仍按行高）。
3. 设置面板加对应 Slider/Picker。

Verification: build + 手动 OCR；`testReaderSettingsPanelAndTTS` 通过。

### P2 主题纸纹理与暖色点缀

Files: `App/Views/Reader/ReaderTheme.swift`、`App/Views/Reader/ReaderView.swift`。

Steps:
1. 为「羊皮纸/护眼绿」背景加极淡噪点（Canvas 或重复小图）；保持纯色 fallback。
2. 底部菜单高亮色用番茄红点缀（`Color(red:0.91, green:0.29, blue:0.22)`）。

Verification: build + 模拟器截图 OCR（颜色无法 OCR，改用截图人工/后续浏览器工具）。

### P3 翻页动画增强（覆盖翻页 v1）

Files: `App/Views/Reader/ReaderView.swift`。

Steps:
1. 新增 `@AppStorage("reader_page_animation")`（无动画/覆盖）。
2. 覆盖模式用 `ZStack` + `transition(.move)` 手动替换当前页（不做 3D 卷页）。

Verification: build + 手动；`testReaderTapZonesAndProgress` 通过。

> 注：番茄「仿真卷页」是 3D curl，SwiftUI 无内置，需 Metal/UIKit 卷页实现，风险高；v1 只做覆盖翻页，卷页列为 follow-up 不宣称完成。

## Risks / Rollback

- 底部菜单重构可能影响现有 XCUITest 标识；按任务同步更新断言，回滚以 git diff 为单位。
- P1 顶部栏隐藏会影响无障碍/测试；保留 accessibilityLabel，测试在唤出后交互。
- P2 纹理若影响性能，回退为纯色。
- P3 卷页不可声称完成，明确 follow-up。

## Retirement

- 旧 `readerChromeBar` 的两行结构被三行结构替换；保留进度 Slider 逻辑，仅重排 UI，无废弃 Core 路径。
