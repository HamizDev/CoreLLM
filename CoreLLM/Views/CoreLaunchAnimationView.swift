import SwiftUI

/// 启动过渡动画：极简 Core 标识 + 蓝紫流光 CoreLLM 字母，完整适配浅色/暗黑模式并跟随系统。
struct CoreLaunchAnimationView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let wave = (sin(t * 2.4) + 1) / 2
            let sweep = (sin(t * 1.6) + 1) / 2

            let bgColor = colorScheme == .dark
                ? Color(red: 0.047, green: 0.051, blue: 0.063)
                : Color.white
            let bright = colorScheme == .dark
                ? Color.white
                : Color(red: 0.145, green: 0.388, blue: 0.922)
            let mid = colorScheme == .dark
                ? Color(red: 0.42, green: 0.66, blue: 1.0)
                : Color(red: 0.388, green: 0.357, blue: 0.960)
            let dim = colorScheme == .dark
                ? Color(red: 0.24, green: 0.30, blue: 0.48)
                : Color(red: 0.64, green: 0.72, blue: 0.92)
            let glow = colorScheme == .dark
                ? Color(red: 0.36, green: 0.61, blue: 1.0)
                : Color(red: 0.24, green: 0.45, blue: 0.95)
            let titleFont = Font.system(size: 46, weight: .bold, design: .rounded)

            ZStack {
                bgColor.ignoresSafeArea()
                VStack(spacing: 18) {
                    BrandMark(size: 64)
                        .shadow(color: glow.opacity(colorScheme == .dark ? 0.28 + 0.18 * wave : 0.12 + 0.08 * wave),
                                radius: 18 + 6 * wave)
                    ZStack {
                        Text("CoreLLM")
                            .font(titleFont)
                            .foregroundStyle(glow)
                            .blur(radius: 22)
                            .opacity(colorScheme == .dark ? (0.20 + 0.28 * wave) : (0.08 + 0.12 * wave))
                        Text("CoreLLM")
                            .font(titleFont)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [dim.opacity(0.82), mid, bright, mid, dim.opacity(0.82)],
                                    startPoint: UnitPoint(x: sweep - 0.35, y: 0),
                                    endPoint: UnitPoint(x: sweep + 0.65, y: 1)
                                )
                            )
                    }
                }
                .scaleEffect(0.988 + 0.014 * wave)
                .drawingGroup(opaque: false, colorMode: .linear)
            }
        }
        .ignoresSafeArea()
    }
}
