import SwiftUI

/// 阅读主题（背景/文字色）
struct ReaderTheme: Identifiable {
    let id: Int
    let name: String
    let background: Color
    let textColor: Color

    static let all: [ReaderTheme] = [
        ReaderTheme(id: 0, name: "白纸", background: Color(white: 0.98), textColor: .black),
        ReaderTheme(id: 1, name: "羊皮纸",
                    background: Color(red: 0.96, green: 0.93, blue: 0.87),
                    textColor: Color(red: 0.25, green: 0.20, blue: 0.15)),
        ReaderTheme(id: 2, name: "护眼绿",
                    background: Color(red: 0.90, green: 0.96, blue: 0.90),
                    textColor: .black),
        ReaderTheme(id: 3, name: "夜间", background: Color(white: 0.09), textColor: Color(white: 0.85)),
    ]
}
