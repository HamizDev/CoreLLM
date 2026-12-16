import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    deviceCard
                    entitlementCard
                    jitCard
                    if let info = app.modelInfo {
                        modelCard(info)
                    }
                    logCard
                    Button {
                        UIPasteboard.general.string = diagnosticText
                        copied = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            copied = false
                        }
                    } label: {
                        Label(copied ? "已复制" : "复制完整诊断", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(GradientButtonStyle())
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 6)
                }
                .padding(16)
            }
        }
        .navigationTitle("诊断")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.bg, for: .navigationBar)
    }

    private var deviceCard: some View {
        DiagCard(title: "硬件", icon: "iphone") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                DiagItem("设备", Hardware.deviceIdentifier)
                DiagItem("营销名", Self.marketingName(Hardware.deviceIdentifier))
                DiagItem("系统", "iOS \(Hardware.osVersion)")
                DiagItem("物理内存", Hardware.formatGB(Hardware.physicalGB))
                DiagItem("进程可用", Hardware.formatGB(Hardware.availableGB()))
                DiagItem("启动预算", Hardware.formatGB(Hardware.launchAvailableGB))
                DiagItem("Metal", Hardware.metalName)
                DiagItem("工作集", Hardware.formatGB(Double(Hardware.metalWorkingSet) / 1_000_000_000.0))
                DiagItem("Max Buffer", Hardware.formatGB(Double(Hardware.maxBufferLength) / 1_000_000_000.0))
                DiagItem("热状态", Hardware.thermalText)
                DiagItem("低电量模式", Hardware.lowPowerMode ? "开启" : "关闭")
                DiagItem("CPU 核数", "\(ProcessInfo.processInfo.activeProcessorCount)")
            }
        }
    }

    private var entitlementCard: some View {
        DiagCard(title: "签名与权限", icon: "checkmark.seal") {
            VStack(spacing: 7) {
                entRow("increased-memory-limit", Hardware.hasIncreasedMemoryLimit)
                entRow("extended-virtual-addressing", Hardware.hasEntitlement("com.apple.developer.kernel.extended-virtual-addressing"))
                entRow("increased-debugging-memory-limit", Hardware.hasEntitlement("com.apple.developer.kernel.increased-debugging-memory-limit"))
                entRow("get-task-allow（调试）", Hardware.hasEntitlement("get-task-allow"))
                Divider().overlay(Theme.hairline)
                Text(Hardware.hasEntitlement("get-task-allow")
                     ? "当前为 Apple Development 签名证书，设备 UDID 已包含，get-task-allow=true（支持调试与完整大内存权限）。"
                     : "当前为 Ad Hoc 描述文件（Apple Distribution），设备 UDID 已包含，get-task-allow=false，因此无法附加 LLDB；通过 devicectl console 读取运行日志。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineSpacing(2)
            }
        }
    }

    private var jitCard: some View {
        DiagCard(title: "JIT / 动态代码", icon: "chevron.left.forwardslash.chevron.right") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("状态")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text("不启用 · 无收益")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.amber)
                }
                Text("llama.cpp 的计算走 Metal GPU 与 AOT 编译的 ARM 代码；Metal 着色器由驱动在运行时编译，不属于需要 JIT 权限的 CPU 动态代码。JIT 只影响运行时生成 CPU 机器码的场景（模拟器、脚本运行时），对本应用的 token 生成没有加速。当前 Ad Hoc 证书 get-task-allow=false，也无法通过附加调试器开启 JIT。")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                    .lineSpacing(2.5)
            }
        }
    }

    private func modelCard(_ info: LlamaModelInfo) -> some View {
        DiagCard(title: "已加载模型", icon: "cpu") {
            VStack(spacing: 7) {
                DiagKeyRow("名称", info.name)
                DiagKeyRow("描述", info.description)
                DiagKeyRow("文件", ByteCountFormatter.string(fromByteCount: Int64(info.fileSize), countStyle: .file))
                DiagKeyRow("参数", String(format: "%.2fB", Double(info.parameters) / 1_000_000_000.0))
                DiagKeyRow("上下文", "\(info.contextSize) / 训练 \(info.contextTrain)")
                DiagKeyRow("层 / 嵌入 / KV heads", "\(info.layerCount) / \(info.embeddingSize) / \(info.kvHeadCount)")
                DiagKeyRow("KV 缓存", "\(info.kvType) · 约 \(String(format: "%.2f", info.kvCacheGB))GB")
                DiagKeyRow("Flash Attention", info.flashAttention ? "开启" : "关闭")
                DiagKeyRow("视觉投影", info.visionEnabled ? "已加载" : "未加载（按需）")
                DiagKeyRow("加载耗时", String(format: "%.2fs", info.loadSeconds))
                DiagKeyRow("加载后可用", Hardware.formatGB(Double(info.availableAfterLoad) / 1_000_000_000.0))
            }
        }
    }

    private var logCard: some View {
        DiagCard(title: "引擎日志", icon: "text.alignleft") {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView {
                    Text(L10n.t(EngineLog.shared.lines.suffix(120).joined(separator: "\n")))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(height: 230)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.3)))

                HStack {
                    Button("清空") { EngineLog.shared.clear() }
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                        .buttonStyle(.plain)
                    Spacer()
                    Text(L10n.t("\(EngineLog.shared.lines.count) 条"))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
    }

    private func entRow(_ title: String, _ enabled: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: enabled ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(enabled ? Theme.mint : Theme.textTertiary)
            Text(L10n.t(title))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(enabled ? "true" : "false")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private var diagnosticText: String {
        var lines: [String] = []
        lines.append("CoreLLM diagnostics")
        lines.append("device=\(Hardware.deviceIdentifier) iOS=\(Hardware.osVersion)")
        lines.append("physical=\(Hardware.formatGB(Hardware.physicalGB)) avail=\(Hardware.formatGB(Hardware.availableGB())) budget=\(Hardware.formatGB(Hardware.launchAvailableGB))")
        lines.append("metal=\(Hardware.metalName) workingSet=\(Hardware.formatGB(Double(Hardware.metalWorkingSet) / 1_000_000_000.0))")
        lines.append("increased-memory-limit=\(Hardware.hasIncreasedMemoryLimit)")
        if let info = app.modelInfo {
            lines.append("model=\(info.name) ctx=\(info.contextSize) kv=\(info.kvType) fa=\(info.flashAttention) layers=\(info.layerCount)")
        }
        lines.append("--- log ---")
        lines.append(contentsOf: EngineLog.shared.lines)
        return lines.joined(separator: "\n")
    }

    static func marketingName(_ identifier: String) -> String {
        let map = [
            "iPhone19,7": "iPhone 18 Pro Max",
            "iPhone19,3": "iPhone 18 Pro Max",
            "iPhone19,2": "iPhone 18 Pro",
            "iPhone18,1": "iPhone 17 Pro",
            "iPhone18,2": "iPhone 17 Pro Max"
        ]
        return map[identifier] ?? identifier
    }
}

private struct DiagCard<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.mint)
                Text(L10n.t(title))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
            }
            content
        }
        .card(radius: 16, padding: 14)
    }
}

private struct DiagItem: View {
    let label: String
    let value: String
    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.t(label))
                .font(.system(size: 9))
                .foregroundStyle(Theme.textTertiary)
            Text(value)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

private struct DiagKeyRow: View {
    let key: String
    let value: String
    init(_ key: String, _ value: String) {
        self.key = key
        self.value = value
    }
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(L10n.t(key))
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 112, alignment: .leading)
            Text(value)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }
}
