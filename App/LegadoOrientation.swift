import UIKit

/// 动态界面方向（B8 横竖屏锁定）：阅读器进入时按设置锁定方向，退出恢复系统默认。
enum LegadoOrientation {
    /// 当前方向掩码（AppDelegate 据此决定支持的界面方向）
    static var current: UIInterfaceOrientationMask = .allButUpsideDown

    /// 设置值 → 方向掩码（对齐 Android 方向策略子集）
    /// 0 自动 / 1 竖屏 / 2 横屏左 / 3 横屏右 / 4 竖屏+横屏左 / 5 竖屏+横屏右
    static func mask(for raw: Int) -> UIInterfaceOrientationMask {
        switch raw {
        case 1: return .portrait
        case 2: return .landscapeLeft
        case 3: return .landscapeRight
        case 4: return [.portrait, .landscapeLeft]
        case 5: return [.portrait, .landscapeRight]
        default: return .allButUpsideDown
        }
    }
}
