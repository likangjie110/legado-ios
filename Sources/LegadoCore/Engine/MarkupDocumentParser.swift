import Foundation
import Fuzi

/// Fuzi 的 string/data 便捷构造器会将临时缓冲指针带出作用域。
/// 在缓冲有效期间同步完成 libxml2 解析，避免优化构建中读取已释放的内存。
enum MarkupDocumentParser {
    static func xml(_ text: String) throws -> Fuzi.XMLDocument {
        try withUTF8Buffer(text) { try Fuzi.XMLDocument(buffer: $0) }
    }

    static func html(_ text: String) throws -> Fuzi.HTMLDocument {
        try withUTF8Buffer(text) { try Fuzi.HTMLDocument(buffer: $0) }
    }

    private static func withUTF8Buffer<T>(_ text: String,
        parse: (UnsafeBufferPointer<CChar>) throws -> T) throws -> T {
        guard text.utf8.count <= Int32.max else { throw CocoaError(.fileReadTooLarge) }
        return try text.utf8CString.withUnsafeBufferPointer { buffer in
            // libxml2 的长度不含结尾 NUL；指针不能离开这个闭包。
            try parse(UnsafeBufferPointer(start: buffer.baseAddress, count: buffer.count - 1))
        }
    }
}
