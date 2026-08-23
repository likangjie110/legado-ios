import SwiftUI
import UIKit

/// 验证码输入弹窗（等价 Android VerificationCodeActivity 的轻量版）。
/// 展示一张验证码图片（外部提供或本地 mock 生成）+ 输入框 + 确定/取消。
/// 输入通过 `onSubmit` 交给外部校验/重试；本视图只负责展示与回填。
struct VerificationCodeView: View {
    /// 输入回调：把用户输入交给外部去校验/重试
    var onSubmit: (String) -> Void
    /// 取消回调
    var onCancel: () -> Void

    @State private var input = ""
    @State private var image: UIImage

    init(image: UIImage? = nil, onSubmit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.onSubmit = onSubmit
        self.onCancel = onCancel
        let mock = VerificationCodeView.mockCaptcha()
        _image = State(initialValue: image ?? mock.image)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 88)
                    .cornerRadius(8)
                    .padding(.horizontal, 24)
                TextField("输入验证码", text: $input)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 24)
                HStack(spacing: 16) {
                    Button("取消", action: onCancel)
                        .buttonStyle(.bordered)
                    Button("确定") {
                        onSubmit(input.trimmingCharacters(in: .whitespaces))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.bottom, 8)
            }
            .navigationTitle("验证码")
            .navigationBarTitleDisplayMode(.inline)
            .padding(.top, 8)
        }
        .presentationDetents([.medium])
    }

    /// 本地生成一个 4 位随机字母数字验证码图，并返回答案（可测试/可模拟器验证）。
    /// 用 CoreGraphics（UIGraphicsImageRenderer）+ UIKit 绘制字符与干扰线。
    static func mockCaptcha() -> (image: UIImage, answer: String) {
        let chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        let answer = String((0..<4).map { _ in chars.randomElement()! })
        let size = CGSize(width: 140, height: 52)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            // 背景
            UIColor(white: 0.96, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            // 干扰线
            for _ in 0..<5 {
                let r = CGFloat.random(in: 0...1)
                let g = CGFloat.random(in: 0...1)
                let b = CGFloat.random(in: 0...1)
                cg.setStrokeColor(UIColor(red: r, green: g, blue: b, alpha: 0.4).cgColor)
                cg.setLineWidth(1)
                cg.move(to: CGPoint(x: CGFloat.random(in: 0...size.width),
                                    y: CGFloat.random(in: 0...size.height)))
                cg.addLine(to: CGPoint(x: CGFloat.random(in: 0...size.width),
                                       y: CGFloat.random(in: 0...size.height)))
                cg.strokePath()
            }
            // 字符（干扰点 + 主体文字）
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 30, weight: .bold),
                .foregroundColor: UIColor(red: .random(in: 0...0.6),
                                          green: .random(in: 0...0.6),
                                          blue: .random(in: 0...0.6),
                                          alpha: 1)
            ]
            let ns = answer as NSString
            let textSize = ns.size(withAttributes: attrs)
            ns.draw(at: CGPoint(x: (size.width - textSize.width) / 2,
                                y: (size.height - textSize.height) / 2),
                    withAttributes: attrs)
        }
        return (image, answer)
    }
}
