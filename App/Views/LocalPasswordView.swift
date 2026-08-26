import SwiftUI
import LegadoCore

/// 本地密码设置（等价 Android「其他设置 → 本地密码」v1）：设置/修改/清除，SHA256 摘要存储。
struct LocalPasswordView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var current = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var message: String?

    var body: some View {
        Form {
            if container.localPassword.isSet {
                Section("验证当前密码") {
                    SecureField("当前密码", text: $current)
                }
            }
            Section(container.localPassword.isSet ? String(localized: "新密码") : String(localized: "设置密码")) {
                SecureField("新密码", text: $newPassword)
                SecureField("确认密码", text: $confirm)
            }
            Section {
                Button("保存") { save() }
                if container.localPassword.isSet {
                    Button("清除密码", role: .destructive) { clear() }
                }
            } footer: {
                Text("设置后启动 App 需输入密码。密码以摘要形式存储，无法找回。")
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .listTransparentBackground()
        .navigationTitle("本地密码")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save() {
        if container.localPassword.isSet {
            guard container.localPassword.verify(current) else {
                message = String(localized: "当前密码错误")
                return
            }
        }
        guard !newPassword.isEmpty else {
            message = String(localized: "密码不能为空")
            return
        }
        guard newPassword == confirm else {
            message = String(localized: "两次输入不一致")
            return
        }
        guard container.localPassword.set(newPassword) else {
            message = String(localized: "保存失败")
            return
        }
        message = String(localized: "密码已保存")
        current = ""
        newPassword = ""
        confirm = ""
    }

    private func clear() {
        container.localPassword.clear()
        message = String(localized: "已清除本地密码")
        current = ""
        newPassword = ""
        confirm = ""
    }
}

/// 启动锁屏（密码验证通过后关闭）。
struct LocalLockView: View {
    let onUnlock: () -> Void
    @EnvironmentObject private var container: AppContainer
    @State private var password = ""
    @State private var error = false

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("已锁定")
                    .font(.headline)
                SecureField("输入密码", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                    .autocorrectionDisabled()
                    .onSubmit { tryUnlock() }
                if error {
                    Text("密码错误")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Button("解锁") { tryUnlock() }
                    .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }

    private func tryUnlock() {
        if container.localPassword.verify(password) {
            onUnlock()
        } else {
            error = true
            password = ""
        }
    }
}
