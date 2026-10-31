import LegadoCore
import SwiftUI
import UIKit

struct ReaderChromeBar: View {
    struct Progress {
        let isScrollMode: Bool
        let mode: ReaderProgressMode
        let chapterIndex: Int
        let chapterCount: Int
        let globalPageOffset: Int
        let totalBookPages: Int
        let currentPage: Int
        let currentChapterPageCount: Int

        var label: String {
            if isScrollMode {
                return String(localized: "\(chapterIndex + 1)/\(max(chapterCount, 1)) 章 · 滚动")
            }
            switch mode {
            case .page:
                return String(localized: "\(globalPageOffset + currentPage + 1)/\(max(totalBookPages, 1)) 页")
            case .chapter:
                return String(
                    localized: "\(chapterIndex + 1)/\(max(chapterCount, 1)) 章 · \(currentPage + 1)/\(max(currentChapterPageCount, 1))")
            }
        }

        var accessibilityLabel: String {
            mode == .chapter ? String(localized: "章节进度") : String(localized: "页进度")
        }
    }

    struct Actions {
        let previousChapter: (() -> Void)?
        let nextChapter: (() -> Void)?
        let progressChanged: (Double) -> Void
        let progressCommitted: (Double) -> Void
        /// 撤销最近一次拖动跳转（nil 时不显示撤销入口）
        let undoProgress: (() -> Void)?
        let openTOC: (() -> Void)?
        let openSettings: () -> Void
        let toggleTTS: () -> Void
        let toggleBookmark: (() -> Void)?
        let toggleAutoPage: () -> Void
        let close: () -> Void
    }

    let theme: ReaderTheme
    let progress: Progress
    @Binding var progressModeRaw: Int
    @Binding var progressSlider: Double
    @Binding var isDraggingProgress: Bool
    @Binding var brightness: CGFloat
    let isBookmarked: Bool
    let isTTSPlaying: Bool
    let isAutoPaging: Bool
    /// 是否有可撤销的进度跳转
    let canUndoProgress: Bool
    let actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                if let previousChapter = actions.previousChapter {
                    Button(action: previousChapter) {
                        Image(systemName: "chevron.left")
                            .foregroundStyle(theme.textColor.opacity(0.8))
                    }
                    .accessibilityLabel("上一章")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(progress.label)
                            .font(.caption2)
                            .foregroundStyle(theme.textColor.opacity(0.7))
                        if canUndoProgress, let undoProgress = actions.undoProgress {
                            Button("撤销") { undoProgress() }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(ReaderTheme.tomatoRed)
                                .accessibilityLabel("撤销进度跳转")
                        }
                    }
                    Slider(
                        value: Binding(
                            get: { progressSlider },
                            set: { newValue in
                                progressSlider = newValue
                                actions.progressChanged(newValue)
                            }
                        ),
                        in: 0...1,
                        onEditingChanged: { editing in
                            isDraggingProgress = editing
                            if !editing {
                                actions.progressCommitted(progressSlider)
                            }
                        }
                    )
                    .tint(ReaderTheme.tomatoRed)
                    .accessibilityLabel(progress.accessibilityLabel)
                    .accessibilityIdentifier("reader-progress-slider")
                }
                if let nextChapter = actions.nextChapter {
                    Button(action: nextChapter) {
                        Image(systemName: "chevron.right")
                            .foregroundStyle(theme.textColor.opacity(0.8))
                    }
                    .accessibilityLabel("下一章")
                }
            }
            HStack(spacing: 12) {
                Picker("进度", selection: $progressModeRaw) {
                    Text("按页").tag(0)
                    Text("按章").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 160)
                Spacer()
                Image(systemName: "sun.min")
                    .font(.caption)
                    .foregroundStyle(theme.textColor.opacity(0.7))
                Slider(value: $brightness, in: 0.2...1.0)
                    .frame(maxWidth: 120)
                    .tint(ReaderTheme.tomatoRed)
                    .onChange(of: brightness) { value in
                        UIScreen.main.brightness = value
                    }
                    .accessibilityLabel("亮度")
            }
            HStack(spacing: 4) {
                if let openTOC = actions.openTOC {
                    chromeButton(String(localized: "目录"), systemImage: "list.bullet", action: openTOC)
                }
                chromeButton("Aa", systemImage: "textformat.size", action: actions.openSettings)
                chromeButton(
                    String(localized: "听书"),
                    systemImage: isTTSPlaying ? "pause.circle" : "speaker.wave.2",
                    action: actions.toggleTTS
                )
                if let toggleBookmark = actions.toggleBookmark {
                    chromeButton(
                        String(localized: "书签"),
                        systemImage: isBookmarked ? "bookmark.fill" : "bookmark",
                        action: toggleBookmark
                    )
                }
                chromeButton(
                    isAutoPaging ? String(localized: "停自动") : String(localized: "自动"),
                    systemImage: isAutoPaging ? "pause.fill" : "play.fill",
                    action: actions.toggleAutoPage
                )
                Spacer()
                chromeButton(String(localized: "关闭"), systemImage: "xmark", action: actions.close)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
    }

    private func chromeButton(
        _ title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 17))
                Text(title)
                    .font(.caption2)
            }
            .foregroundStyle(theme.textColor.opacity(0.8))
            .frame(maxWidth: .infinity)
        }
        .accessibilityLabel(title)
    }
}

struct ReaderMoreMenu: View {
    let isAutoPaging: Bool
    let onToggleAutoPage: () -> Void
    let onChangeSource: (() -> Void)?
    let onDownloadAll: (() -> Void)?
    let onDownload: (() -> Void)?
    let replaceEnabled: Bool
    let onToggleReplace: (() -> Void)?
    let isBookmarked: Bool
    let onToggleBookmark: (() -> Void)?
    @Binding var themeIndex: Int
    @Binding var chineseModeRaw: Int

    var body: some View {
        Menu {
            Button(action: onToggleAutoPage) {
                Label(
                    isAutoPaging ? String(localized: "停止自动翻页") : String(localized: "开始自动翻页"),
                    systemImage: isAutoPaging ? "pause.circle" : "play.circle"
                )
            }
            if let onChangeSource {
                Button(action: onChangeSource) {
                    Label("换源", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            if let onDownloadAll {
                Button(action: onDownloadAll) {
                    Label("下载全书", systemImage: "arrow.down.circle")
                }
            }
            if let onDownload {
                Button(action: onDownload) {
                    Label("下载本章", systemImage: "arrow.down.circle")
                }
            }
            if let onToggleReplace {
                Button(action: onToggleReplace) {
                    Label(
                        replaceEnabled ? String(localized: "关闭替换净化") : String(localized: "开启替换净化"),
                        systemImage: replaceEnabled ? "checkmark.circle.fill" : "checkmark.circle"
                    )
                }
            }
            if let onToggleBookmark {
                Button(action: onToggleBookmark) {
                    Label(
                        isBookmarked ? String(localized: "移除书签") : String(localized: "添加书签"),
                        systemImage: isBookmarked ? "bookmark.fill" : "bookmark"
                    )
                }
            }
            Button {
                themeIndex = themeIndex == 3 ? 0 : 3
            } label: {
                Label(
                    themeIndex == 3 ? String(localized: "日间模式") : String(localized: "夜间模式"),
                    systemImage: themeIndex == 3 ? "sun.max" : "moon"
                )
            }
            ForEach(ChineseConvertMode.allCases, id: \.rawValue) { mode in
                Button {
                    chineseModeRaw = mode.rawValue
                } label: {
                    Label(
                        "繁简 · \(NSLocalizedString(mode.displayName, comment: ""))",
                        systemImage: chineseModeRaw == mode.rawValue ? "checkmark" : "character.textbox"
                    )
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("更多")
    }
}
