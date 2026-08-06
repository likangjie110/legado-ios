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
        let encoding = detectEncoding(data)
        var text: String
        switch encoding {
        case .utf16LittleEndian, .utf16BigEndian, .unicode:
            text = String(data: data, encoding: encoding) ?? ""
            if text.first == "\u{FEFF}" { text.removeFirst() }
        case .utf8:
            text = String(data: data, encoding: .utf8) ?? ""
            if data.starts(with: [0xEF, 0xBB, 0xBF]), text.hasPrefix("\u{FEFF}") {
                text.removeFirst()
            }
        default:
            text = String(data: data, encoding: encoding) ?? ""
        }
        return text
    }

    /// IANA 字符集名 → String.Encoding
    public static func encodingForIANA(_ name: String) -> String.Encoding? {
        let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }
}
