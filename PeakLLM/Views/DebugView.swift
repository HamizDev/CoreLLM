import SwiftUI
import UIKit

/// Developer 版本「调试」页：本机配对（RemotePairing）、回环 VPN 检测/引导、
/// Xcode devicectl 风格调试命令说明，与 PiP 后台运行联动。
struct DebugView: View {
    @Environment(AppState.self) private var app
    @State private var bridge = DebugBridge.shared
    @State private var showDeleteConfirm = false

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    pairingCard
                    vpnCard
                    xcodeCard
                    workflowCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 110)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .task { await bridge.refreshAll() }
        .onChange(of: app.selectedTab) { _, tab in
            if tab == 4 {
                Task { await bridge.refreshAll() }
            }
        }
        .confirmationDialog("清除配对记录？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("清除配对", role: .destructive) { bridge.deletePairing() }
            Button("取消", role: .cancel) {}
        } message: {
            Text(L10n.t("会删除 Documents/.baristore/pairing.plist 与导出副本；之后需要重新配对才能继续本机调试。"))
        }
        .alert("提示", isPresented: Binding(
            get: { bridge.actionMessage != nil },
            set: { if !$0 { bridge.actionMessage = nil } }
        )) {
            Button("知道了", role: .cancel) { bridge.actionMessage = nil }
        } message: {
            Text(L10n.t(bridge.actionMessage ?? ""))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("本机调试")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text("DEV")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.mint)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.mint.opacity(0.14)))
            }
            Text("不依赖电脑：本机 RemotePairing 配对 · 回环 VPN · Xcode devicectl 风格调试命令 · PiP 后台运行")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 配对卡片

    private var pairingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "link.badge.plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.mint)
                Text("本机配对（RemotePairing）")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                MetricChip(icon: bridge.paired ? "checkmark.seal.fill" : "seal",
                           text: bridge.paired ? "已配对" : "未配对",
                           color: bridge.paired ? Theme.mint : Theme.textTertiary)
            }

            Text("参考 BariStore：通过 Wi-Fi 发送 mDNS 可配对主机广播，在 系统设置 → 隐私与安全性 → 开发者模式 中出现「与 PeakLLM 配对」。点按后由设备发起 pair-setup（SRP-3072 + Ed25519 + ChaCha20-Poly1305），配对码在本机生成并保存 pairing.plist（兼容 SideStore / StikDebug 布局）。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)

            if bridge.paired && !bridge.isPairing {
                pairedView
            }
            if bridge.isPairing || bridge.pairState == "paired" || bridge.pairState == "failed" || bridge.pairState == "cancelled" || bridge.pairState == "wrong" {
                pairingLiveView
            }
            if !bridge.isPairing {
                prerequisitesView
            }
            if let hint = pairingErrorText, !hint.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.red)
                        .padding(.top, 1)
                    Text(L10n.t(hint))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !bridge.pairLocalNetworkOK && bridge.isPairing {
                Text(L10n.t("未检测到本地网络广播发送：请到 系统设置 → 隐私与安全性 → 本地网络 中允许 PeakLLM，并确认已连接 Wi-Fi。"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.amber)
            }

            HStack(spacing: 10) {
                if bridge.isPairing {
                    Button {
                        bridge.cancelPairing()
                    } label: {
                        Label("取消配对", systemImage: "xmark.circle")
                    }
                    .buttonStyle(GhostButtonStyle())
                } else {
                    Button {
                        bridge.startPairing()
                    } label: {
                        Label(bridge.paired ? "重新配对（新 Host 身份）" : "开始本机配对", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .buttonStyle(GradientButtonStyle())
                }
                Button {
                    Task { await bridge.refreshAll() }
                } label: {
                    if bridge.statusLoading || bridge.loadingPairInfo {
                        ProgressView().controlSize(.mini).tint(Theme.mint)
                    } else {
                        Label("刷新状态", systemImage: "arrow.clockwise")
                    }
                }
                .buttonStyle(GhostButtonStyle())
                Spacer()
            }
            Text("配对期间会自动启用 PiP 画中画悬浮窗（“本机配对中”），切到系统设置后仍在后台广播与响应；6 位配对码会通过本地通知发送并自动复制到剪贴板。")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textTertiary)
        }
        .card(radius: 18, padding: 14)
    }

    private var pairedView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "iphone.gen3")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.mint)
                Text(L10n.t("已与 \(bridge.peerName.isEmpty ? "iOS 设备" : bridge.peerName)（\(bridge.peerModel.isEmpty ? "?" : bridge.peerModel)）配对"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            if !bridge.peerUDID.isEmpty {
                Text("UDID: \(bridge.peerUDID)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .textSelection(.enabled)
            }
            Text("pairing.plist: \(bridge.pairingFile.isEmpty ? "Documents/.baristore/pairing.plist" : bridge.pairingFile)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
                .textSelection(.enabled)
            Text("导出副本（SideStore/StikDebug 兼容）: Documents/BariStore/pairing.plist")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
            HStack(spacing: 8) {
                Button {
                    UIPasteboard.general.string = bridge.pairingFile.isEmpty ? bridge.docsPath + "/.baristore/pairing.plist" : bridge.pairingFile
                    bridge.actionMessage = "已复制配对文件路径（含私钥，请勿分享给他人）"
                } label: {
                    Label("复制配对文件路径", systemImage: "doc.on.doc")
                }
                .buttonStyle(GhostButtonStyle())
                Button {
                    showDeleteConfirm = true
                } label: {
                    Label("清除配对记录", systemImage: "trash")
                        .foregroundStyle(Theme.red)
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.mint.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.mint.opacity(0.16), lineWidth: 1))
    }

    private var pairingLiveView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                if bridge.isPairing && bridge.pairState != "announcing" {
                    ProgressView().controlSize(.mini).tint(Theme.mint)
                } else if bridge.isPairing {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.mint)
                } else {
                    Image(systemName: bridge.pairState == "paired" ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(bridge.pairState == "paired" ? Theme.mint : Theme.red)
                }
                Text(pairStateText)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if bridge.pairTries > 0 {
                    Text("第 \(bridge.pairTries) 次")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            if !bridge.pairCode.isEmpty {
                Text(bridge.pairCode.map(String.init).joined(separator: " "))
                    .font(.system(size: 42, weight: .heavy, design: .monospaced))
                    .foregroundStyle(Theme.mint)
                    .kerning(2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.dynamicBlack(0.32)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.mint.opacity(0.35), lineWidth: 1))
                    .textSelection(.enabled)
                Text("请在设备上输入上方 6 位配对码（最多 3 次；错误后设备再次点按会生成新配对码）。配对码已复制到剪贴板并发送通知。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if bridge.pairState == "paired" && !bridge.isPairing {
                Text("配对完成，pairing.plist 已保存；现在可以连接回环 VPN 并使用 xcrun devicectl / peakdebug 命令。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.mint)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.dynamicBlack(0.22)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.hairline, lineWidth: 1))
    }

    private var pairingErrorText: String? {
        if !bridge.pairError.isEmpty && !bridge.isPairing { return bridge.pairError }
        if !bridge.pairError.isEmpty && bridge.isPairing && bridge.pairState == "wrong" { return bridge.pairError }
        if let message = bridge.actionMessage { return message }
        return nil
    }

    private var pairStateText: String {
        switch bridge.pairState {
        case "starting": return "正在准备配对身份与监听端口…"
        case "announcing": return "正在 Wi-Fi 上广播，等待 设置 连接…"
        case "connected": return "设备已连接，等待配对数据 M1…"
        case "code": return "已生成配对码，请在设备上输入"
        case "wrong": return "配对码错误，设备可再次点按重试"
        case "cancelling": return "正在取消配对…"
        case "cancelled": return "配对已取消"
        case "paired": return "配对成功"
        case "failed": return "配对失败"
        default: return "未开始配对"
        }
    }

    private var prerequisitesView: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("配对前检查")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            prerequisiteRow(ok: bridge.wifiJoined, text: bridge.wifiJoined ? "Wi-Fi 已连接：\(bridge.wifiText)" : "Wi-Fi 未连接：配对广播只能通过 Wi-Fi 接口发送", required: true)
            prerequisiteRow(ok: bridge.loopbackOK, text: bridge.loopbackOK ? "回环 VPN 已通过 10.7.0.1 反射检测" : "回环 VPN 尚未连接（配对本身走 Wi-Fi，但配对后的本机调试需要回环 VPN）", required: false)
            prerequisiteRow(ok: true, text: "系统已开启 开发者模式（设置 → 隐私与安全性 → 开发者模式），并允许 PeakLLM 使用「本地网络」", required: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.dynamicWhite(0.03)))
    }

    private func prerequisiteRow(ok: Bool, text: String, required: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : (required ? "exclamationmark.circle.fill" : "circle.dashed"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ok ? Theme.mint : (required ? Theme.amber : Theme.textTertiary))
                .padding(.top, 1)
            Text(L10n.t(text))
                .font(.system(size: 10.5))
                .foregroundStyle(ok ? Theme.textSecondary : (required ? Theme.amber : Theme.textTertiary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 回环 VPN 卡片

    private var vpnCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "network.badge.shield.half.filled")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.cyan)
                Text("回环 VPN（10.7.0.1 反射）")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                MetricChip(icon: bridge.loopbackOK ? "checkmark.circle.fill" : "circle.dashed",
                           text: bridge.loopbackOK ? "回环正常" : "未连接",
                           color: bridge.loopbackOK ? Theme.mint : Theme.amber)
            }
            Text("iOS 沙盒禁止 App 直接访问设备自身的开发者服务。参考 BariStore：用回环 VPN 把发往 10.7.0.1 的连接反射回本机，即可访问 RemotePairing / RSD 服务。当前推荐直接使用 LocalDevVPN：打开并连接后，在下方点「检测回环 VPN」即可；也支持 Clash Mi（导入 loopback.yaml）/ Karing 等。PeakLLM 不创建 VPN 扩展（需要 Network Extension 权限），而是检测并引导使用这些回环 VPN。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)

            VStack(alignment: .leading, spacing: 7) {
                vpnStatusRow(title: "Wi-Fi 接口", value: bridge.wifiJoined ? bridge.wifiText : "未连接", ok: bridge.wifiJoined)
                vpnStatusRow(title: "VPN 隧道", value: bridge.vpnText.isEmpty ? "未检测" : bridge.vpnText, ok: !bridge.vpnText.isEmpty && !bridge.vpnText.contains("未检测"))
                vpnStatusRow(title: "回环反射", value: bridge.loopbackOK ? "UDP / TCP 10.7.0.1 反射通过" : "未通过（请连接回环 VPN）", ok: bridge.loopbackOK)
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.dynamicWhite(0.03)))

            if !bridge.routeText.isEmpty && bridge.routeText != "ok" {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.amber)
                        .padding(.top, 1)
                    Text(L10n.t(bridge.routeText))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("LocalDevVPN：打开 App → 连接即可（无需配置）。\nClash Mi 回环配置（备选，loopback.yaml）：\ntun:\n  enable: true\n  stack: gvisor\n  loopback-address:\n    - 10.7.0.1")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
                .textSelection(.enabled)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        bridge.openLocalDevVPN()
                    } label: {
                        Label("打开 LocalDevVPN", systemImage: "lock.shield.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                    Button {
                        Task { await bridge.refreshStatus() }
                    } label: {
                        if bridge.statusLoading {
                            ProgressView().controlSize(.mini).tint(Theme.mint)
                        } else {
                            Label("检测回环 VPN", systemImage: "wave.3.right")
                        }
                    }
                    .buttonStyle(GhostButtonStyle())
                }
                HStack(spacing: 8) {
                    Button {
                        bridge.openClashMiProfile()
                    } label: {
                        Label("添加到 Clash Mi（备选）", systemImage: "plus.circle")
                    }
                    .buttonStyle(GhostButtonStyle())
                    Button {
                        bridge.openClashMi()
                    } label: {
                        Label("打开 Clash Mi", systemImage: "arrow.up.forward.app")
                    }
                    .buttonStyle(GhostButtonStyle())
                }
                HStack(spacing: 8) {
                    Button {
                        bridge.copyLoopbackURL()
                    } label: {
                        Label("复制配置链接", systemImage: "link")
                    }
                    .buttonStyle(GhostButtonStyle())
                    Button {
                        bridge.copyLoopbackYAML()
                    } label: {
                        Label("复制 loopback.yaml", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(GhostButtonStyle())
                }
            }
            Text("当前方案：LocalDevVPN（连接后保持开启，回到本页点「检测回环 VPN」；配对与后续调试都需要 Wi-Fi + 回环 VPN）。备选：Clash Mi 配置链接 https://barismd.github.io/BariStore/loopback.yaml 或 Karing / sing-box loopback-address。")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textTertiary)
                .textSelection(.enabled)
        }
        .card(radius: 18, padding: 14)
    }

    private func vpnStatusRow(title: String, value: String, ok: Bool) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(ok ? Theme.mint : Theme.amber)
                .frame(width: 6, height: 6)
            Text(L10n.t(title))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 76, alignment: .leading)
            Text(L10n.t(value))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(ok ? Theme.textPrimary : Theme.textTertiary)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Xcode 调试命令卡片

    private var xcodeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "hammer.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.amber)
                Text("Xcode 调试命令（应用内）")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
            }
            Text("把电脑上的 xcrun devicectl / xcodebuild 常用调试流程搬到手机内：在 工作区 → 终端 或内置 SSH 中直接运行。依赖本机配对 + Wi-Fi + 回环 VPN；基于 BariStore 的 pair-verify / TLS-PSK CDTunnel / RSD 服务实现。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)

            VStack(alignment: .leading, spacing: 8) {
                debugCommandRow("xcrun devicectl list devices", "查看本机配对、Wi-Fi/回环 VPN 与隧道连接状态")
                debugCommandRow("xcrun devicectl device info details", "设备名称、型号、iOS/构建号、UDID、开发者模式、RSD 服务")
                debugCommandRow("xcrun devicectl device info apps", "列出已安装的用户 App（Bundle ID / 版本 / 名称）")
                debugCommandRow("xcrun devicectl device process launch <bundleID>", "启动指定 App 并返回 PID（CoreDevice app service）")
                debugCommandRow("xcrun devicectl device install app <path.ipa>", "通过 AFC + installation_proxy 安装已签名 IPA")
                debugCommandRow("xcrun devicectl device uninstall app <bundleID>", "卸载指定 App")
                debugCommandRow("xcrun devicectl device copy from|to ...", "在 App 数据容器与本地之间取回/推送文件")
                debugCommandRow("peakdebug lsapp <bundleID> [path] [--docs]", "列出 App 容器或 Documents 目录")
                debugCommandRow("peakdebug pull/push <bundleID> ...", "读写 App 容器内文件（house_arrest + AFC）")
                debugCommandRow("peakdebug profile <file.mobileprovision>", "通过 misagent 安装描述文件")
                debugCommandRow("peakdebug doctor / services / vpn / pair", "综合诊断、RSD 服务列表、回环 VPN 检测、命令行配对")
                debugCommandRow("xcrun devicectl device info details --json", "输出机器可读 JSON（peakdebug info --json 同义）")
            }

            Text("逆向/静态分析命令（终端内置）：class-dump <Mach-O>、otool -L|-h、nm、strings、lipo -info、codesign -d --entitlements :-、ldid -e、plistutil、r2 -qc iI|iz|is、rabin2、rahash2、ipsw info/extract、adb、file。xcodebuild -version 提供兼容入口；手机内无法编译完整 iOS App（缺少完整 iOS SDK/签名链），但可运行 clang(wasm)、逆向分析与本机调试。")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(radius: 18, padding: 14)
    }

    private func debugCommandRow(_ command: String, _ description: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(command)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.mint)
                    .textSelection(.enabled)
                Text(L10n.t(description))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button {
                UIPasteboard.general.string = command
                bridge.actionMessage = "已复制命令：\(command)"
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.dynamicWhite(0.05)))
            }
            .buttonStyle(.plain)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.dynamicWhite(0.028)))
    }

    // MARK: - 使用流程

    private var workflowCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "list.number")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.mint)
                Text("仅手机运行大模型 + 本机调试流程")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
            }
            workflowRow(1, "连接 Wi-Fi；打开 LocalDevVPN 并连接（或在 Clash Mi 中添加回环配置 tun.loopback-address: 10.7.0.1 后连接）。")
            workflowRow(2, "在 设置 → 隐私与安全性 → 开发者模式 打开开发者模式（首次配对广播后会出现「与 PeakLLM 配对」）。")
            workflowRow(3, "回到本页点「开始本机配对」→ 切到系统设置点按「与 PeakLLM 配对」→ 输入通知/剪贴板中的 6 位配对码。配对期间 PiP 画中画保持后台运行。")
            workflowRow(4, "回到本页点「检测回环 VPN」确认状态为通过。")
            workflowRow(5, "打开 设置 → 后台运行（画中画悬浮窗）开关，让本地模型推理 / 云端请求 / Agent 在后台继续运行。")
            workflowRow(6, "在 工作区 → 终端 或 SSH 中运行 xcrun devicectl / peakdebug 命令调试本机 App，或让 Agent 调用这些命令。")
            HStack(spacing: 8) {
                Button {
                    app.selectedTab = 3
                } label: {
                    Label("前往设置开启后台 PiP", systemImage: "pip")
                }
                .buttonStyle(GhostButtonStyle())
                Button {
                    app.selectedTab = 2
                } label: {
                    Label("打开工作区终端", systemImage: "terminal")
                }
                .buttonStyle(GhostButtonStyle())
            }
            .padding(.top, 2)
        }
        .card(radius: 18, padding: 14)
    }

    private func workflowRow(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number)")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.black.opacity(0.85))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.mint))
            Text(L10n.t(text))
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
