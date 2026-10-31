import LegadoCore
import SwiftUI
import UIKit

/// 阅读设置面板（字号/行距/主题/亮度/常亮）
struct ReaderSettingsView: View {
    @Binding var fontSize: CGFloat
    @Binding var lineHeight: CGFloat
    @Binding var themeIndex: Int
    @Environment(\.dismiss) private var dismiss
    // P2-F：亮度与防熄屏（全局，非 Binding）
    @AppStorage("reader_keep_awake") private var keepAwake = false
    @AppStorage("reader_page_mode") private var pageMode = 0
    @AppStorage("reader_page_animation") private var pageAnimationRaw = 0
    @AppStorage("reader_progress_mode") private var progressModeRaw = 0
    @AppStorage("reader_tap_layout") private var tapLayoutRaw = 0
    @AppStorage("reader_auto_page_interval") private var autoPageInterval = ReaderAutoPager.defaultIntervalSeconds
    @AppStorage("reader_volume_page_turn") private var volumePageTurn = false
    @AppStorage("reader_orientation") private var readerOrientation = 0
    @AppStorage("reader_chinese_mode") private var chineseModeRaw = 0
    @AppStorage("reader_show_global_progress") private var showGlobalProgress = true
    /// 朗读联动自动翻页（默认开启）
    @AppStorage("reader_tts_follow") private var ttsFollow = true
    @AppStorage("reader_page_margin") private var pageMargin = 20.0
    @AppStorage("reader_paragraph_spacing") private var paragraphSpacing = 0.0
    @AppStorage("reader_font_design") private var fontDesignRaw = 0
    /// 九宫格每格动作（JSON；空串即默认）
    @AppStorage("reader_tap_actions") private var tapActionsRaw = ""
    @State private var brightness: CGFloat = {
        UIScreen.main.brightness
    }()

    var body: some View {
        NavigationStack {
            Form {
                Section("布局方案") {
                    NavigationLink {
                        ReaderLayoutSettingsView(
                            fontSize: $fontSize,
                            lineHeight: $lineHeight,
                            themeIndex: $themeIndex
                        )
                    } label: {
                        Label("管理布局方案", systemImage: "rectangle.grid.1x2")
                    }
                }
                Section("字号 \(Int(fontSize))") {
                    // P2-F：快捷预设
                    HStack(spacing: 12) {
                        ForEach(
                            [
                                (14, String(localized: "小")), (18, String(localized: "中")), (22, String(localized: "大")),
                                (26, String(localized: "特大")),
                            ], id: \.0
                        ) { size, label in
                            Button {
                                fontSize = CGFloat(size)
                            } label: {
                                Text(label)
                                    .font(.system(size: CGFloat(size) * 0.6))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        Int(fontSize) == size ? Color.accentColor.opacity(0.2) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    Slider(value: $fontSize, in: 12...30, step: 1) {
                        Text("字号")
                    } minimumValueLabel: {
                        Text("A").font(.system(size: 12))
                    } maximumValueLabel: {
                        Text("A").font(.system(size: 20))
                    }
                }
                Section("行距") {
                    Slider(value: $lineHeight, in: 1.2...2.2, step: 0.1) {
                        Text("行距")
                    } minimumValueLabel: {
                        Text("紧")
                    } maximumValueLabel: {
                        Text("松")
                    }
                }
                Section("页边距 \(Int(pageMargin))") {
                    Slider(value: $pageMargin, in: 10...40, step: 2) {
                        Text("页边距")
                    } minimumValueLabel: {
                        Text("窄")
                    } maximumValueLabel: {
                        Text("宽")
                    }
                }
                Section("段距 \(Int(paragraphSpacing))") {
                    Slider(value: $paragraphSpacing, in: 0...20, step: 1) {
                        Text("段距")
                    } minimumValueLabel: {
                        Text("紧凑")
                    } maximumValueLabel: {
                        Text("宽松")
                    }
                }
                Section("字体") {
                    Picker("字体", selection: $fontDesignRaw) {
                        Text("默认").tag(0)
                        Text("衬线").tag(1)
                        Text("等宽").tag(2)
                        Text("宋体").tag(3)
                        Text("楷体").tag(4)
                    }
                    .pickerStyle(.segmented)
                }
                Section("翻页模式") {
                    Picker("翻页", selection: $pageMode) {
                        Text("横向翻页").tag(0)
                        Text("上下滚动").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("翻页模式")
                    Toggle("音量键翻页", isOn: $volumePageTurn)
                }
                Section("方向") {
                    Picker("方向", selection: $readerOrientation) {
                        Text("自动").tag(0)
                        Text("竖屏").tag(1)
                        Text("横屏左").tag(2)
                        Text("横屏右").tag(3)
                        Text("竖屏+横屏左").tag(4)
                        Text("竖屏+横屏右").tag(5)
                    }
                    .accessibilityLabel("阅读方向")
                }
                Section("翻页动画") {
                    Picker("动画", selection: $pageAnimationRaw) {
                        Text("滑动").tag(0)
                        Text("覆盖").tag(1)
                        Text("无动画").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("翻页动画")
                }
                Section("进度条") {
                    Picker("进度", selection: $progressModeRaw) {
                        Text("按页").tag(0)
                        Text("按章").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                Section("点击区域") {
                    Picker("布局", selection: $tapLayoutRaw) {
                        Text("左中右三列").tag(0)
                        Text("九宫格").tag(1)
                    }
                    .pickerStyle(.segmented)
                    if tapLayoutRaw == 1 {
                        ReaderTapActionsEditor(
                            actions: ReaderTapActions.decode(tapActionsRaw)
                        ) { updated in
                            tapActionsRaw = updated.encoded()
                        }
                        Text("九宫格可逐格配置动作；点击已展开的菜单会先收起菜单。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("左：上一页 · 中：菜单/进度 · 右：下一页")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("繁简转换") {
                    Picker("繁简", selection: $chineseModeRaw) {
                        ForEach(ChineseConvertMode.allCases, id: \.rawValue) { mode in
                            Text(NSLocalizedString(mode.displayName, comment: "")).tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("繁简转换")
                }
                Section("自动翻页间隔 \(Int(ReaderAutoPager.clampInterval(autoPageInterval))) 秒") {
                    HStack(spacing: 8) {
                        ForEach(ReaderAutoPager.presets, id: \.self) { sec in
                            Button {
                                autoPageInterval = sec
                            } label: {
                                Text("\(Int(sec))s")
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        Int(autoPageInterval) == Int(sec)
                                            ? Color.accentColor.opacity(0.2) : Color.clear,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Slider(
                        value: Binding(
                            get: { ReaderAutoPager.clampInterval(autoPageInterval) },
                            set: { autoPageInterval = ReaderAutoPager.clampInterval($0) }
                        ),
                        in: ReaderAutoPager.minIntervalSeconds...ReaderAutoPager.maxIntervalSeconds,
                        step: 1
                    )
                    Text("阅读页点 ▶ 开始；手动翻页或滑动会停止")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Section("朗读") {
                    Toggle("朗读时自动翻页", isOn: $ttsFollow)
                    Text("关闭后仍会高亮当前朗读句，但不会自动切换到其他页。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Section("主题") {
                    HStack(spacing: 16) {
                        ForEach(ReaderTheme.all) { t in
                            Button {
                                themeIndex = t.id
                            } label: {
                                Circle()
                                    .fill(t.background)
                                    .frame(width: 40, height: 40)
                                    .overlay(
                                        Circle().stroke(
                                            t.id == themeIndex ? Color.accentColor : Color.gray.opacity(0.3),
                                            lineWidth: t.id == themeIndex ? 3 : 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                // P2-F：亮度与防熄屏
                Section(String(format: NSLocalizedString("亮度 %lld%%", comment: ""), Int(brightness * 100))) {
                    Slider(value: $brightness, in: 0.2...1.0) {
                        Text("亮度")
                    } minimumValueLabel: {
                        Image(systemName: "sun.min")
                    } maximumValueLabel: {
                        Image(systemName: "sun.max")
                    }
                    .onChange(of: brightness) { value in
                        UIScreen.main.brightness = value
                    }
                }
                Section {
                    Toggle("左下角显示全书进度", isOn: $showGlobalProgress)
                    Toggle("阅读时保持屏幕常亮", isOn: $keepAwake)
                        .onChange(of: keepAwake) { on in
                            UIApplication.shared.isIdleTimerDisabled = on
                        }
                } footer: {
                    Text("开启后阅读期间屏幕不会自动熄灭，离开阅读器自动恢复。")
                }
            }
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
