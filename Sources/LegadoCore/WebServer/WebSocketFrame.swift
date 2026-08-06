import Foundation
import CryptoKit

/// RFC6455 WebSocket 帧编解码（纯逻辑可测）。
public struct WebSocketFrame: Equatable {
    /// 1=text, 8=close, 9=ping, 10=pong
    public var opcode: UInt8
    public var payload: Data
    public var fin: Bool

    public init(opcode: UInt8, payload: Data, fin: Bool = true) {
        self.opcode = opcode
        self.payload = payload
        self.fin = fin
    }

    /// 编码（服务端 → 客户端，不掩码）
    public func encode() -> Data {
        var out = Data()
        let b0 = (fin ? 0x80 : 0) | (opcode & 0x0F)
        out.append(UInt8(b0))
        let len = payload.count
        if len < 126 {
            out.append(UInt8(len))
        } else if len <= 0xFFFF {
            out.append(126)
            out.append(UInt8((len >> 8) & 0xFF))
            out.append(UInt8(len & 0xFF))
        } else {
            out.append(127)
            var big = UInt64(len).bigEndian
            withUnsafeBytes(of: &big) { out.append(contentsOf: $0) }
        }
        out.append(payload)
        return out
    }

    /// 解析（客户端 → 服务端，带掩码）；返回帧与消耗字节数
    public static func parse(_ data: Data) -> (frame: WebSocketFrame, consumed: Int)? {
        guard data.count >= 2 else { return nil }
        let b0 = data[data.startIndex]
        let b1 = data[data.startIndex + 1]
        let fin = (b0 & 0x80) != 0
        let opcode = b0 & 0x0F
        let masked = (b1 & 0x80) != 0
        var len = Int(b1 & 0x7F)
        var offset = 2
        if len == 126 {
            guard data.count >= 4 else { return nil }
            len = Int(data[data.startIndex + 2]) << 8 | Int(data[data.startIndex + 3])
            offset = 4
        } else if len == 127 {
            guard data.count >= 10 else { return nil }
            var big: UInt64 = 0
            for i in 0..<8 {
                big = (big << 8) | UInt64(data[data.startIndex + 2 + i])
            }
            len = Int(big)
            offset = 10
        }
        var maskKey: [UInt8] = []
        if masked {
            guard data.count >= offset + 4 else { return nil }
            for i in 0..<4 {
                maskKey.append(data[data.startIndex + offset + i])
            }
            offset += 4
        }
        guard data.count >= offset + len else { return nil }
        var payload = Data(data[data.startIndex + offset..<data.startIndex + offset + len])
        if masked {
            for i in payload.indices {
                payload[i] ^= maskKey[i % 4]
            }
        }
        return (WebSocketFrame(opcode: opcode, payload: payload, fin: fin), offset + len)
    }

    /// WebSocket 握手 Accept（RFC6455）
    public static func acceptKey(for clientKey: String) -> String {
        let magic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let hash = Insecure.SHA1.hash(data: Data((clientKey + magic).utf8))
        return Data(hash).base64EncodedString()
    }
}
