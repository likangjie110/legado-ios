import Foundation

/// 大文件 TXT 分段读取（对齐 Android TextFile 的字节偏移 + FileChannel 读取）。
/// chapter.start/end 为原文件字节偏移，按字节区间读取并解码。
public enum TextFileReader {

    /// 读取指定字节区间；尾章可省略 endByte 读至 EOF，兼容旧索引中偏短的尾章 end。
    public static func read(url: URL, charset: String?, startByte: Int64, endByte: Int64?) -> String {
        guard startByte >= 0, endByte.map({ $0 >= startByte }) ?? true else { return "" }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        do {
            let fileEnd = try handle.seekToEnd()
            guard fileEnd <= UInt64(Int64.max) else { return "" }
            let end = min(endByte ?? Int64(fileEnd), Int64(fileEnd))
            let length = end - startByte
            guard length > 0, length < Int64.max else { return "" }
            try handle.seek(toOffset: UInt64(startByte))
            let data = try handle.read(upToCount: Int(length)) ?? Data()
            return decode(data, charset: charset)
        } catch {
            return ""
        }
    }

    private static func decode(_ data: Data, charset: String?) -> String {
        if let charset, !charset.isEmpty {
            let name = charset.lowercased()
            if name == "utf-8" || name == "utf8" || name == "utf_8" {
                return String(data: data, encoding: .utf8) ?? ""
            }
            if let encoding = TextDecoder.encodingForIANA(charset),
               let s = String(data: data, encoding: encoding) {
                return s
            }
            // GBK 别名
            if name == "gbk" || name == "gb2312" || name == "gb_2312" || name == "gb18030" {
                if let gbk = TextDecoder.encodingForIANA("GBK"),
                   let s = String(data: data, encoding: gbk) {
                    return s
                }
            }
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
