# 13 阅读器 UI（App/Views/Reader）

> 状态：已核实（2026-11-01，基于当前工作区源码）
> 来源：`App/Views/Reader/`、`Sources/LegadoCore/Reader/` 与对应 Core / UI / 快照测试
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 架构与职责

- `ReaderContainerView` 持有书籍、章节、正文与阅读进度，接线加载、持久化、换源、下载和 TTS；`ReaderView` 接收数据与回调并呈现阅读交互（`App/Views/Reader/ReaderContainerView.swift:6`、`:99`；`App/Views/Reader/ReaderView.swift:5`、`:157`）。
- 阅读器职责拆在独立视图中：分页正文与选词由 `ReaderPageView` / `SelectablePageView` 呈现，覆盖翻页由 `ReaderCoverPagerView` 实现，滚动正文由 `ReaderScrollContentView` 实现（`App/Views/Reader/ReaderPageView.swift:6`、`SelectablePageView.swift:10`、`ReaderCoverPagerView.swift:5`、`ReaderScrollContentView.swift:20`）。
- 设置、目录与书签编辑、加载状态、底栏 / 更多菜单及下载提示各有独立视图；音量键观察器也与 `ReaderView` 分离（`ReaderSettingsView.swift:6`、`ReaderTOCView.swift:5`、`:170`、`ReaderLoadStateView.swift:4`、`ReaderChromeViews.swift:5`、`:169`、`ReaderContainerSupportViews.swift:4`、`ReaderVolumeKeyObserver.swift:8`）。
- `ReaderContainerView` 持有 `ChapterContentRequestGate`，正文异步返回前检查请求身份、章节 index / URL 和取消状态；请求门的纯状态转移由 Core 实现（`App/Views/Reader/ReaderContainerView.swift:31`、`:300`；`Sources/LegadoCore/Reader/ChapterContentRequestGate.swift:7`）。
- 阅读器 v2 的可配置交互拆在独立文件：九宫格动作名称映射与编辑器、布局方案管理、朗读高亮换算分别位于 `ReaderTapActionsEditor.swift`、`ReaderLayoutSettingsView.swift`、`ReaderView+Highlight.swift`，主文件保持在 800 行门禁内（`App/Views/Reader/ReaderTapActionsEditor.swift:5`、`:28`；`ReaderLayoutSettingsView.swift:9`；`ReaderView+Highlight.swift:6`）。
- 九宫格逐格动作由 Core `ReaderTapActions` 描述（固定 9 格、非法 JSON 整体回退默认），`ReaderTapZone` 增加按配置取动作的入口；三列布局继续使用旧映射，旧安装升级后行为不变（`Sources/LegadoCore/Reader/ReaderTapActions.swift:8`、`ReaderTapZone.swift:64`、`App/Views/Reader/ReaderSettingsView.swift:151`）。

## 2. 排版与全书分页

- `PageLayoutEngine` 在 CoreText 上分页，`ReaderPaginationFontAdapter` 将 iOS 字体设计和系统行高注入 Core 接口；Core 不导入 UIKit、SwiftUI 或 AppKit（`Sources/LegadoCore/Reader/PageLayoutEngine.swift:4`、`:78`；`App/Views/Reader/ReaderPaginationFontAdapter.swift:5`）。
- `ReaderView.recompute` 根据正文、字号、行距、字体、页尺寸和底栏占用重算页范围；页内容与选择交互由独立页面视图呈现（`App/Views/Reader/ReaderView.swift:561`、`ReaderPageView.swift:23`、`SelectablePageView.swift:29`）。
- `ReaderBookPaginationMap` 是 Core 纯值类型：未知章节使用当前章已知页数估算，无已知页数时按 1 页；它计算全书总页数、章节起始偏移，并将全书页索引映射到章节和章内页（`Sources/LegadoCore/Reader/ReaderBookPaginationMap.swift:2`、`:10`、`:25`、`:35`、`:42`）。
- 映射对空目录返回 nil，负索引定位首章首页，超出总页数定位末章末页；容器将页数变化反馈并把映射结果交给章节跳转（`Sources/LegadoCore/Reader/ReaderBookPaginationMap.swift:41`、`App/Views/Reader/ReaderContainerView.swift:86`、`:94`、`:133`、`:136`）。
- `ReaderTheme` 提供阅读配色和纸纹；设置面板与底栏控件各自独立，页码进度由 Core 的 `ReaderProgress` 映射（`App/Views/Reader/ReaderTheme.swift:5`、`ReaderView.swift:135`、`ReaderSettingsView.swift:6`、`ReaderChromeViews.swift:5`、`Sources/LegadoCore/Reader/ReaderTapZone.swift:93`）。
- 排版方案由 Core `ReaderLayoutProfile` 描述：5 套内置预设 + 用户保存，方案只作为「一键写入 `reader_font_size` 等既有键」的预设，不形成第二套生效路径；导入/导出走 JSON 文件，范围收敛与重名去重都在 Core 完成（`Sources/LegadoCore/Reader/ReaderLayoutProfile.swift:8`、`App/Views/Reader/ReaderLayoutSettingsView.swift:104`、`:156`、`:192`）。

## 3. 滚动 feed 与阅读进度

- Core `ReaderChapterFeed` 保存章节身份、预取内容、可见章节和请求代次；追加下一章不会直接推进当前进度，旧请求不能覆盖新代次（`Sources/LegadoCore/Reader/ReaderChapterFeed.swift:5`、`:56`、`:75`、`:87`）。
- `ReaderScrollContentView` 负责滚动呈现和可见位置测量；容器在接近 feed 尾部时加载下一章，并在可见章节变化后同步正文与进度（`App/Views/Reader/ReaderScrollContentView.swift:20`、`:58`；`App/Views/Reader/ReaderContainerView.swift:363`、`:403`）。
- 横向分页的页数变化由 `ReaderView` 回传，容器据此更新全书分页映射；进度控件支持全书页码与章节索引跳转（`App/Views/Reader/ReaderView.swift:418`、`:483`、`:726`、`:736`；`App/Views/Reader/ReaderContainerView.swift:133`、`:136`）。
- 拖动进度条跳转前会记录来源位置（Core `ReaderProgressUndo`），`ReaderChromeBar` 仅在存在可撤销跳转时显示「撤销」，消费一次即失效（`Sources/LegadoCore/Reader/ReaderProgressUndo.swift:20`、`App/Views/Reader/ReaderView.swift:736`、`ReaderChromeViews.swift:77`）。
- 手动切章会保存旧章进度、使旧正文请求失效、重置 feed 并加载新章；离开时保存章节、页位置和真实阅读时间（`App/Views/Reader/ReaderContainerView.swift:633`、`:647`、`:649`、`:757`）。

## 4. TTS 生命周期

- `ReaderTTSContinuationGate` 把续章许可绑定到 TTS session、当前章、目标章与可见状态；停止或离开后，迟到任务不能起播（`Sources/LegadoCore/Reader/ReaderTTSContinuationGate.swift:4`、`:23`、`:34`）。
- 容器接收自然完成事件后建立续章任务，在异步取文前后复核 session 和章节身份；正文就绪后才提交新章和启动朗读（`App/Views/Reader/ReaderContainerView.swift:535`、`:557`、`:577`、`:590`）。
- 离开阅读器、手动切章和正文重载会取消续章任务或失效对应请求；TTS 状态门与 SwiftUI 任务分别持有状态和执行生命周期（`App/Views/Reader/ReaderContainerView.swift:604`、`:633`、`Sources/LegadoCore/Reader/ReaderTTSContinuationGate.swift:27`）。
- 朗读联动自动翻页可在阅读设置关闭（`reader_tts_follow`，默认开启）；关闭后仍高亮当前句，但不自动切页（`App/Views/Reader/ReaderView+Highlight.swift:24`、`ReaderSettingsView.swift:214`）。

## 5. 回归与限制

- Core 测试覆盖分页范围、页码映射、章节 feed 代次、正文请求门、续章许可、点击区与进度映射（`Tests/LegadoCoreTests/ReaderBookPaginationMapTests.swift:5`、`ReaderChapterStateTests.swift:26`、`ReaderTapAndProgressTests.swift:33`）。
- UI 回归覆盖阅读设置 / TTS、目录与书签编辑、全书页码、点击进度、覆盖 / 无动画分页及双向滚动章节进度（`Tests/LegadoUITests/LegadoUITestsFeatureFlows.swift:135`、`Tests/LegadoUITests/LegadoUITestsReaderRegression.swift:85`、`:111`、`:154`、`:181`、`:204`、`:275`）。
- 阅读页快照覆盖混排浅色与大字号深色配置（`Tests/LegadoSnapshotTests/LegadoSnapshotTests.swift:127`、`:132`）。UI / 快照测试需保留模拟器默认签名和 App Group entitlement（`docs/client_doc/16-testing.md:15`）。
- 目录按 `isVolume` 章节分组、行内显示章节字数，书签 Tab 提供 JSON/Markdown 文件导出（`Sources/LegadoCore/Reader/ChapterVolumeGrouping.swift:34`、`:64`、`App/Views/Reader/ReaderTOCView.swift:36`、`:82`、`:107`）。
- 阅读器 v2 回归：九宫格配置、进度撤销、布局方案、目录增强均有 Core 单测与确定性 UI 测试（`Tests/LegadoCoreTests/ReaderInteractionTests.swift:6`、`ReaderLayoutProfileTests.swift:5`、`ChapterOrganizationTests.swift:5`、`Tests/LegadoUITests/LegadoUITestsReaderV2.swift:22`、`:48`、`:69`、`:88`）。
- 分页目前在设置或内容变化时全量重算，尚无分页缓存；音量键翻页默认关闭，自动翻页按调用方轮询（`App/Views/Reader/ReaderView.swift:566`、`App/Views/Reader/ReaderVolumeKeyObserver.swift:8`、`Sources/LegadoCore/Reader/ReaderAutoPager.swift:18`）。
