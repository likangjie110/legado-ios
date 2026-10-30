import SwiftUI
import UIKit

/// 阅读主题（背景/文字色）
struct ReaderTheme: Identifiable {
    let id: Int
    let name: String
    let background: Color
    let textColor: Color

    /// 番茄红点缀（底部菜单高亮/进度滑杆）
    static let tomatoRed = Color(red: 0.91, green: 0.29, blue: 0.22)

    /// 极淡纸张噪点（羊皮纸/护眼绿用；静态生成一次，平铺）
    static let paperNoise: UIImage = {
        let side = 128.0
        let size = CGSize(width: side, height: side)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            for _ in 0..<700 {
                let x = CGFloat.random(in: 0..<side)
                let y = CGFloat.random(in: 0..<side)
                UIColor.black.withAlphaComponent(CGFloat.random(in: 0.02...0.06)).setFill()
                ctx.cgContext.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
    }()

    static let all: [ReaderTheme] = [
        ReaderTheme(id: 0, name: String(localized: "白纸"), background: Color(white: 0.98), textColor: .black),
        ReaderTheme(id: 1, name: String(localized: "羊皮纸"),
                    background: Color(red: 0.96, green: 0.93, blue: 0.87),
                    textColor: Color(red: 0.25, green: 0.20, blue: 0.15)),
        ReaderTheme(id: 2, name: String(localized: "护眼绿"),
                    background: Color(red: 0.90, green: 0.96, blue: 0.90),
                    textColor: .black),
        ReaderTheme(id: 3, name: String(localized: "夜间"), background: Color(white: 0.09), textColor: Color(white: 0.85)),
    ]
}
