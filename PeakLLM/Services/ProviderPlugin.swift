import Foundation
import Observation

/// iOS 不能执行 npm 包，因此这里用声明式 Provider 插件包实现动态加载：
/// `Documents/Providers/*.json` 描述 Base URL、协议和模型列表，选中后注入自定义 Provider。
struct ProviderPlugin: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var baseURL: String
    var apiProtocol: String?
    var models: [String]
    var keyHint: String?

    var protocolValue: CloudAPIProtocol {
        switch (apiProtocol ?? "openai").lowercased() {
        case "openai-responses", "responses": return .openAIResponses
        case "anthropic", "messages": return .anthropic
        case "gemini", "google": return .gemini
        case "auto": return .auto
        default: return .openAI
        }
    }
}

@MainActor
@Observable
final class ProviderPluginStore {
    private(set) var plugins: [ProviderPlugin] = []

    var directory: URL {
        ModelStore.documentsDirectory.appendingPathComponent("Providers", isDirectory: true)
    }

    init() {
        load()
    }

    func load() {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = (try? fm.contentsOfDirectory(at: directory,
                                                 includingPropertiesForKeys: nil,
                                                 options: [.skipsHiddenFiles])) ?? []
        plugins = files
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { url -> ProviderPlugin? in
                guard let data = try? Data(contentsOf: url),
                      var plugin = try? JSONDecoder().decode(ProviderPlugin.self, from: data) else {
                    return nil
                }
                if plugin.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    plugin.id = url.deletingPathExtension().lastPathComponent
                }
                if plugin.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    plugin.name = plugin.id
                }
                return plugin
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func importPlugin(from url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var destination = directory.appendingPathComponent(url.lastPathComponent)
        var suffix = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-\(suffix).json")
            suffix += 1
        }
        try FileManager.default.copyItem(at: url, to: destination)
        load()
    }
}
