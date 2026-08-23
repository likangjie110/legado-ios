import Testing
import Foundation
@testable import LegadoCore

/// 本地密码锁（LocalPassword）
@MainActor
struct LocalPasswordTests {

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "uitest.lock.\(UUID().uuidString)")!
    }

    @Test func initiallyUnset() {
        let lock = LocalPassword(defaults: makeDefaults())
        #expect(lock.isSet == false)
        #expect(lock.verify("任意") == true) // 未设置视为通过
    }

    @Test func setAndVerify() {
        let lock = LocalPassword(defaults: makeDefaults())
        #expect(lock.set("密码123") == true)
        #expect(lock.isSet == true)
        #expect(lock.verify("密码123") == true)
        #expect(lock.verify("错误密码") == false)
    }

    @Test func emptyPasswordRejected() {
        let lock = LocalPassword(defaults: makeDefaults())
        #expect(lock.set("   ") == false)
        #expect(lock.isSet == false)
    }

    @Test func clearRemoves() {
        let lock = LocalPassword(defaults: makeDefaults())
        lock.set("abc")
        lock.clear()
        #expect(lock.isSet == false)
        #expect(lock.verify("abc") == true)
    }

    @Test func storageIsHashedNotPlain() {
        let defaults = makeDefaults()
        let lock = LocalPassword(defaults: defaults)
        lock.set("secret")
        let stored = defaults.string(forKey: "local_password_hash") ?? ""
        #expect(!stored.contains("secret"))
        #expect(stored == LocalPassword.hash("secret"))
        #expect(stored.count == 64) // SHA256 hex
    }

    @Test func hashDeterministic() {
        #expect(LocalPassword.hash("abc") == LocalPassword.hash("abc"))
        #expect(LocalPassword.hash("abc") != LocalPassword.hash("abd"))
    }
}
