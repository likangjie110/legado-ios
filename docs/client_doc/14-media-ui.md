# 14 媒体 UI（音频 / 漫画 / 视频 / 弹幕）

> 状态：已核实（2026-11-01，基于当前工作区源码）
> 音频状态机：2026-10-24 核实 Core 的播放身份与 item 通知边界，见第 2 节
> 来源：`App/Views/Media/*.swift`；`Sources/LegadoCore/Media/AudioPlayerController.swift`、`Sources/LegadoCore/Reader/ComicFilter.swift`、`Sources/LegadoCore/WebBook/Rules.swift`
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 媒体类型分派

- `ReaderDestinationView`（`App/Views/Media/MediaDestinationViews.swift:6-29`）按 `book.type` 分派：1 音频、2 漫画、3/4 视频、默认文本（`:17`）。
- 类型来源 `BookSource.getBookType`（`Sources/LegadoCore/WebBook/Rules.swift:216-234`）：0/1/2 直映，3 下载站→0，4 视频→3，异常值按位回退；`WebBook.swift:396` 写入；`Book` 兼容 legacy 视频值 4（`Sources/LegadoCore/Data/Records/Book.swift:119-127`）。

## 2. 音频书

- `MediaAudioBookView`（`App/Views/Media/MediaDestinationViews.swift:32-200`）：章节列表、播放地址懒解析 content rule（`:172-192`，下载复用同一解析 `:185`）、歌词展示（`:75-86`）、下载（`:67-74`）。
- `AudioBookViewModel`（`App/Views/Media/MediaViews.swift:64`）桥接 `AudioPlaylistController`（`:101`）与锁屏 `NowPlaying`（`:111`）；远程命令（锁屏 / 耳机键）在首次起播时登记为控制者（`:127`，无人占用时初始化即登记以保留原有锁屏行为），暂停保留以便锁屏恢复，离开页面 deinit 释放（`:122`），与朗读共用 Core 的 `AudioCommandOwnership` 控制权栈，两者不会同时占用。
- 批量下载改为逐章解析真实媒体地址（`App/Views/Media/MediaViews.swift:202`）：`configureDownload` 注入 content rule 解析闭包（`:187`），每章先按 `AudioBookDownloadPlanner.step` 判定（Core，`Sources/LegadoCore/Backup/AudioBookDownloader.swift:77`）——已下载跳过、解析失败/无地址（非 http(s)）跳过并计数、其余按真实地址落盘；不再把 `chapter.url` 占位地址当媒体地址下载。
- Core 的 `AVFoundationAudioPlayer` 只观察本 player 的当前 `AVPlayerItem`；换项 / 暂停 / stop 移除观察，并校验 item 与观察身份。其他音频或视频播放器的结束通知不会切换音频书章节（`Sources/LegadoCore/Media/AudioPlayerController.swift:33`、`:41`、`:50`、`:67`）。
- `AudioPlaylistController` 在暂停 / stop 时先撤销播放身份，自动推进同时要求已装载、播放中和当前身份；旧列表、暂停或停止后的迟到 `onFinished` 不会起播（`Sources/LegadoCore/Media/AudioPlayerController.swift:144`、`:169`、`:196`、`:221`）。
- 首次 `playPause` / stop 后 `playPause` 先装载，暂停恢复才调用 resume；顺序 / 单曲循环 / 随机模式与 0.25–2.0 倍速保持，底层 `defaultRate` 保留恢复和换曲倍速（`Sources/LegadoCore/Media/AudioPlayerController.swift:58`、`:144`、`:163`、`:196`）。
- 回归测试通过真实 `AVFoundationAudioPlayer` 投递外部 / 旧 / 当前 item 通知，并覆盖暂停、stop 与换列表后回调（`Tests/LegadoCoreTests/MediaStateMachineTests.swift:96`、`:113`、`:130`、`:143`、`:161`）；实际发声与真机后台播放仍需设备验证。
- 注意：`MediaViews.swift:8` 的 `AudioBookView` 仍是演示数据（`:50` 明示，`App/Views/SettingsView.swift:92` 引用）；真实音频入口是 `MediaAudioBookView`。

## 3. 漫画

- `MediaMangaView`（`App/Views/Media/MediaDestinationViews.swift:182-522`）：目录/上下章工具栏（`:260-318`）；竖向自动滚动（`:454-480`）、横向 `TabView`（`:391-426`）；滤镜上色（`:355`、`:398`）；图片地址取章节正文中以 http 开头的行（`:497-499`）；进度保存（`:500-503`）；预取下一章（`:509-521`）。
- 滤镜实现：`App/Views/Media/ComicFilter.swift:9-14` 只做 `UIImage ↔ CGImage` 桥接，实际算法在 `Sources/LegadoCore/Reader/ComicFilter.swift:9-15`（0 正常/1 灰度/2 EInk/3 护眼，失败回退原图）。

## 4. 视频与悬浮窗

- `VideoBookPlayerView`（`App/Views/Media/MediaViews.swift:390-578`）：共享 `FloatingVideoController`（`:395`），播放器 + 弹幕层（`:468-502`），content rule 解析 playUrl/弹幕（`:535-559`）；悬浮接管时退页不停播（`:459-464`）。
- `FloatingVideoController`（`App/Views/Media/FloatingVideoController.swift:11-103`）为 App 级单例：首次建 player、换集 `replaceCurrentItem`（`:34-46`），0.1s 时间观察与播放状态 KVO（`:81-93`）；小窗 `FloatingVideoMiniView`（`:107-151`）支持拖动、点按暂停、关闭即 stop。
- 无真实弹幕源时回退 mock（`MediaViews.swift:555-557`、`DanmakuView.swift:50-69`）。

## 5. 弹幕渲染

- `DanmakuView`（`App/Views/Media/DanmakuView.swift:82-240`）：`TimelineView` 墙钟插值 + 播放时间锚点（`:121-156`），滚动 8s/固定 4s/滚动 4 轨 + 固定各 2 轨（`:89-97`）。
- 轨道来自 Core 纯逻辑 `DanmakuLaneAllocator`：初始化时把 `DanmakuItem` 转成 `DanmakuEntry` 一次性分配（`:111`），同一区域同轨弹幕的展示窗口不重叠，滚动弹幕占中段、顶部/底部固定弹幕各占靠边轨区；轨道不足时分配器复用最早释放的轨道，不再按 `id % laneCount` 撞轨。
- 竖向坐标只做视觉映射（`:211`）：顶部固定贴顶、滚动中段、底部固定贴底，行距按可用高度压缩以免三个轨区交叉，轨号按模式从对应区域取（`:230`）。

## 6. 遗留与限制

- `MediaViews.swift:581` 的 `VideoPlayerView` 与 `:673` 的 `MangaReaderView` 无引用（遗留/未接线）。
- 视频/音频播放地址依赖书源 content rule，未捆绑内置媒体源。
- 悬浮窗与弹幕由 UI 层维护，App 进入后台时行为受系统音频会话约束。

## 7. 关键锚点

- `App/Views/Media/MediaDestinationViews.swift:17` — `book.type` 媒体分派
- `App/Views/Media/MediaDestinationViews.swift:159` — 音频 content rule 懒解析
- `Sources/LegadoCore/Media/AudioPlayerController.swift:67` — 当前 item 的结束观察与身份校验
- `AudioPlayerController.swift:144` — 首次装载 / 暂停恢复与回调失效
- `AudioPlayerController.swift:196` — 播放模式及自动推进状态校验
- `Tests/LegadoCoreTests/MediaStateMachineTests.swift:130` — 真实播放器忽略外部 item 通知
- `App/Views/Media/MediaDestinationViews.swift:355` — 漫画滤镜入口
- `App/Views/Media/MediaDestinationViews.swift:483` — 漫画图片地址加载/进度
- `App/Views/Media/MediaViews.swift:535` — 视频播放地址 + 真实弹幕解析
- `App/Views/Media/MediaViews.swift:555` — 弹幕 mock 回退
- `App/Views/Media/FloatingVideoController.swift:34` — 共享 player 换集复用
- `App/Views/Media/FloatingVideoController.swift:81` — 时间观察与状态同步
- `App/Views/Media/DanmakuView.swift:120` — TimelineView 弹幕渲染
- `App/Views/Media/DanmakuView.swift:111` — 轨道分配（Core `DanmakuLaneAllocator`）
- `App/Views/Media/DanmakuView.swift:211` — 按轨号换算纵向坐标
- `Sources/LegadoCore/Media/DanmakuLaneAllocator.swift:24` — 轨道分配入口
- `App/Views/Media/MediaViews.swift:202` — 下载前逐章解析真实地址
- `Sources/LegadoCore/Backup/AudioBookDownloader.swift:91` — 单章下载前置判定
- `App/Views/Media/ComicFilter.swift:9` — UIImage 滤镜桥接
- `Sources/LegadoCore/Reader/ComicFilter.swift:9` — 漫画滤镜算法
- `Sources/LegadoCore/WebBook/Rules.swift:216` — `bookSourceType → book.type` 映射
