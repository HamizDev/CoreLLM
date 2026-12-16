import SwiftUI
import UIKit

/// 极简现代 AI 主题色系（参考 Gemini / ChatGPT 设计语言）：
/// 完整适配系统浅色 / 暗黑模式，默认跟随系统外观自动切换。
enum Theme {
    static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? dark : light
        })
    }

    // 中性纯色画布：浅色为纯净白，暗黑为深邃炭黑
    static let bg = dynamic(light: UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
                            dark: UIColor(red: 0.047, green: 0.051, blue: 0.063, alpha: 1))
    static let bgTop = dynamic(light: UIColor(red: 0.988, green: 0.990, blue: 0.996, alpha: 1),
                               dark: UIColor(red: 0.035, green: 0.039, blue: 0.047, alpha: 1))
    static let bgElevated = dynamic(light: UIColor(red: 0.953, green: 0.957, blue: 0.969, alpha: 1),
                                    dark: UIColor(red: 0.094, green: 0.102, blue: 0.122, alpha: 1))

    // 主强调色（Gemini 蓝 / 靛紫），保留原属性名以无缝联动全应用视图
    static let mint = dynamic(light: UIColor(red: 0.145, green: 0.388, blue: 0.922, alpha: 1),
                              dark: UIColor(red: 0.357, green: 0.608, blue: 1.000, alpha: 1))
    static let cyan = dynamic(light: UIColor(red: 0.388, green: 0.357, blue: 0.960, alpha: 1),
                              dark: UIColor(red: 0.608, green: 0.549, blue: 1.000, alpha: 1))
    static let amber = dynamic(light: UIColor(red: 0.80, green: 0.46, blue: 0.04, alpha: 1),
                               dark: UIColor(red: 0.98, green: 0.74, blue: 0.36, alpha: 1))
    static let red = dynamic(light: UIColor(red: 0.84, green: 0.18, blue: 0.22, alpha: 1),
                             dark: UIColor(red: 0.98, green: 0.45, blue: 0.47, alpha: 1))

    // 高对比度中性文本色阶
    static let textPrimary = dynamic(light: UIColor(red: 0.063, green: 0.071, blue: 0.086, alpha: 1),
                                     dark: UIColor(red: 0.945, green: 0.953, blue: 0.969, alpha: 1))
    static let textSecondary = dynamic(light: UIColor(red: 0.294, green: 0.322, blue: 0.376, alpha: 1),
                                       dark: UIColor(red: 0.604, green: 0.639, blue: 0.698, alpha: 1))
    static let textTertiary = dynamic(light: UIColor(red: 0.482, green: 0.510, blue: 0.565, alpha: 1),
                                      dark: UIColor(red: 0.408, green: 0.443, blue: 0.510, alpha: 1))

    // 细边框与卡片层
    static let hairline = dynamic(light: UIColor.black.withAlphaComponent(0.08),
                                  dark: UIColor.white.withAlphaComponent(0.09))
    static let card = dynamic(light: UIColor(red: 0.965, green: 0.969, blue: 0.978, alpha: 1),
                              dark: UIColor.white.withAlphaComponent(0.045))

    // ChatGPT / Gemini 风格用户气泡（高可读中性底色）
    static let userBubble = dynamic(light: UIColor(red: 0.933, green: 0.949, blue: 0.976, alpha: 1),
                                    dark: UIColor(red: 0.122, green: 0.141, blue: 0.188, alpha: 1))
    static let userBubbleText = dynamic(light: UIColor(red: 0.063, green: 0.071, blue: 0.086, alpha: 1),
                                        dark: UIColor(red: 0.957, green: 0.965, blue: 0.980, alpha: 1))

    /// 自适应浅色叠加层：暗黑模式为白色微透明，浅色模式为深灰微透明。
    static func dynamicWhite(_ opacity: Double) -> Color {
        Color(uiColor: UIColor { trait in
            if trait.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(CGFloat(opacity))
            }
            return UIColor.black.withAlphaComponent(CGFloat(min(0.85, opacity * 0.85)))
        })
    }

    /// 自适应暗色叠加层：暗黑模式为黑色叠加，浅色模式为柔和浅灰底（适合输入框/代码块）。
    static func dynamicBlack(_ opacity: Double) -> Color {
        Color(uiColor: UIColor { trait in
            if trait.userInterfaceStyle == .dark {
                return UIColor.black.withAlphaComponent(CGFloat(opacity))
            }
            return UIColor.black.withAlphaComponent(CGFloat(opacity * 0.20))
        })
    }

    static let accentGradient = LinearGradient(
        colors: [mint, cyan],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let bgGradient = LinearGradient(
        colors: [bgTop, bg, bg],
        startPoint: .top,
        endPoint: .bottom
    )
}

struct CardBackground: ViewModifier {
    var radius: CGFloat = 20
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .stroke(Theme.hairline, lineWidth: 1)
                    )
            )
    }
}

extension View {
    func card(radius: CGFloat = 20, padding: CGFloat = 16) -> some View {
        modifier(CardBackground(radius: radius, padding: padding))
    }
}
