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
            throw NSError(domain: "PeakLLM.append", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "目标模型文件不存在"])
        }
        guard FileManager.default.fileExists(atPath: chunkURL.path) else {
            throw NSError(domain: "PeakLLM.append", code: 2,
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
            throw NSError(domain: "PeakLLM.append", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "追加后大小仍不完整：\(size) / \(model.bytes)"])
        }
        try? FileManager.default.removeItem(at: chunkURL)
        return size
    }
}

extension Notification.Name {
    static let modelDidFinishDownload = Notification.Name("PeakLLM.modelDidFinishDownload")
    static let modelDownloadFailed = Notification.Name("PeakLLM.modelDownloadFailed")
    static let projectorDidFinishDownload = Notification.Name("PeakLLM.projectorDidFinishDownload")
}
