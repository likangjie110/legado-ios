import Foundation

/// 阅读繁简转换模式（对齐 Android `chineseConverterType`：0 关闭 / 1 繁→简 / 2 简→繁）。
public enum ChineseConvertMode: Int, CaseIterable, Equatable, Sendable {
    case none = 0
    case traditionalToSimplified = 1
    case simplifiedToTraditional = 2

    public var displayName: String {
        switch self {
        case .none: return "原文"
        case .traditionalToSimplified: return "繁→简"
        case .simplifiedToTraditional: return "简→繁"
        }
    }
}

/// 繁简转换（OpenCC 字符级字典，懒加载）。
public enum ChineseConverter {
    private static let lock = NSLock()
    private static var s2tMap: [Character: Character]?
    private static var t2sMap: [Character: Character]?

    /// 按模式转换全文；`none` 原样返回。
    public static func convert(_ text: String, mode: ChineseConvertMode) -> String {
        switch mode {
        case .none: return text
        case .traditionalToSimplified: return apply(text, map: t2s())
        case .simplifiedToTraditional: return apply(text, map: s2t())
        }
    }

    /// 供测试注入映射。
    public static func convert(
        _ text: String,
        map: [Character: Character]
    ) -> String {
        apply(text, map: map)
    }

    /// 测试用：预加载字典（验证资源可解析）。
    public static func preload() {
        _ = s2t()
        _ = t2s()
    }

    /// 测试用：字典条目数。
    public static func mapCount(mode: ChineseConvertMode) -> Int {
        switch mode {
        case .none: return 0
        case .traditionalToSimplified: return t2s().count
        case .simplifiedToTraditional: return s2t().count
        }
    }

    private static func apply(_ text: String, map: [Character: Character]) -> String {
        guard !map.isEmpty, !text.isEmpty else { return text }
        var out = String()
        out.reserveCapacity(text.count)
        for ch in text {
            out.append(map[ch] ?? ch)
        }
        return out
    }

    private static func s2t() -> [Character: Character] {
        lock.lock(); defer { lock.unlock() }
        if let s2tMap { return s2tMap }
        let m = loadMap(resource: "chinese-s2t")
        s2tMap = m
        return m
    }

    private static func t2s() -> [Character: Character] {
        lock.lock(); defer { lock.unlock() }
        if let t2sMap { return t2sMap }
        let m = loadMap(resource: "chinese-t2s")
        t2sMap = m
        return m
    }

    private static func loadMap(resource: String) -> [Character: Character] {
        guard let url = resolveResourceURL(resource),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String]
        else {
            return [:]
        }
        var map: [Character: Character] = [:]
        map.reserveCapacity(dict.count)
        for (k, v) in dict {
            guard let kc = k.first, let vc = v.first else { continue }
            map[kc] = vc
        }
        return map
    }

    private static func resolveResourceURL(_ resource: String) -> URL? {
        if let u = Bundle.module.url(forResource: resource, withExtension: "json") { return u }
        if let u = Bundle.main.url(forResource: resource, withExtension: "json") { return u }
        // Xcode 将 SPM 资源放入 *.bundle；遍历已加载 bundle 兜底
        for b in Bundle.allBundles + Bundle.allFrameworks {
            if let u = b.url(forResource: resource, withExtension: "json") { return u }
        }
        // 主 App 内嵌 LegadoCore_LegadoCore.bundle
        if let nested = Bundle.main.url(forResource: "LegadoCore_LegadoCore", withExtension: "bundle"),
           let b = Bundle(url: nested),
           let u = b.url(forResource: resource, withExtension: "json") {
            return u
        }
        return nil
    }
}
