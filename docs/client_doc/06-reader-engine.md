# 06 阅读引擎（Core 层分页与阅读交互逻辑）

> 状态：阅读交互值类型（九宫格动作、进度撤销、排版方案、目录分组）于 2026-11-01 核实。
> 来源：`Sources/LegadoCore/Reader/`（含 v2 新增值类型）；`Tests/LegadoCoreTests/` 对应套件
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

分页与阅读交互策略：分页算法、全书页码映射、自动翻页、音量键翻页、预下载策略、目录过滤、阅读时长统计、朗读句映射、点击区、繁简转换、漫画滤镜。这些类型不持有 UIKit / SwiftUI / AppKit 状态；网络和持久化由相应模块 / App 接线。

## 2. 分页引擎（PageLayoutEngine）

- 设置项：字号、行高倍数、页宽高、水平/垂直内边距、段间距、`fontDesign`（`Sources/LegadoCore/Reader/PageLayoutEngine.swift:24-56`）。
- Core 通过 `ReaderPaginationFont` 接收 CoreText 字体和基础行高；默认 `paginate` 使用 CoreText system font，App 的 `ReaderPaginationFontAdapter` 负责 iOS 字体设计映射及 `UIFont.systemFont.lineHeight`（`PageLayoutEngine.swift:4-21`、`:78-101`；`App/Views/Reader/ReaderPaginationFontAdapter.swift:1-32`）。Core 不导入 UIKit、SwiftUI、AppKit。
- 算法：可用宽 = 页宽 − 2×水平内边距；用 `CTTypesetterSuggestLineBreak` 按段建议断行，`\n` 保留在行尾、段落边界不拆开（`PageLayoutEngine.swift:122-163`）；CoreText 断点（UTF-16）经 `characterIndexMap` 转回 Character 索引（`:93-97`、`:166-181`）；基础行高取注入值并加行距增量，段尾加 `paragraphSpacing`，按可用高打包成页（`:99-119`）；`slice` 按 Character 偏移（`:184-189`）。
- iOS 分页字体沿用此前的 `fontDesign` 映射与系统基础行高；App 的分页重算经 adapter 调用 Core（`App/Views/Reader/ReaderPaginationFontAdapter.swift:9-32`、`App/Views/Reader/ReaderView.swift:593`）。
- 引擎无缓存；`ReaderView` 在内容、字号、行高、段距、字体、尺寸、控件条变化时全量重算（`App/Views/Reader/ReaderView.swift:443`、`:455`、`:566`）。

## 3. 阅读交互辅助

| 组件 | 职责 | 关键点 | 锚点 |
|---|---|---|---|
| `ReaderAutoPager` | 自动翻页间隔 | 3-60s、默认 8，预设 5/8/12/20/30，按运行/暂停与 `lastFire` 判定 | `ReaderAutoPager.swift:6-37` |
| `VolumePageTurner` | 音量键翻页 | 音量 ± → 翻页、可反装、0.4s 防抖、默认关；v1 只做单击 | `VolumePageTurner.swift:13-37`；`:12` 注释 |
| `PreDownloadPolicy` | 预下载章数 | 默认 1、上限 10、越界忽略 | `PreDownloadPolicy.swift:4-21` |
| `ChapterListFilter` | 目录过滤 | 标题/书签过滤保原下标、可反转 | `ChapterListFilter.swift:5-41` |
| `ReadRecordTracker` | 阅读时长 | `@MainActor`，`deviceId` 持久化，`flush` 结算 ≥1s 写 `ReadRecord` | `ReadRecordTracker.swift:8-58` |
| `ReadAloudMapper` | 朗读句映射 | 按 `\n` 分段 trim、中英结束符切句、全局 UTF-16 范围，组合字符序列防代理对崩溃 | `ReadAloudMapper.swift:79-188` |
| `FullTextSearchSnippet` | 全文搜索摘要 | 命中前后 30/60 字符，偏移相对字符串起点并 clamp 到 `0...count`（章末命中不越界） | `FullTextSearchSnippet.swift:7-29` |
| `ChapterContentRequestGate` | 正文请求身份门 | `begin` 使旧请求失效；`accepts` 同时校验 token、当前 index 与 URL，慢请求不得回写旧章 | `ChapterContentRequestGate.swift:7-42` |
| `ReaderChapterFeed` | 多章滚动状态 | 预取与可见章分离；独立代次拒绝切走再返回后的旧请求，旧任务不能清除新 loading | `Sources/LegadoCore/Reader/ReaderChapterFeed.swift:5`、`:64`、`:75` |
| `ReaderTTSContinuationGate` | 异步续章许可 | 绑定朗读 session、当前章和可见状态，停止或离开后拒绝迟到起播 | `Sources/LegadoCore/Reader/ReaderTTSContinuationGate.swift:4`、`:23` |
| `ReaderBookPaginationMap` | 全书页码映射 | 用当前章已知页数估算未知章节；提供总页数、章前偏移和全书页索引定位；空目录不产生位置，负数与超界索引夹到首尾 | `Sources/LegadoCore/Reader/ReaderBookPaginationMap.swift:2`、`:10`、`:36`、`:42` |
| `ReaderTapZone` / `ReaderTapActions` / `ReaderProgress` | 点击区/进度 | 三列 = 上页/菜单/下页；九宫格按 `ReaderTapActions` 逐格取动作（默认与原九宫行为一致）；进度线性映射 | `ReaderTapZone.swift:64`、`:88`、`:93`；`ReaderTapActions.swift:8` |
| `ReaderProgressUndo` | 进度跳转撤销 | 记录跳转前来源位置，消费一次即失效；UI 决定展示时机 | `Sources/LegadoCore/Reader/ReaderProgressUndo.swift:20` |
| `ReaderLayoutProfile` | 排版方案 | 5 套内置预设 + 用户保存；JSON 导入导出、范围收敛与重名去重；方案只是写入既有排版键的预设 | `Sources/LegadoCore/Reader/ReaderLayoutProfile.swift:8`、`:41`、`:61`、`:75` |
| `ChapterVolumeGrouping` / `ChapterWordCountText` | 目录增强 | 按 `isVolume` 章节分组并保留原始下标；字数优先 `wordCount`，缺失时按 UTF-16 偏移差近似 | `Sources/LegadoCore/Reader/ChapterVolumeGrouping.swift:34`、`:64` |
| `ChineseConverter` | 繁简转换 | OpenCC 字符级 JSON 懒加载、Bundle 多级回退 | `ChineseConverter.swift:19-113` |
| `ComicFilter` | 漫画滤镜 | CGImage + 共享 `CIContext`，模式 0 原图/1 Mono/2 Noir/3 护眼，失败原图 | `Sources/LegadoCore/Reader/ComicFilter.swift:9-40` |

## 4. 与 App / Data / WebBook 的交互

- App 阅读器：`AppContainer` 提供 `contentStore`、`tts`；`ReaderContainerView` 取章节、正文、进度、预下载；`ReaderView` 调分页、点击区、朗读映射（详见 `13-reader-ui.md`）。
- 章节内容：`loc_book` 直读文件，其余查 `ChapterContentStore`，网络正文经 `WebBook.getContentAwait` 后缓存原文；取正文与错误以返回值携带，由阅读器校验章节身份后写状态（`App/Views/Reader/ReaderContainerView.swift:349-420`）。
- `ChapterDownloader` 复用 `ChapterContentStore.exists/save`；`ReadRecordTracker` 写 `SystemRepository`；`ContentProcessor` 在展示层做替换净化（`App/DI/Container.swift:495-512`）。
- `ChapterListFilter`、`ReaderTapZone`、`ReaderBookPaginationMap` 等为纯函数/值类型，可直接在 macOS 单测；App 容器持有已测页数并把页码映射交给 Core（`Sources/LegadoCore/Reader/ReaderBookPaginationMap.swift:11`、`App/Views/Reader/ReaderContainerView.swift:86`）。

## 5. 当前状态与限制

- 分页无缓存；大章节/频繁设置变更时全量重算（断行由 CoreText 完成，成本随行数增长）。
- `VolumePageTurner` v1 仅单击 + 防抖，长按连翻等为 follow-up（`VolumePageTurner.swift:12`）。
- `ChineseConverter` 仅字符级（非词组级 OpenCC）。
- `ReaderTapZone` 九宫格已支持逐格配置动作，但格界仍是 3×3 等分；菜单展开时点击正文只收起菜单（不触发格动作）。
- `ReaderAutoPager` 依赖调用方 200ms 轮询，不是精确计时器。

## 6. 测试覆盖

- `ParserTests.swift:191`：`PageLayoutEngine` 6 例。
- `PageLayoutEngineUnifiedTests.swift`：7 例，含默认 CoreText 字体分页范围基线、emoji 不跨页切分、长单词换行无损、混排/多尺寸拼接完整、大字号及页数单调性。
- `ReaderTapAndProgressTests.swift:7`/`:33`：点击区 3 例 + 进度 3 例。
- `ReaderBookPaginationMapTests.swift:5`：未知页数估算、全书页边界映射、负数 / 超界 / 空目录边界 3 例。
- `VolumePageTurnerTests.swift:6`：6 例；`ComicFilterTests.swift:6`：5 例。
- `ChapterListFilterTests.swift:6`、`PreDownloadPolicyTests.swift:6`、`ReaderAutoPagerTests.swift:6`、`ReadAloudMapperTests.swift:6`（11 例含 emoji）、`ReadRecordTrackerTests.swift:7`、`ChineseConverterTests.swift:6`。
- `SearchSnippetTests.swift:6`：全文搜索摘要首/中/尾命中、越界 clamp、空关键词/无命中。
- `ChapterContentRequestGateTests.swift:5`：当前请求才通过、同章重载旧 token 失效、invalidate、无请求拒绝。
- `ReaderInteractionTests.swift:6`/`:68`：九宫格配置编解码与越界回退、坐标解析（6 例）+ 进度撤销记录/消费/清除（3 例）。
- `ReaderLayoutProfileTests.swift:5`：内置预设、范围收敛、库 roundtrip、非法 JSON 回退、id/名称去重（5 例）。
- `ChapterOrganizationTests.swift:5`/`:58`/`:88`：卷分组（4 例）、字数解析与文案（3 例）、长章节拆分（4 例，含代理对边界）。

## 7. 关键锚点

- `Sources/LegadoCore/Reader/PageLayoutEngine.swift:78` — 默认分页入口
- `PageLayoutEngine.swift:84` — 注入字体的分页入口
- `PageLayoutEngine.swift:122` — CoreText 断行
- `PageLayoutEngine.swift:166` — UTF-16 → Character 索引映射
- `PageLayoutEngine.swift:184` — `slice` 取页文本
- `Sources/LegadoCore/Reader/ReaderAutoPager.swift:18` — 自动翻页判定
- `Sources/LegadoCore/Reader/VolumePageTurner.swift:29` — 音量键防抖
- `Sources/LegadoCore/Reader/PreDownloadPolicy.swift:14` — 预下载索引
- `Sources/LegadoCore/Reader/ChapterListFilter.swift:5` — 目录过滤
- `Sources/LegadoCore/Reader/ReadRecordTracker.swift:38` — 时长结算
- `Sources/LegadoCore/Reader/ReadAloudMapper.swift:157` — 句子切分（代理对安全）
- `Sources/LegadoCore/Reader/FullTextSearchSnippet.swift:7` — 有边界摘要截取
- `Sources/LegadoCore/Reader/ChapterContentRequestGate.swift:7` — 正文请求身份门
- `Sources/LegadoCore/Reader/ReaderTapZone.swift:26` — 点击区动作
- `Sources/LegadoCore/Reader/ReaderBookPaginationMap.swift:2` — 全书页码映射值类型
- `Sources/LegadoCore/Reader/ChineseConverter.swift:25` — 繁简转换
- `Sources/LegadoCore/Reader/ComicFilter.swift:15` — 漫画滤镜
- `App/Views/Reader/ReaderView.swift:566` — 分页调用与重算
