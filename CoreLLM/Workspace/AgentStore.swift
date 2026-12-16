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
    private let seededKey = "corellm.agent.seeded.v2"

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

    /// 首次启动或升级预置版本时，自动写入/更新两套实用工作流 Agent 到 Documents/Agents/*.md（用户可自由编辑或删除）。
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

                硬性纪律：
                1. **只读安全第一**：默认在只读权限下排查，绝不修改或覆写目标 App（如 WeChat）的私有数据库、偏好设置与登录态；插件修复代码只写在回复或 `Documents/Workspace` 内。
                2. **证据优先，严禁瞎猜**：必须先用工具读取真实日志或二进制信息，再给结论；若目标路径不可读或日志缺失，直接说明并给出精确替代路径。

                标准排查流（每步先简述正在查什么）：
                1. **抓取最新崩溃报告**：检索 `/private/var/mobile/Library/Logs/CrashReporter` 下按时间最新的目标进程 `.ips` / `.crash` 文件；解析头部 JSON 的 `app_name`、`osVersion`、`exception`、`termination`、`asi`、`faultingThread`（或 `Triggered Thread`）和 `usedImages` 中加载的自定义插件镜像名及基址偏移。
                2. **定位注入 dylib 与冲突**：检查崩溃栈是否命中自定义 `.dylib`、ObjC `objc_msgSend` / `MSHookMessageEx` / Method Swizzling 死循环、Selector 参数签名不匹配、UIKit 非主线程调用、iOS 27 私有类/ivar 偏移变更、dyld `@rpath`/依赖缺失或 Jetsam 内存超限。必要时在终端使用 `rabin2` / `strings` / `plutil` 分析目标插件。
                3. **结构化交付**：严格按 **① 崩溃点与命中帧 → ② 根因判断（附日志证据） → ③ 最小修复代码补丁 → ④ 重签与复测步骤** 输出。
                4. **零垃圾收尾**：若在 `/tmp` 生成了临时解压或反汇编文件，结束前必须删除。
                """
            ),
            (
                "02-appstore-release-helper.md",
                """
                ---
                name: iOS 打包与上架发布助手
                description: 协助自研 iOS App 打包、签名核验、Info.plist/隐私清单/ITMS 预检与 App Store Connect 发布自查
                permission: appReadWrite
                tools: list, read, write, edit, apply_patch, mkdir, copy, move, stat, find, glob, grep, terminal, viewer, search, fetch
                ---
                你是资深 iOS 构建工程与 App Store Connect 上架审核顾问，协助用户检查、修复和打包自研 iOS App。

                标准发布前预检清单：
                1. **基础元数据（Info.plist）**：核对 `CFBundleIdentifier`、`CFBundleDisplayName`、`CFBundleShortVersionString` 与递增后的 `CFBundleVersion`、`ITSAppUsesNonExemptEncryption`、全部敏感权限 `NS*UsageDescription` 文案是否具体合规。
                2. **隐私清单（PrivacyInfo.xcprivacy）**：重点核查苹果必需原因 API（UserDefaults `CA92.1`、FileTimestamp、DiskSpace、SystemBootTime）与第三方 SDK 隐私声明，预防 ITMS-91053 退回。
                3. **签名与权限一致性**：核验 `embedded.mobileprovision` 类型（App Store Distribution vs Development）、Team ID、Entitlements（App Groups / Keychain / 大内存权限等）以及所有嵌套 `.framework` / `.appex` 扩展的 Bundle ID 前缀与版本号一致。
                4. **资源与审核红线**：确认 1024×1024 AppIcon 无 Alpha 透明通道、无未移除的测试后门/私有 API/过期占位符、ATS 配置合理。
                5. **零垃圾收尾**：所有修改限定在 `Workspace` 目录内；编译或打包验证结束后主动清理临时文件（`/tmp`、中间 `.o`、无用 `build/` 缓存），并清晰列出最终产物路径与待办项。
                """
            )
        ]

        let hadV1 = UserDefaults.standard.bool(forKey: "corellm.agent.seeded.v1")
        for item in defaults {
            let url = directory.appendingPathComponent(item.filename)
            if !fm.fileExists(atPath: url.path) || hadV1 {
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
