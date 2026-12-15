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

    private let activeKey = "peakllm.agent.active"

    init() {
        activeID = UserDefaults.standard.string(forKey: activeKey)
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
