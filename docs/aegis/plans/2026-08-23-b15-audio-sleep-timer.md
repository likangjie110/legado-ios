# Batch B · B15 子计划：音频定时停止（睡眠定时）

## Goal

给音频播放列表（`AudioPlaylistController`）加「定时停止」（睡眠定时）：到点自动停止播放。Android 音频支持定时，iOS 缺失。

> 范围说明：音频定时为纯逻辑 + 设置 UI；播放器为 `AVPlayer` 抽象。定时逻辑可单测（注入时钟，仿 `TtsController`）。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/Media/AudioPlayerController.swift` 的 `AudioPlaylistController`（纯逻辑队列，`AudioPlayer` 抽象，可注入 `FakePlayer`）。
- App：`App/Views/Media/MediaViews.swift`（或 `MediaDestinationViews`）的音频播放页（`AudioBookView`）。
- 参考：`Sources/LegadoCore/Tts/TtsController.swift` 的 `startTimer/tick/timerDeadline`（已存在，同款模式）。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.7 音频「倍速/定时/模式/后台控制」——本切片只做「定时停止」。
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B15
- `Sources/LegadoCore/Media/AudioPlayerController.swift`

## Compatibility Boundary

- 不改 `AudioPlayer` 协议/`AVFoundationAudioPlayer`；不改播放队列逻辑（play/next/previous/stop）。
- 定时为新增能力，默认无定时（不改变播放行为）。
- 不影响其它媒体（漫画/视频）。

## TDD Route

- Mode: off / Decision: skipped / Strict authority: not applicable
- Test posture: post-change regression（Core 定时逻辑单测 + build；端到端播放为手动）
- Verification: `swift test --filter AudioPlaylist`；`xcodegen generate && xcodebuild build`。

## Tasks

### B15-1：`AudioPlaylistController` 定时停止（Core，可单测）
- 加：
```swift
public private(set) var timerDeadline: Date?
private let clock: () -> Date

public init(player: any AudioPlayer, clock: @escaping () -> Date = { Date() }) { self.clock = clock; ... }

/// 开启定时停止：从当前起 `seconds` 秒后自动停止（≤0 视为取消）
public func startTimer(_ seconds: Int) { timerDeadline = seconds > 0 ? clock().addingTimeInterval(TimeInterval(seconds)) : nil }
public func cancelTimer() { timerDeadline = nil }
/// 检查（App 层每秒/定时调用）；到点自动 stop() 并清定时
public func tick(now: Date? = nil) { guard let d = timerDeadline else { return }; let c = now ?? clock(); guard c >= d else { return }; timerDeadline = nil; stop() }
```
- 保持既有 `init(player:)` 兼容（`clock` 默认 `{Date()}`）。
- 测试 `Tests/LegadoCoreTests/AudioPlaylistTests.swift`（若既有此处有，则追加；否则新建）：`startTimer(10)` + `tick(now: +5s)` 不停止 + `tick(now: +11s)` 停止（`isPlaying == false`、`player.stop` 被调、`timerDeadline == nil`）；`startTimer(0)` 清空（不停止）；`cancelTimer` 后 `tick` 不停止。用 `FakeAudioPlayer`（`isPlaying`/`onFinished` 可控）与注入 `now`。

### B15-2：App 定时 UI
- `AudioBookView`（音频播放页）加「定时停止」控件：`Menu`（关闭/15分钟/30分钟/60分钟/90分钟）→ 点选 `controller.startTimer(minutes*60)`；显示剩余定时 badge（如「定时 30 分」+ 可取消）；`.onReceive`/每隔一秒 `controller.tick()`（用于到点自动停）。找到音频播放页现有 `controller`/`onStateChange` 挂点。

## Risks / Rollback

- 单切片一次提交；定时只加在播放控制器，不动播放核心。
- 定时到点 `stop()` 会触发 `notify`/`onFinished`，注意不再自动 `playNext`（`stop` 不走 `onFinished`，无回落）。

## Retirement / Self-Review

- 无旧路径退役；默认无定时。
- 复用 `AudioPlayer` 抽象与 `TtsController` 定时模式，不改播放核心。
