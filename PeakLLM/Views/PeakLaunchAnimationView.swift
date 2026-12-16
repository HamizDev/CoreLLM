import SwiftUI

/// 启动过渡动画：仅显示发光的 PeakLLM 字母，高光与明暗沿字母不断交替渐变，
/// 直到应用界面准备好后淡出。深色模式黑色背景、浅色模式白色背景。
struct PeakLaunchAnimationView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let wave = (sin(t * 2.6) + 1) / 2
            let sweep = (sin(t * 1.7) + 1) / 2
            let bright = colorScheme == .dark
                ? Color(red: 0.96, green: 1.0, blue: 0.99)
                : Color(red: 0.03, green: 0.52, blue: 0.45)
            let mid = colorScheme == .dark
                ? Color(red: 0.37, green: 0.92, blue: 0.83)
                : Color(red: 0.07, green: 0.66, blue: 0.60)
            let dim = colorScheme == .dark
                ? Color(red: 0.12, green: 0.36, blue: 0.36)
                : Color(red: 0.58, green: 0.84, blue: 0.81)
            let glow = colorScheme == .dark
                ? Color(red: 0.37, green: 0.92, blue: 0.83)
                : Color(red: 0.06, green: 0.68, blue: 0.60)
            let titleFont = Font.system(size: 52, weight: .heavy, design: .rounded)

            ZStack {
                (colorScheme == .dark ? Color.black : Color.white).ignoresSafeArea()
                ZStack {
                    Text("CoreLLM")
                        .font(titleFont)
                        .foregroundStyle(glow)
                        .blur(radius: 26)
                        .opacity(0.28 + 0.42 * wave)
                    Text("CoreLLM")
                        .font(titleFont)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [dim.opacity(0.75), mid, bright, mid, dim.opacity(0.75)],
                                startPoint: UnitPoint(x: sweep - 0.35, y: 0),
                                endPoint: UnitPoint(x: sweep + 0.65, y: 1)
                            )
                        )
                        .shadow(color: glow.opacity(0.35 + 0.45 * wave), radius: 12 + 10 * wave)
                    Text("CoreLLM")
                        .font(titleFont)
                        .foregroundStyle(Color.white.opacity(colorScheme == .dark ? 0.08 + 0.14 * wave : 0))
                        .blur(radius: 0.8)
                }
                .scaleEffect(0.985 + 0.02 * wave)
                // GPU (Metal) 合成模糊光晕与渐变文字，降低 CPU 占用。
                .drawingGroup(opaque: false, colorMode: .linear)
            }
        }
        .ignoresSafeArea()
    }
}
