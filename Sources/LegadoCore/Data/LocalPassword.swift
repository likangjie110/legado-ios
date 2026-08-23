import Foundation
import CryptoKit

/// 本地密码（等价 Android「其他设置 → 本地密码」v1）：SHA256 摘要存储 + 验证。
/// 纯逻辑可测（可注入 UserDefaults suite）。
@MainActor
public final class LocalPassword {
    private let defaults: UserDefaults
    private static let hashKey = "local_password_hash"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 是否已设置密码
    public var isSet: Bool {
        !(defaults.string(forKey: Self.hashKey) ?? "").isEmpty
    }

    /// 设置/修改密码（空密码拒绝）。
    @discardableResult
    public func set(_ password: String) -> Bool {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        defaults.set(Self.hash(trimmed), forKey: Self.hashKey)
        return true
    }

    /// 验证密码（未设置时视为通过）。
    public func verify(_ password: String) -> Bool {
        guard let stored = defaults.string(forKey: Self.hashKey), !stored.isEmpty else { return true }
        return stored == Self.hash(password.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 清除密码。
    public func clear() {
        defaults.removeObject(forKey: Self.hashKey)
    }

    /// SHA256 十六进制摘要（不存明文）。
    static func hash(_ s: String) -> String {
        let digest = SHA256.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
