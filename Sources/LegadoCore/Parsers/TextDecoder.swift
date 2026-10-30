import Foundation

/// 文本编码探测与解码（移植 Android `EncodingDetect`/`Utf8BomUtils` 语义）。
public enum TextDecoder {

    /// 探测编码：BOM > 严格 UTF-8 > GBK/GB18030 > UTF-16 > 宽松 UTF-8
    public static func detectEncoding(_ data: Data) -> String.Encoding {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return .utf8 }
        if data.starts(with: [0xFF, 0xFE]) { return .utf16LittleEndian }
        if data.starts(with: [0xFE, 0xFF]) { return .utf16BigEndian }
        if String(data: data, encoding: .utf8) != nil { return .utf8 }
        if let gbk = encodingForIANA("GBK"), String(data: data, encoding: gbk) != nil {
            return gbk
        }
        if let gb18030 = encodingForIANA("GB18030"), String(data: data, encoding: gb18030) != nil {
            return gb18030
        }
        if let utf16 = String(data: data, encoding: .utf16LittleEndian), utf16.count > 0 {
            _ = utf16
            return .utf16LittleEndian
        }
        return .utf8
    }

    /// 解码（UTF-8/UTF-16 会剥离 BOM）
    public static func decode(_ data: Data) -> String {
        decode(data, encoding: detectEncoding(data))
    }

    /// 解码并返回所用编码
    public static func decodeWithEncoding(_ data: Data) -> (text: String, encoding: String.Encoding) {
        let encoding = detectEncoding(data)
        return (decode(data, encoding: encoding), encoding)
    }

    /// BOM 字节数（0/2/3）。解码会剥离 BOM，按原文件字节偏移回读章节时需要把这段补回。
    public static func bomLength(_ data: Data) -> Int {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return 3 }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return 2 }
        return 0
    }

    /// IANA 字符集名 → String.Encoding
    public static func encodingForIANA(_ name: String) -> String.Encoding? {
        let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    // MARK: - 私有

    private static func decode(_ data: Data, encoding: String.Encoding) -> String {
        switch encoding {
        case .utf16LittleEndian, .utf16BigEndian, .unicode:
            var text = String(data: data, encoding: encoding) ?? ""
            if text.first == "\u{FEFF}" { text.removeFirst() }
            return text
        case .utf8:
            var text = String(data: data, encoding: .utf8) ?? ""
            if data.starts(with: [0xEF, 0xBB, 0xBF]), text.hasPrefix("\u{FEFF}") {
                text.removeFirst()
            }
            return text
        default:
            return String(data: data, encoding: encoding) ?? ""
        }
    }
}
