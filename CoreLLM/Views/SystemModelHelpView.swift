import SwiftUI

struct SystemModelHelpView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        statusCard
                        section("它是什么", icon: "apple.logo", text: "Apple 系统模型是 iOS 自带的端侧基础模型，通过 FoundationModels 框架调用，由系统调度 ANE/GPU。它不占用 App 的 6.9GB 内存预算，也不需要下载 GGUF；但能力小于 Qwen3.5 9B，且只支持文本。")
                        section("开启步骤", icon: "gearshape", text: """
                        1. 设置 → Apple 智能与 Siri（Apple Intelligence & Siri），打开 Apple 智能。
                        2. 保持 WiFi 与电源，等待“正在下载支持 Apple 智能的模型”完成。
                        3. 设置 → 通用 → 语言与地区：使用受支持的语言/地区（通常为 English (US) / United States）。
                        4. 设置 → Siri 与搜索：Siri 语言设为同一受支持语言。
                        5. 重启 iPhone，回到 CoreLLM → 模型页，点 Apple 系统模型卡片上的刷新按钮。
                        6. 状态变为“可用”后，打开右侧开关即可在对话中使用。
                        """)
                        section("为什么现在显示不可用", icon: "exclamationmark.triangle", text: "App 读取到的是 SystemLanguageModel.default.availability = unavailable(.deviceNotEligible)。这是 iOS 根据设备型号、系统区域、语言和账号资格做出的判定，不是 App 的开关或证书问题，App 无法绕过。中国大陆等未开放 Apple 智能的地区会直接返回该状态。")
                        section("使用时的注意点", icon: "info.circle", text: "切换系统模型会重置当前对话；系统模型模式不支持图片和文件附件；历史对话仍保存在本机，但系统模型的会话不会从本地历史重建。若只是想要更强的中文与看图能力，继续用本地 Qwen3.5 9B / 4B 更合适。")
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Apple 系统模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        app.refreshSystemAvailability()
                    } label: {
                        Label("重新检测", systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.mint)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(Theme.mint)
                }
            }
        }
    }

    private var statusCard: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(app.systemAvailable ? Theme.mint : Theme.amber)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t(app.systemAvailable ? "当前可用" : "当前不可用"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(L10n.t(app.systemAvailability))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            Text("ANE")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.cyan)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Theme.cyan.opacity(0.12)))
        }
        .card(radius: 16, padding: 14)
    }

    private func section(_ title: String, icon: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.mint)
                Text(L10n.t(title))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(L10n.t(text))
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(radius: 16, padding: 14)
    }
}
