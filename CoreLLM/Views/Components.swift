import SwiftUI
import UIKit

struct BrandMark: View {
    var size: CGFloat = 42
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color(red: 0.055, green: 0.063, blue: 0.082))
            CoreLogoGlyph()
                .frame(width: size * 0.64, height: size * 0.64)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }
}

private struct CoreLogoGlyph: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let center = CGPoint(x: w / 2 + w * 0.03, y: h / 2)
            let radius = min(w, h) * 0.405
            let lineWidth = min(w, h) * 0.132

            var arc = Path()
            arc.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(40),
                endAngle: .degrees(320),
                clockwise: false
            )
            context.stroke(
                arc,
                with: .color(.white),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
            )

            let starR = min(w, h) * 0.19
            let ctrl = min(w, h) * 0.028
            var star = Path()
            star.move(to: CGPoint(x: center.x, y: center.y - starR))
            star.addQuadCurve(to: CGPoint(x: center.x + starR, y: center.y),
                              control: CGPoint(x: center.x + ctrl, y: center.y - ctrl))
            star.addQuadCurve(to: CGPoint(x: center.x, y: center.y + starR),
                              control: CGPoint(x: center.x + ctrl, y: center.y + ctrl))
            star.addQuadCurve(to: CGPoint(x: center.x - starR, y: center.y),
                              control: CGPoint(x: center.x - ctrl, y: center.y + ctrl))
            star.addQuadCurve(to: CGPoint(x: center.x, y: center.y - starR),
                              control: CGPoint(x: center.x - ctrl, y: center.y - ctrl))
            star.closeSubpath()
            context.fill(star, with: .color(.white))
        }
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = Theme.mint
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(L10n.t(text))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Theme.dynamicWhite(0.045)))
        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
    }
}

struct FitBadge: View {
    let model: LocalModel
    var body: some View {
        let fit: (String, Color) = {
            switch ModelCatalog.fit(for: model) {
            case .perfect: return ("完美适配", Theme.mint)
            case .tight: return ("内存紧张", Theme.amber)
            case .over: return ("超出上限", Theme.red)
            }
        }()
        Text(L10n.t(fit.0))
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(fit.1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(fit.1.opacity(0.12)))
    }
}

struct MetricChip: View {
    let icon: String
    let text: String
    var color: Color = Theme.textSecondary
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9, weight: .semibold))
            Text(L10n.t(text)).font(.system(size: 10, weight: .medium, design: .monospaced))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Capsule().fill(Theme.dynamicWhite(0.04)))
    }
}

struct ProgressTrack: View {
    var fraction: Double
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.dynamicWhite(0.08))
                Capsule()
                    .fill(Theme.accentGradient)
                    .frame(width: max(0, min(proxy.size.width, proxy.size.width * fraction)))
            }
        }
        .frame(height: height)
    }
}

struct GradientButtonStyle: ButtonStyle {
    var enabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color.black.opacity(0.9))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule().fill(Theme.accentGradient)
                    .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.35)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Theme.dynamicWhite(configuration.isPressed ? 0.08 : 0.045)))
            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(L10n.t(title))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            if let subtitle {
                Text(L10n.t(subtitle)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(.horizontal, 4)
    }
}

struct ThinkingDots: View {
    @State private var phase = 0
    @State private var timer: Timer?

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Theme.mint.opacity(phase == index ? 0.95 : 0.28))
                    .frame(width: 4, height: 4)
            }
        }
        .onAppear {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.28, repeats: true) { _ in
                Task { @MainActor in phase = (phase + 1) % 3 }
            }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }
}
