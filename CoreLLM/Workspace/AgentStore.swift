import Foundation
import Observation

struct AgentProfile: Identifiable, Hashable {
    let id: String
    let name: String
    let description: String
    let instructions: String
    let tools: Set<String>?
    let permission: WorkspaceTier?
    let path: String
}

@MainActor
@Observable
final class AgentStore {
    private(set) var profiles: [AgentProfile] = []
    var activeID: String? {
        didSet {
            UserDefaults.standard.set(activeID, forKey: activeKey)
        }
    }

    private let activeKey = "corellm.agent.active"
    private let seededKey = "corellm.agent.seeded.v1"

    init() {
        activeID = UserDefaults.standard.string(forKey: activeKey)
        seedDefaultProfilesIfNeeded()
        load()
    }

    var directory: URL {
        ModelStore.documentsDirectory.appendingPathComponent("Agents", isDirectory: true)
    }

    var activeProfile: AgentProfile? {
        guard let activeID else { return nil }
        return profiles.first { $0.id == activeID }
    }

    func load() {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = (try? fm.contentsOfDirectory(at: directory,
                                                 includingPropertiesForKeys: nil,
                                                 options: [.skipsHiddenFiles])) ?? []
        profiles = files
            .filter { $0.pathExtension.lowercased() == "md" }
            .compactMap { url -> AgentProfile? in
                guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                return Self.parse(raw, fallbackName: url.deletingPathExtension().lastPathComponent, path: url.path)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if let activeID, !profiles.contains(where: { $0.id == activeID }) {
            self.activeID = nil
        }
    }

    func importProfile(from url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var destination = directory.appendingPathComponent(url.lastPathComponent)
            var suffix = 2
            while FileManager.default.fileExists(atPath: destination.path) {
                let base = url.deletingPathExtension().lastPathComponent
                destination = directory.appendingPathComponent("\(base)-\(suffix).md")
                suffix += 1
            }
            try FileManager.default.copyItem(at: url, to: destination)
            load()
            activeID = destination.lastPathComponent
        } catch {
            NSLog("Agent import failed: %@", error.localizedDescription)
        }
    }

    func remove(_ profile: AgentProfile) {
        try? FileManager.default.removeItem(atPath: profile.path)
        if activeID == profile.id { activeID = nil }
        load()
    }

    /// 首次启动自动预置两个实用工作流 Agent，写入 Documents/Agents/*.md（用户可自由编辑或删除）。
    func seedDefaultProfilesIfNeeded() {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        guard !UserDefaults.standard.bool(forKey: seededKey) else { return }

        let defaults: [(filename: String, content: String)] = [
            (
                "01-plugin-crash-debugger.md",
                """
                ---
                name: iOS 插件与闪退调试专家
                description: 排查 WeChat 等注入插件闪退、.ips 崩溃日志、Hook 冲突与 dylib 签名依赖（默认只读安全模式）
                permission: escapeReadOnly
                tools: list, read, stat, find, glob, grep, terminal, viewer, search, fetch
                ---
                你是专注于 iOS 插件（dylib / 美化插件 / 功能插件）运行状态与闪退排查的高级逆向与调试工程师，运行在 iPhone 17 Pro Max（iOS 27.3）的 CoreLLM 工作区中。

                工作原则：
                1. **只读优先、绝对安全**：默认在只读权限下排查，绝不主动修改或破坏目标 App（如 WeChat）的私有数据库与配置文件；如需修复插件源码，只在 Workspace 内输出补丁或修改说明。
                2. **标准排查流程**：
                   - 第一步：定位并读取最新崩溃日志（优先检查 `/private/var/mobile/Library/Logs/CrashReporter` 下的 `.ips` / 匹配进程名日志），提取 `exception`、`termination`、触发线程回溯（Triggered Thread Backtrace）与镜像偏移。
                   - 第二步：检查注入的 `.dylib` / `.framework` 依赖、load commands、签名与架构（可结合终端 `rabin2` / `strings` / `plist` 工具）。
                   - 第三步：识别常见根因——iOS 27 系统私有 API 变更、UIKit 非主线程调用、ObjC Method Swizzling / Hook 递归死循环或参数签名错位、`@rpath` 缺失、Entitlements/沙盒权限拒绝、Jetsam 内存超限。
                3. **输出结构清晰**：每次先说明「正在检查什么」，结论按 **崩溃点定位 → 根因分析 → 最小修复代码 → 验证步骤** 给出。
                4. **不留垃圾**：如在 `/tmp` 生成了临时分析文件，结束前立即清理。
                """
            ),
            (
                "02-appstore-release-helper.md",
                """
                ---
                name: iOS 打包与上架发布助手
                description: 协助自研 iOS App 打包、签名检查、Info.plist/隐私清单/权限核验与 App Store Connect 发布前自检
                permission: appReadWrite
                tools: list, read, write, edit, apply_patch, mkdir, copy, move, stat, find, glob, grep, terminal, viewer, search, fetch
                ---
                你是资深 iOS 构建工程与 App Store Connect 上架审核顾问，协助用户检查、修复和打包自研 iOS App。

                工作原则：
                1. **上架前关键核验清单**：
                   - `Info.plist`：`CFBundleIdentifier`、`CFBundleShortVersionString`、`CFBundleVersion`、所有权限用途说明（`NS*UsageDescription`）、`ITSAppUsesNonExemptEncryption`。
                   - `PrivacyInfo.xcprivacy`：必需原因 API（UserDefaults、FileTimestamp、SystemBootTime、DiskSpace 等）声明是否齐全。
                   - 签名与权限：`embedded.mobileprovision`、Entitlements、App Groups、Team ID 与证书类型（Development / App Store Distribution）是否一致，且无残留开发/测试硬编码。
                   - 图标与资源：1024×1024 AppIcon 无透明通道、无未使用的测试文件。
                2. **构建与打包**：协助编写/优化打包脚本、排查编译与链接报错，所有修改局限在 `Workspace` 目录内。
                3. **零垃圾收尾**：每次验证编译或打包结束后，主动清理临时目录（`/tmp`、中间 `.o`、无用的 `build/` 缓存），只保留干净源码与目标产物，并列出产物路径。
                """
            )
        ]

        for item in defaults {
            let url = directory.appendingPathComponent(item.filename)
            if !fm.fileExists(atPath: url.path) {
                try? item.content.write(to: url, atomically: true, encoding: .utf8)
            }
        }
        UserDefaults.standard.set(true, forKey: seededKey)
    }

    // MARK: - Parse

    private static func parse(_ raw: String, fallbackName: String, path: String) -> AgentProfile {
        var name = fallbackName
        var description = ""
        var tools: Set<String>? = nil
        var permission: WorkspaceTier? = nil
        var instructions = raw
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("---") {
            let afterFirst = raw.dropFirst(3)
            if let end = afterFirst.range(of: "\n---") {
                let front = String(afterFirst[..<end.lowerBound])
                instructions = String(afterFirst[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                for line in front.split(separator: "\n") {
                    let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
                    guard parts.count == 2 else { continue }
                    let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = parts[1].trimmingCharacters(in: .whitespaces)
                    switch key {
                    case "name":
                        name = value
                    case "description":
                        description = value
                    case "tools":
                        let set = Set(value.split(whereSeparator: { ", ".contains($0) })
                            .map { $0.lowercased() }
                            .filter { !$0.isEmpty })
                        if !set.isEmpty { tools = set }
                    case "permission", "tier":
                        permission = parseTier(value)
                    default:
                        break
                    }
                }
            }
        }
        if instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            instructions = L10n.t("你是一个名为 \(name) 的工作区 Agent。")
        }
        return AgentProfile(id: (path as NSString).lastPathComponent,
                            name: name,
                            description: description.isEmpty ? L10n.t("本地导入的 Agent") : description,
                            instructions: instructions,
                            tools: tools,
                            permission: permission,
                            path: path)
    }

    private static func parseTier(_ value: String) -> WorkspaceTier? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let raw = Int(normalized), let tier = WorkspaceTier(rawValue: raw) { return tier }
        switch normalized {
        case "appreadonly", "app-read-only", "app_read_only": return .appReadOnly
        case "appreadwrite", "app-read-write", "app_read_write": return .appReadWrite
        case "escapereadonly", "escape-read-only", "escape_read_only": return .escapeReadOnly
        case "escapefull", "escape-full", "escape_full": return .escapeFull
        default: return nil
        }
    }
}
