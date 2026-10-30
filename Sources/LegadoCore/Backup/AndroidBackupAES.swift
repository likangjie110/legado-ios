import Foundation
import CommonCrypto
import CryptoKit

/// Android 备份 AES（移植 `BackupAES.kt`：hutool AES，AES/ECB/PKCS7）。
/// 密钥 = MD5(密码或空) 十六进制串前 16 字符的 ASCII 字节。
public enum AndroidBackupAES {

    /// 密钥派生
    public static func key(password: String) -> Data {
        let md5 = Insecure.MD5.hash(data: Data(password.utf8))
        let hex = md5.map { String(format: "%02x", $0) }.joined()
        return Data(hex.prefix(16).utf8)
    }

    /// 解密（AES-ECB PKCS7，CommonCrypto）
    public static func decrypt(_ data: Data, password: String) -> Data? {
        decrypt(data, key: key(password: password))
    }

    public static func decrypt(_ data: Data, key: Data) -> Data? {
        let bufferSize = data.count + kCCBlockSizeAES128
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        var decrypted = 0
        let status = key.withUnsafeBytes { keyPtr in
            data.withUnsafeBytes { dataPtr in
                CCCrypt(
                    CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                    CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                    keyPtr.baseAddress, key.count, nil,
                    dataPtr.baseAddress, data.count,
                    &buffer, bufferSize, &decrypted
                )
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(buffer.prefix(decrypted))
    }

    /// 加密（测试/导出用）
    public static func encrypt(_ data: Data, key: Data) -> Data? {
        let bufferSize = data.count + kCCBlockSizeAES128
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        var encrypted = 0
        let status = key.withUnsafeBytes { keyPtr in
            data.withUnsafeBytes { dataPtr in
                CCCrypt(
                    CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                    CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                    keyPtr.baseAddress, key.count, nil,
                    dataPtr.baseAddress, data.count,
                    &buffer, bufferSize, &encrypted
                )
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(buffer.prefix(encrypted))
    }
}
