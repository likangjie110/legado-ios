# Batch B · B9 子计划：漫画色彩滤镜

## Goal

给 `MediaMangaView` 的漫画图片增加**色彩滤镜**（正常 / 灰度 / EInk / 柔和护眼等），在阅读模式切换旁提供选择。Android 漫画支持滤镜（同步屏幕亮度）/EInk/灰度。

> 范围说明：媒体功能在模拟器难自动化验证；滤镜为**渲染**改动。验收以 build + `testMediaMangaDispatch` 回归为主，滤镜观感为手动/截图。

## Architecture / Tech Stack

- `App/Views/Media/MediaDestinationViews.swift` 的 `MediaMangaView`（`horizontalPager` / `verticalScroll` 均用 `CachedRemoteImage` 显示 `Image(uiImage:)`）。
- 滤镜作用于显示层（对 `uiImage` 或 SwiftUI 修饰符），不改 `CachedRemoteImage` 缓存/加载。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.7 漫画（滤镜缺失）
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B9
- `App/Views/Media/MediaDestinationViews.swift`

## Compatibility Boundary

- 不改 `CachedRemoteImage`/`MangaImageViewer`/章节目录/自动滚动/横向分页。
- 默认「正常」，滤镜为新增选择；竖向/横向两模式均生效。
- 不影响放大查看器（`MangaImageViewer` 不套滤镜，或后续再说）。

## TDD Route

- Mode: off / Decision: skipped / Strict authority: not applicable
- Test posture: post-change regression（build + `testMediaMangaDispatch`；滤镜纯函数可单测）
- Verification: `xcodegen generate && xcodebuild build`；`swift test --filter ComicFilter`；`xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testMediaMangaDispatch`。

## Tasks

### B9-1：滤镜纯函数（Core 或 App 内工具）
- 新增可测函数（放 `App/` 或 `Sources/LegadoCore/` 若可）：
```swift
enum ComicFilter {
    static func apply(_ image: UIImage, mode: Int) -> UIImage {
        switch mode {
        case 1: // 灰度
            let f = CIFilter(name: "CIPhotoEffectMono"), ... return 处理后图
        case 2: // EInk 高对比黑白
            let f = CIFilter(name: "CIColorControls"), contrast 大幅提升 + CIPhotoEffectNoir
        case 3: // 护眼柔和
            let f = CIFilter(name: "CIColorControls"), saturation 降低/亮度微调
        default: return image
        }
    }
}
```
（用 CoreImage `CIContext` 渲染；失败回退原图。）
- `Tests/LegadoCoreTests/ComicFilterTests.swift`：模式 0 返回原图（或同尺寸）；模式 1 输出非空；灰度图各通道趋于相等（可用采样断言）；异常输入不崩。

### B9-2：UI 接入
- `MediaMangaView` 加 `@AppStorage("manga_color_filter") private var colorFilter = 0`（0 正常/1 灰度/2 EInk/3 护眼）。
- `horizontalPager` 与 `verticalScroll` 中 success 的 `Image(uiImage:)` 改为 `Image(uiImage: ComicFilter.apply(ui, mode: colorFilter))`。
- 工具栏（阅读方向 Picker 附近）加滤镜选择（`Menu` 或分段 `Picker`，`accessibilityLabel("色彩滤镜")`）。
- 保持放大查看器 `MangaImageViewer` 不套滤镜（非目标）。

## Risks / Rollback

- 单切片一次提交；滤镜只加在显示层，不动缓存。
- 滤镜频繁重渲染性能：`ComicFilter.apply` 对每张图每次渲染调用；可加轻量缓存（可选，v1 可不缓存，图片数量适中）。

## Retirement / Self-Review

- 无旧路径退役；默认「正常」。
- 不改 `CachedRemoteImage`/`MangaImageViewer`；复用 `goChapter`/自动滚动/横向分页。
