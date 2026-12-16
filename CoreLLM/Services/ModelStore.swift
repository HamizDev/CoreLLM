import Foundation

enum ModelStore {
    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var modelsDirectory: URL {
        documentsDirectory.appendingPathComponent("Models", isDirectory: true)
    }

    static func prepare() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: modelsDirectory.path) {
            try? fm.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var dir = modelsDirectory
        try? dir.setResourceValues(values)
    }

    static func url(for model: LocalModel) -> URL {
        modelsDirectory.appendingPathComponent(model.filename)
    }

    static func projectorURL(for model: LocalModel) -> URL {
        modelsDirectory.appendingPathComponent(model.projectorLocalName)
    }

    static func hasProjector(_ model: LocalModel) -> Bool {
        guard model.hasProjector else { return false }
        return FileManager.default.fileExists(atPath: projectorURL(for: model).path)
    }

    static func isInstalled(_ model: LocalModel) -> Bool {
        guard let size = sizeOnDisk(model) else { return false }
        if model.bytes > 0 {
            return size >= model.bytes - 1_048_576
        }
        if model.sizeHintBytes > 0 {
            return size >= Int64(Double(model.sizeHintBytes) * 0.92)
        }
        return size > 1_048_576
    }

    static func sizeOnDisk(_ model: LocalModel) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url(for: model).path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    static func delete(_ model: LocalModel) throws {
        let path = url(for: model)
        if FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.removeItem(at: path)
        }
    }

    static func installedIDs() -> Set<String> {
        Set(ModelCatalog.all.filter(isInstalled).map(\.id))
    }

    static func importedModels() -> [LocalModel] {
        let fm = FileManager.default
        let known = Set(ModelCatalog.all.map(\.filename))
        guard let files = try? fm.contentsOfDirectory(at: modelsDirectory,
                                                      includingPropertiesForKeys: [.fileSizeKey],
                                                      options: [.skipsHiddenFiles]) else {
            return []
        }
        return files.compactMap { url -> LocalModel? in
            guard url.pathExtension.lowercased() == "gguf" else { return nil }
            let name = url.lastPathComponent
            guard !known.contains(name) else { return nil }
            guard !name.hasSuffix("-mmproj-F16.gguf") else { return nil }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            return LocalModel(
                id: "import-" + name,
                displayName: name.replacingOccurrences(of: ".gguf", with: ""),
                shortName: name.replacingOccurrences(of: ".gguf", with: ""),
                repository: "",
                filename: name,
                bytes: size,
                paramsB: 0,
                quant: "GGUF",
                estimatedLoadedGB: Double(size) / 1_000_000_000.0 + 0.6,
                badge: "导入",
                summary: "从“文件”导入的 GGUF 模型。请确认它使用 ChatML/Qwen 模板；其他模板可能出现格式问题。",
                citation: "本地文件"
            )
        }
        .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    static func allLocalModels() -> [LocalModel] {
        ModelCatalog.all + importedModels()
    }

    static func freeDiskBytes() -> Int64 {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    static func diskUsageOfModels() -> Int64 {
        let textAndImport = ModelCatalog.all.compactMap(sizeOnDisk).reduce(0, +) + importedModels().reduce(0) { $0 + $1.bytes }
        var seen = Set<String>()
        var projectorBytes: Int64 = 0
        for model in ModelCatalog.all where model.hasProjector {
            let path = projectorURL(for: model).path
            if seen.insert(path).inserted {
                let attrs = try? FileManager.default.attributesOfItem(atPath: path)
                projectorBytes += (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            }
        }
        return textAndImport + projectorBytes
    }

    /// Append a locally transferred tail chunk to a partially downloaded GGUF.
    /// Used when CoreDevice's large-file transfer drops near the end.
    static func appendChunk(_ model: LocalModel, chunkPath: String) throws -> Int64 {
        let destination = url(for: model)
        let chunkURL: URL
        if chunkPath.hasPrefix("/") {
            chunkURL = URL(fileURLWithPath: chunkPath)
        } else {
            chunkURL = documentsDirectory.appendingPathComponent(chunkPath)
        }
        guard FileManager.default.fileExists(atPath: destination.path) else {
            throw NSError(domain: "CoreLLM.append", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "目标模型文件不存在"])
        }
        guard FileManager.default.fileExists(atPath: chunkURL.path) else {
            throw NSError(domain: "CoreLLM.append", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "分片文件不存在：\(chunkURL.path)"])
        }
        let source = try FileHandle(forReadingFrom: chunkURL)
        let target = try FileHandle(forWritingTo: destination)
        defer {
            try? source.close()
            try? target.close()
        }
        target.seekToEndOfFile()
        while true {
            let data = try source.read(upToCount: 1_048_576) ?? Data()
            if data.isEmpty { break }
            try target.write(contentsOf: data)
        }
        try target.synchronize()
        let size = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard model.bytes == 0 || size >= model.bytes - 1_048_576 else {
            throw NSError(domain: "CoreLLM.append", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "追加后大小仍不完整：\(size) / \(model.bytes)"])
        }
        try? FileManager.default.removeItem(at: chunkURL)
        return size
    }
}

extension Notification.Name {
    static let modelDidFinishDownload = Notification.Name("CoreLLM.modelDidFinishDownload")
    static let modelDownloadFailed = Notification.Name("CoreLLM.modelDownloadFailed")
    static let projectorDidFinishDownload = Notification.Name("CoreLLM.projectorDidFinishDownload")
}

/// 安全的中间产物与临时缓存清理器：绝不触碰已下载的 GGUF 模型、对话历史、Agent 配置、配对文件与 Keychain。
enum StorageCleaner {
    struct Summary: Equatable {
        var tempAndCacheBytes: UInt64 = 0
        var buildArtifactBytes: UInt64 = 0
        var incompleteDownloadBytes: UInt64 = 0
        var workspaceTotalBytes: UInt64 = 0
        var chatAttachmentBytes: UInt64 = 0

        var totalCleanableBytes: UInt64 {
            tempAndCacheBytes + buildArtifactBytes + incompleteDownloadBytes
        }
    }

    private static let buildDirNames: Set<String> = [
        "build", "DerivedData", ".build", "__pycache__", ".cache", "tmp", "temp", ".pytest_cache"
    ]
    private static let buildFileExts: Set<String> = [
        "o", "d", "dia", "pyc", "pyo", "swiftmodule", "swiftdoc", "swiftsourceinfo", "bc", "tmp", "log"
    ]
    private static let incompleteExts: Set<String> = ["part", "tmp", "download", "resume", "partial"]

    private static var workspaceURL: URL {
        ModelStore.documentsDirectory.appendingPathComponent("Workspace", isDirectory: true)
    }

    private static var conversationsURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("CoreLLM/Conversations", isDirectory: true)
    }

    private static var chatAttachmentsURL: URL {
        conversationsURL.appendingPathComponent(".Attachments", isDirectory: true)
    }

    private static var cachesURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    }

    static func scan() -> Summary {
        var summary = Summary()
        let orphanedBytes = orphanedAttachmentTargets().reduce(0) { $0 + itemSize($1) }
        summary.tempAndCacheBytes = tempBytes() + safeCacheBytes() + homeCacheBytes() + orphanedBytes
        summary.buildArtifactBytes = buildArtifactTargets().reduce(0) { $0 + itemSize($1) }
        summary.incompleteDownloadBytes = incompleteDownloadTargets().reduce(0) { $0 + itemSize($1) }
        summary.workspaceTotalBytes = itemSize(workspaceURL)
        summary.chatAttachmentBytes = itemSize(chatAttachmentsURL)
        return summary
    }

    @discardableResult
    static func cleanTempAndCaches() -> UInt64 {
        let fm = FileManager.default
        var freed: UInt64 = 0
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        freed += removeChildren(of: tmp, skipPrefixes: [])
        if let caches = cachesURL {
            freed += removeChildren(of: caches, skipPrefixes: ["com.apple.", "CloudKit", "Snapshots"])
        }
        let dotCache = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent(".cache")
        if fm.fileExists(atPath: dotCache.path) {
            freed += removeChildren(of: dotCache, skipPrefixes: [])
        }
        let libLogs = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent("Library/Logs")
        if fm.fileExists(atPath: libLogs.path) {
            freed += removeChildren(of: libLogs, skipPrefixes: [])
        }
        for url in incompleteDownloadTargets() + orphanedAttachmentTargets() {
            let sz = itemSize(url)
            if (try? fm.removeItem(at: url)) != nil {
                freed += sz
            }
        }
        return freed
    }

    @discardableResult
    static func cleanBuildArtifacts() -> UInt64 {
        let fm = FileManager.default
        var freed: UInt64 = 0
        for url in buildArtifactTargets() {
            let sz = itemSize(url)
            if (try? fm.removeItem(at: url)) != nil {
                freed += sz
            }
        }
        return freed
    }

    @discardableResult
    static func cleanAllIntermediate() -> UInt64 {
        cleanTempAndCaches() + cleanBuildArtifacts()
    }

    @discardableResult
    static func clearWorkspaceContents() -> UInt64 {
        removeChildren(of: workspaceURL, skipPrefixes: [])
    }

    @discardableResult
    static func clearChatAttachments() -> UInt64 {
        removeChildren(of: chatAttachmentsURL, skipPrefixes: [])
    }

    /// 轻量自动清理：仅清理 /tmp（保留当前聊天草稿附件目录），适合任务完成后后台调用。
    @discardableResult
    static func quickAutoClean() -> UInt64 {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return removeChildren(of: tmp, skipPrefixes: ["CoreLLMChatDrafts"])
    }

    // MARK: - Helpers

    private static func tempBytes() -> UInt64 {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return childrenSize(of: tmp, skipPrefixes: [])
    }

    private static func safeCacheBytes() -> UInt64 {
        guard let caches = cachesURL else { return 0 }
        return childrenSize(of: caches, skipPrefixes: ["com.apple.", "CloudKit", "Snapshots"])
    }

    private static func homeCacheBytes() -> UInt64 {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return childrenSize(of: home.appendingPathComponent(".cache"), skipPrefixes: [])
            + childrenSize(of: home.appendingPathComponent("Library/Logs"), skipPrefixes: [])
    }

    private static func incompleteDownloadTargets() -> [URL] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: ModelStore.modelsDirectory,
                                                      includingPropertiesForKeys: nil,
                                                      options: []) else { return [] }
        return items.filter { url in
            let ext = url.pathExtension.lowercased()
            return incompleteExts.contains(ext) || url.lastPathComponent.hasPrefix(".download")
        }
    }

    private static func orphanedAttachmentTargets() -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: chatAttachmentsURL.path),
              let items = try? fm.contentsOfDirectory(at: chatAttachmentsURL,
                                                        includingPropertiesForKeys: nil,
                                                        options: []) else { return [] }
        return items.filter { folder in
            let convFile = conversationsURL.appendingPathComponent("\(folder.lastPathComponent).json")
            return !fm.fileExists(atPath: convFile.path)
        }
    }

    private static func buildArtifactTargets() -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: workspaceURL.path),
              let enumerator = fm.enumerator(at: workspaceURL,
                                             includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                             options: []) else { return [] }
        var targets: [URL] = []
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true { continue }
            let name = url.lastPathComponent
            let isDir = values?.isDirectory == true
            if isDir {
                if buildDirNames.contains(name) || name.hasSuffix(".xcarchive") || name.hasSuffix(".dSYM") {
                    targets.append(url)
                    enumerator.skipDescendants()
                }
            } else {
                let ext = url.pathExtension.lowercased()
                if name == ".DS_Store" || buildFileExts.contains(ext) {
                    targets.append(url)
                }
            }
        }
        return targets
    }

    private static func removeChildren(of dir: URL, skipPrefixes: [String]) -> UInt64 {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: []) else {
            return 0
        }
        var freed: UInt64 = 0
        for item in items {
            let name = item.lastPathComponent
            if skipPrefixes.contains(where: { name.hasPrefix($0) }) { continue }
            let sz = itemSize(item)
            if (try? fm.removeItem(at: item)) != nil {
                freed += sz
            }
        }
        return freed
    }

    private static func childrenSize(of dir: URL, skipPrefixes: [String]) -> UInt64 {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: []) else {
            return 0
        }
        var total: UInt64 = 0
        for item in items {
            let name = item.lastPathComponent
            if skipPrefixes.contains(where: { name.hasPrefix($0) }) { continue }
            total += itemSize(item)
        }
        return total
    }

    private static func itemSize(_ url: URL) -> UInt64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
        }
        guard let en = fm.enumerator(at: url,
                                     includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey],
                                     options: []) else { return 0 }
        var total: UInt64 = 0
        for case let file as URL in en {
            if let v = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
               v.isSymbolicLink != true,
               v.isRegularFile == true {
                total += UInt64(v.fileSize ?? 0)
            }
        }
        return total
    }
}
