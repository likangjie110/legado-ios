import SwiftUI

/// 首启隐私与免责声明（等价 Android 启动流程的隐私协议确认）。
/// 同意后记录 UserDefaults，后续启动不再展示。
struct PrivacyAgreementView: View {
    let onAgree: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(String(localized: "免责声明"))
                        .font(.title3)
                        .bold()
                    Text(String(localized: "本应用不提供任何内容。所有书源、RSS 源、规则与书籍均由用户自行导入，其内容的合法性与可用性由用户自行判断并承担相应责任。"))
                        .font(.body)
                        .foregroundStyle(.secondary)
                    Text(String(localized: "音频书、视频等媒体内容同样由用户自有的书源提供，版权归原作者所有，请勿用于任何商业用途。"))
                        .font(.body)
                        .foregroundStyle(.secondary)

                    Text(String(localized: "隐私说明"))
                        .font(.title3)
                        .bold()
                    Text(String(localized: "本应用的数据（书架、书源、阅读记录、书签等）默认仅存储于本机及您自行配置的 WebDAV 备份位置，不上传至任何服务器；局域网 Web 服务仅在您主动开启时于同一网络内可访问。"))
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(String(localized: "隐私与免责声明"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "同意并继续")) { onAgree() }
                }
            }
        }
        .presentationDetents([.large])
    }
}
