import SwiftUI
import UIKit

/// 主题颜色：全部通过动态 UIColor 跟随系统/设置里的浅色/暗黑模式。
/// 暗黑模式背景为纯黑，浅色模式背景为纯白；文字、卡片、分隔线在两个模式下自动反转。
enum Theme {
    static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? dark : light
        })
    }

    static let bg = dynamic(light: .white,
                            dark: UIColor(red: 0, green: 0, blue: 0, alpha: 1))
    static let bgTop = dynamic(light: UIColor(red: 0.99, green: 0.995, blue: 1.0, alpha: 1),
                               dark: UIColor(red: 0, green: 0, blue: 0, alpha: 1))
    static let bgElevated = dynamic(light: UIColor(red: 0.945, green: 0.957, blue: 0.965, alpha: 1),
                                    dark: UIColor(red: 0.055, green: 0.065, blue: 0.072, alpha: 1))
    static let mint = dynamic(light: UIColor(red: 0.04, green: 0.61, blue: 0.53, alpha: 1),
                              dark: UIColor(red: 0.369, green: 0.918, blue: 0.831, alpha: 1))
    static let cyan = dynamic(light: UIColor(red: 0.07, green: 0.46, blue: 0.82, alpha: 1),
                              dark: UIColor(red: 0.361, green: 0.784, blue: 0.98, alpha: 1))
    static let amber = dynamic(light: UIColor(red: 0.78, green: 0.45, blue: 0.02, alpha: 1),
                               dark: UIColor(red: 0.98, green: 0.749, blue: 0.369, alpha: 1))
    static let red = dynamic(light: UIColor(red: 0.82, green: 0.16, blue: 0.16, alpha: 1),
                             dark: UIColor(red: 0.98, green: 0.443, blue: 0.443, alpha: 1))
    static let textPrimary = dynamic(light: UIColor(red: 0.06, green: 0.08, blue: 0.10, alpha: 1),
                                     dark: UIColor(red: 0.92, green: 0.95, blue: 0.96, alpha: 1))
    static let textSecondary = dynamic(light: UIColor(red: 0.30, green: 0.36, blue: 0.39, alpha: 1),
                                       dark: UIColor(red: 0.55, green: 0.63, blue: 0.66, alpha: 1))
    static let textTertiary = dynamic(light: UIColor(red: 0.48, green: 0.54, blue: 0.57, alpha: 1),
                                      dark: UIColor(red: 0.36, green: 0.43, blue: 0.46, alpha: 1))
    static let hairline = dynamic(light: UIColor.black.withAlphaComponent(0.10),
                                  dark: UIColor.white.withAlphaComponent(0.07))
    static let card = dynamic(light: UIColor.black.withAlphaComponent(0.035),
                              dark: UIColor.white.withAlphaComponent(0.038))

    /// 原 Color.white.opacity(x) 的自适应版本：暗黑模式为白色叠加，浅色模式自动反转为黑色叠加。
    static func dynamicWhite(_ opacity: Double) -> Color {
        Color(uiColor: UIColor { trait in
            if trait.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(CGFloat(opacity))
            }
            return UIColor.black.withAlphaComponent(CGFloat(min(0.9, opacity * 0.9)))
        })
    }

    /// 原 Color.black.opacity(x) 的自适应版本：暗黑模式保持黑色叠加，浅色模式变为浅灰叠加（适合输入框/代码块底色）。
    static func dynamicBlack(_ opacity: Double) -> Color {
        Color(uiColor: UIColor { trait in
            if trait.userInterfaceStyle == .dark {
                return UIColor.black.withAlphaComponent(CGFloat(opacity))
            }
            return UIColor.black.withAlphaComponent(CGFloat(opacity * 0.34))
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
