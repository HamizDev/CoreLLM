import Foundation

/// 从 Agent 写入记录、工具结果和最终回答中整理「交付文件」列表。
/// 优先解析最终回答里的「交付文件」小节；没有该小节时退回本轮写入/修改过的文件。
enum DeliverableBuilder {
    @MainActor
    static func build(artifacts: [(path: String, note: String?)],
                      steps: [AgentStep],
                      answer: String,
                      workspace: WorkspaceManager) -> [DeliverableFile] {
        var baseDirs: [String] = []
        if let selected = workspace.selectedRoot?.path { baseDirs.append(selected) }
        if !baseDirs.contains(workspace.appWorkspacePath) { baseDirs.append(workspace.appWorkspacePath) }

        var known: [String] = []
        var knownNotes: [String: String] = [:]

        func consider(_ raw: String, note: String? = nil, resolveBare: Bool = false) {
            guard let path = resolveExisting(raw, workspace: workspace, baseDirs: baseDirs, allowBare: resolveBare) else { return }
            if !known.contains(path) { known.append(path) }
            if let note, !note.isEmpty, knownNotes[path] == nil { knownNotes[path] = note }
        }

        for item in artifacts {
            consider(item.path, note: item.note)
        }
        for step in steps where step.kind == .result {
            for candidate in pathCandidates(in: step.detail) {
                consider(candidate)
            }
        }

        let lines = answer.components(separatedBy: .newlines)
        var delivered: [String] = []
        var deliveredNotes: [String: String] = [:]

        // 1. 查找「交付文件」小节标题（只匹配标题/独立行，避免命中正文里的“交付文件测试”等字样）
        var sectionLines: [String] = []
        if let start = lines.firstIndex(where: { isDeliverablesHeader($0) }) {
            sectionLines.append(lines[start])
            for line in lines[(start + 1)...] {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("#") { break }
                if trimmed.isEmpty { continue }
                let isList = trimmed.hasPrefix("-") || trimmed.hasPrefix("*") || trimmed.hasPrefix("•")
                    || trimmed.range(of: #"^\d+[\.、\)]"#, options: .regularExpression) != nil
                if !isList && sectionLines.count > 1 { break }
                sectionLines.append(line)
            }
        }

        if !sectionLines.isEmpty {
            let sectionText = sectionLines.joined(separator: "\n")
            for candidate in pathCandidates(in: sectionText) {
                if let path = resolveExisting(candidate, workspace: workspace, baseDirs: baseDirs) {
                    if !delivered.contains(path) { delivered.append(path) }
                }
            }
            // 本轮写入过的文件中，按在小节里出现的先后顺序加入
            let knownOrdered = known.compactMap { path -> (String, String.Index)? in
                let name = (path as NSString).lastPathComponent
                if let range = sectionText.range(of: path) { return (path, range.lowerBound) }
                if let range = sectionText.range(of: name) { return (path, range.lowerBound) }
                return nil
            }.sorted { $0.1 < $1.1 }
            for item in knownOrdered where !delivered.contains(item.0) {
                delivered.append(item.0)
            }
            // 小节里的裸文件名 / 链接 / 反引号
            for line in sectionLines {
                for candidate in listedNames(in: line) {
                    if let path = resolveExisting(candidate, workspace: workspace, baseDirs: baseDirs, allowBare: true),
                       !delivered.contains(path) {
                        delivered.append(path)
                    }
                }
            }
            for path in delivered {
                let name = (path as NSString).lastPathComponent
                if let note = knownNotes[path]
                    ?? noteFor(name: name, path: path, in: sectionLines)
                    ?? noteFor(name: name, path: path, in: lines) {
                    deliveredNotes[path] = note
                }
            }
        }

        // 2. 没有小节：优先取回答提到的本轮文件，否则取本轮全部写入/修改文件；再补充回答中的绝对路径
        if delivered.isEmpty {
            for candidate in pathCandidates(in: answer) {
                if let path = resolveExisting(candidate, workspace: workspace, baseDirs: baseDirs),
                   !known.contains(path) {
                    known.append(path)
                }
            }
            let mentioned = known.filter { path in
                let name = (path as NSString).lastPathComponent
                return answer.contains(name) || answer.contains(path)
            }
            let picked = mentioned.isEmpty ? known : mentioned
            delivered = known.filter { picked.contains($0) }
            for path in delivered {
                let name = (path as NSString).lastPathComponent
                if let note = knownNotes[path] ?? noteFor(name: name, path: path, in: lines) {
                    deliveredNotes[path] = note
                }
            }
        }

        return delivered.prefix(16).map { path in
            let name = (path as NSString).lastPathComponent
            return DeliverableFile(path: path, name: name, note: deliveredNotes[path] ?? knownNotes[path])
        }
    }

    /// 判断一行是否是「交付文件」小节标题。
    static func isDeliverablesHeader(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("-") || trimmed.hasPrefix("•") || trimmed.hasPrefix("·") { return false }
        if trimmed.hasPrefix("* ") || trimmed.hasPrefix("*\t") { return false }
        guard let first = trimmed.first, first != "|" else { return false }
        let isHeading = trimmed.hasPrefix("#") || trimmed.hasPrefix("**") || trimmed.hasPrefix("__")
        let cleaned = trimmed
            .replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^\*\*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\*\*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^__"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"__$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t*_"))
        let lower = cleaned.lowercased()
        let keywords = ["交付文件", "交付的文件", "deliverables", "delivered files", "output files", "deliverable files"]
        for keyword in keywords {
            if lower == keyword { return true }
            guard lower.hasPrefix(keyword) else { continue }
            let rest = lower.dropFirst(keyword.count).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty { return true }
            if rest.hasPrefix(":") || rest.hasPrefix("：") { return true }
            if rest.hasPrefix("（") || rest.hasPrefix("(") {
                // “交付文件（2 个）” 这类标题；允许后面还有冒号
                return true
            }
            if isHeading { return true }
        }
        if isHeading && (trimmed.contains("交付文件") || lower.contains("deliverable")) { return true }
        return false
    }

    // MARK: - 路径解析

    @MainActor
    static func resolveExisting(_ raw: String,
                                workspace: WorkspaceManager,
                                baseDirs: [String],
                                allowBare: Bool = false) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("sandbox:") { value = String(value.dropFirst("sandbox:".count)) }
        if value.hasPrefix("file://") { value = String(value.dropFirst("file://".count)) }
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "`\"'()[]<> "))
        guard !value.isEmpty else { return nil }

        var candidates = [value]
        if let decoded = value.removingPercentEncoding, decoded != value {
            candidates.append(decoded)
        }

        var paths: [String] = []
        for candidate in candidates {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.contains("://") else { continue }
            if trimmed.hasPrefix("/") {
                paths.append(trimmed)
            } else if trimmed.contains("/") {
                for base in baseDirs {
                    paths.append((base as NSString).appendingPathComponent(trimmed))
                }
            } else if allowBare || trimmed.contains(".") {
                if !trimmed.contains(" ") {
                    for base in baseDirs {
                        paths.append((base as NSString).appendingPathComponent(trimmed))
                    }
                }
            }
        }
        for path in paths {
            if let valid = validate(path, workspace: workspace) { return valid }
        }
        return nil
    }

    @MainActor
    static func validate(_ rawPath: String, workspace: WorkspaceManager) -> String? {
        let normalized = workspace.normalizeAppPath(rawPath)
        guard normalized.hasPrefix("/"), workspace.root(for: normalized) != nil else { return nil }
        guard let stat = workspace.stat(normalized) else { return nil }
        if let type = stat["NSFileType"] as? String, type == "NSFileTypeDirectory" { return nil }
        if let isDirectory = stat["isDirectory"] as? Bool, isDirectory { return nil }
        return normalized
    }

    static func pathCandidates(in text: String) -> [String] {
        var result: [String] = []
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let patterns = [
            #"\]\(([^)]+)\)"#,
            #"`([^`\n]+)`"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: text, range: full) where match.numberOfRanges > 1 {
                let value = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { result.append(value) }
            }
        }
        if let regex = try? NSRegularExpression(pattern: #"/[^\s`"'<>|*?\[\](){}，。；：、]+"#) {
            for match in regex.matches(in: text, range: full) {
                let value = ns.substring(with: match.range)
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?\"'"))
                if value.count > 1 { result.append(value) }
            }
        }
        return result
    }

    static func listedNames(in line: String) -> [String] {
        var result: [String] = []
        var text = line.trimmingCharacters(in: .whitespaces)
        for prefix in ["- ", "* ", "• ", "· "] where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
            break
        }
        if let range = text.range(of: #"^\d+[\.、\)]\s*"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        if let regex = try? NSRegularExpression(pattern: #"\]\(([^)]+)\)"#) {
            for match in regex.matches(in: text, range: full) where match.numberOfRanges > 1 {
                let value = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { result.append(value) }
            }
        }
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\("#) {
            for match in regex.matches(in: text, range: full) where match.numberOfRanges > 1 {
                let value = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { result.append(value) }
            }
        }
        if let regex = try? NSRegularExpression(pattern: #"`([^`\n]+)`"#) {
            for match in regex.matches(in: text, range: full) where match.numberOfRanges > 1 {
                let value = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { result.append(value) }
            }
        }
        let stripped = text.replacingOccurrences(of: #"\[([^\]]+)\]\(([^)]+)\)"#, with: "$1", options: .regularExpression)
        let head: String
        if let colon = stripped.firstIndex(where: { $0 == "：" || $0 == ":" }) {
            head = String(stripped[..<colon])
        } else {
            head = stripped
        }
        var cleaned = head.trimmingCharacters(in: CharacterSet(charactersIn: " \t`*\"'"))
        if let paren = cleaned.firstIndex(where: { $0 == "（" || $0 == "(" }) {
            cleaned = String(cleaned[..<paren]).trimmingCharacters(in: .whitespaces)
        }
        if !cleaned.isEmpty { result.append(cleaned) }
        return result
    }

    static func noteFor(name: String, path: String, in lines: [String]) -> String? {
        for line in lines {
            guard let range = line.range(of: name) else { continue }
            var suffix = String(line[range.upperBound...])
            if suffix.hasPrefix("]("), let close = suffix.firstIndex(of: ")") {
                suffix = String(suffix[suffix.index(after: close)...])
            }
            suffix = suffix.trimmingCharacters(in: CharacterSet(charactersIn: " \t`：:—-–·|*\"'()（）[]"))
            if suffix.isEmpty { continue }
            let cleaned = suffix.replacingOccurrences(of: "\n", with: " ")
            if cleaned.count > 80 { return String(cleaned.prefix(80)) + "…" }
            return cleaned
        }
        return nil
    }
}
