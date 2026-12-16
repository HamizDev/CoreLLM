import SwiftUI
import UIKit

// MARK: - ZIP 浏览器

struct ZipDisplayItem: Identifiable {
    let id: String
    let name: String
    let isDirectory: Bool
    let childPath: String
    let entry: ZipEntry?
    let size: Int64
}

struct ZipBrowserView: View {
    let entry: WorkspaceEntry
    let onClose: () -> Void
    @Environment(AppState.self) private var app

    @State private var archive: ZipArchive?
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var currentDir = ""
    @State private var query = ""
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var extracting = false
    @State private var previewTarget: ZipPreviewTarget?

    private var canWrite: Bool { app.workspace.canWrite }

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            if loading {
                ProgressView().tint(Theme.mint)
            } else if let errorMessage {
                ViewerMessageView(icon: "doc.zipper",
                                  title: "无法解析 ZIP",
                                  detail: errorMessage)
            } else if let archive {
                VStack(spacing: 0) {
                    headerBar(archive: archive)
                    pathBar
                    searchBar
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    if let statusMessage {
                        HStack(spacing: 6) {
                            Image(systemName: statusIsError ? "exclamationmark.triangle.fill" : "info.circle")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(statusIsError ? Theme.red : Theme.mint)
                            Text(L10n.t(statusMessage))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(statusIsError ? Theme.red : Theme.textSecondary)
                                .lineLimit(3)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Theme.dynamicWhite(0.025))
                    }
                    content(archive: archive)
                }
            }
        }
        .viewerChrome(title: entry.name, onClose: onClose)
        .task { load() }
        .sheet(item: $previewTarget) { target in
            ZipPreviewSheet(entry: target.entry, archive: archive, canExtract: canWrite) {
                extractSingle(target.entry)
                previewTarget = nil
            }
            .presentationDetents([.large])
            .keyboardDismissOverlay()
        }
    }

    private func headerBar(archive: ZipArchive) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                MetricChip(icon: "doc.zipper", text: "\(archive.entries.count) 个条目")
                let files = archive.entries.filter { !$0.isDirectory }
                MetricChip(icon: "internaldrive", text: "解压后 \(ByteCountFormatter.string(fromByteCount: files.reduce(0) { $0 + Int64($1.uncompressedSize) }, countStyle: .file))")
                if !canWrite {
                    MetricChip(icon: "lock", text: "只读")
                }
                Spacer(minLength: 0)
                Button {
                    extractAll()
                } label: {
                    HStack(spacing: 4) {
                        if extracting {
                            ProgressView().controlSize(.mini).tint(Color.black)
                        } else {
                            Image(systemName: "square.and.arrow.down.on.square")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        Text("解压全部")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color.black.opacity(0.9))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Theme.mint.opacity(canWrite && !extracting ? 1 : 0.35)))
                }
                .buttonStyle(.plain)
                .disabled(!canWrite || extracting)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var pathBar: some View {
        HStack(spacing: 8) {
            Button {
                if !currentDir.isEmpty {
                    let trimmed = currentDir.hasSuffix("/") ? String(currentDir.dropLast()) : currentDir
                    if let slash = trimmed.lastIndex(of: "/") {
                        currentDir = String(trimmed[..<slash]) + "/"
                    } else {
                        currentDir = ""
                    }
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(currentDir.isEmpty ? Theme.textTertiary : Theme.mint)
                    .frame(width: 26, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.dynamicWhite(currentDir.isEmpty ? 0.03 : 0.07)))
            }
            .buttonStyle(.plain)
            .disabled(currentDir.isEmpty)
            Image(systemName: "folder.fill")
                .font(.system(size: 10))
                .foregroundStyle(Theme.mint.opacity(0.8))
            Text("/" + (currentDir.isEmpty ? "" : currentDir))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
            TextField("在当前目录过滤文件名…", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 12))
                .foregroundStyle(Theme.textPrimary)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicWhite(0.06)))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func content(archive: ZipArchive) -> some View {
        let items = visibleItems(archive)
        return ScrollView {
            LazyVStack(spacing: 0) {
                if items.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "folder")
                            .font(.system(size: 26))
                            .foregroundStyle(Theme.textTertiary)
                        Text(query.isEmpty ? "空目录" : "没有匹配 \"\(query)\" 的条目")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.top, 46)
                } else {
                    ForEach(items) { item in
                        itemRow(item)
                        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 54)
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .background(Theme.dynamicBlack(0.18))
    }

    private func visibleItems(_ archive: ZipArchive) -> [ZipDisplayItem] {
        var seenDirs = Set<String>()
        var items: [ZipDisplayItem] = []
        let prefix = currentDir
        for item in archive.entries {
            guard item.name.hasPrefix(prefix) else { continue }
            let remainder = String(item.name.dropFirst(prefix.count))
            if remainder.isEmpty { continue }
            if let slash = remainder.firstIndex(of: "/") {
                let dirName = String(remainder[..<slash])
                if dirName.isEmpty { continue }
                let childPath = prefix + dirName + "/"
                if seenDirs.insert(childPath).inserted {
                    items.append(ZipDisplayItem(id: "d:" + childPath,
                                                name: dirName,
                                                isDirectory: true,
                                                childPath: childPath,
                                                entry: nil,
                                                size: 0))
                }
            } else if !item.isDirectory {
                items.append(ZipDisplayItem(id: "f:" + item.name,
                                            name: remainder,
                                            isDirectory: false,
                                            childPath: item.name,
                                            entry: item,
                                            size: Int64(item.uncompressedSize)))
            }
        }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !needle.isEmpty {
            items = items.filter { $0.name.lowercased().contains(needle) }
        }
        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private func itemRow(_ item: ZipDisplayItem) -> some View {
        Button {
            if item.isDirectory {
                currentDir = item.childPath
                query = ""
            } else if let entry = item.entry {
                previewTarget = ZipPreviewTarget(entry: entry)
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill((item.isDirectory ? Theme.amber : Theme.mint).opacity(0.14))
                    Image(systemName: item.isDirectory ? "folder.fill" : ViewerFileIO.headerIcon(name: item.name))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(item.isDirectory ? Theme.amber : Theme.mint)
                }
                .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let entry = item.entry {
                        let method = entry.method == 8 ? "deflate" : (entry.method == 0 ? "store" : "method \(entry.method)")
                        Text(L10n.t("\(ByteCountFormatter.string(fromByteCount: Int64(entry.uncompressedSize), countStyle: .file)) · \(method) · 压缩后 \(ByteCountFormatter.string(fromByteCount: Int64(entry.compressedSize), countStyle: .file))"))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    } else {
                        Text("文件夹")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                Spacer(minLength: 4)
                if item.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                } else if canWrite {
                    Button {
                        if let entry = item.entry { extractSingle(entry) }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.mint)
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.mint.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let entry = item.entry {
                Button {
                    previewTarget = ZipPreviewTarget(entry: entry)
                } label: {
                    Label("预览内容", systemImage: "eye")
                }
                if canWrite {
                    Button {
                        extractSingle(entry)
                    } label: {
                        Label("解压到 zip 旁边", systemImage: "square.and.arrow.down")
                    }
                }
                Button {
                    UIPasteboard.general.string = entry.name
                    app.banner = "已复制条目路径"
                } label: {
                    Label("复制条目路径", systemImage: "doc.on.doc")
                }
            }
        }
    }

    // MARK: - 操作

    private func load() {
        loading = true
        defer { loading = false }
        do {
            let data = try app.workspace.read(entry.path, maxBytes: 64_000_000)
            let parsed = try ZipArchive(data: data)
            archive = parsed
            statusMessage = "共 \(parsed.entries.count) 个条目 · 点按文件预览，点按文件夹进入"
            statusIsError = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func sanitizedComponents(_ name: String) -> [String] {
        name.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    private func uniqueFilePath(_ path: String) -> String {
        if app.workspace.stat(path) == nil { return path }
        let dir = (path as NSString).deletingLastPathComponent
        let ext = (path as NSString).pathExtension
        let base = (path as NSString).deletingPathExtension
        var index = 2
        while true {
            let candidate = ext.isEmpty ? "\(base)-\(index)" : "\(base)-\(index).\(ext)"
            let full = (dir as NSString).appendingPathComponent(candidate)
            if app.workspace.stat(full) == nil { return full }
            index += 1
        }
    }

    private func extractSingle(_ entry: ZipEntry) {
        guard canWrite, let archive else {
            statusMessage = "当前为只读模式，无法解压"
            statusIsError = true
            return
        }
        do {
            let data = try archive.extract(entry)
            let components = sanitizedComponents(entry.name)
            let fileName = components.last ?? "unnamed"
            let parent = (self.entry.path as NSString).deletingLastPathComponent
            let target = uniqueFilePath((parent as NSString).appendingPathComponent(fileName))
            try ViewerFileIO.writeFile(target, data: data, workspace: app.workspace)
            statusMessage = "已解压 \(entry.name) → \(target)（\(data.count) 字节）"
            statusIsError = false
            app.banner = "已解压 \(fileName)"
        } catch {
            statusMessage = "解压失败：\(error.localizedDescription)"
            statusIsError = true
        }
    }

    private func uniqueFolderPath() -> String {
        let parent = (entry.path as NSString).deletingLastPathComponent
        let base = ((entry.name as NSString).deletingPathExtension).isEmpty ? entry.name : (entry.name as NSString).deletingPathExtension
        var candidate = (parent as NSString).appendingPathComponent("\(base)-extracted")
        var index = 2
        while (try? app.workspace.list(candidate)) != nil || app.workspace.stat(candidate) != nil {
            candidate = (parent as NSString).appendingPathComponent("\(base)-extracted-\(index)")
            index += 1
        }
        return candidate
    }

    private func extractAll() {
        guard canWrite, let archive else {
            statusMessage = "当前为只读模式，无法解压"
            statusIsError = true
            return
        }
        extracting = true
        defer { extracting = false }
        let folder = uniqueFolderPath()
        do {
            try app.workspace.mkdir(folder)
        } catch {
            statusMessage = "无法创建解压目录：\(error.localizedDescription)"
            statusIsError = true
            return
        }
        var files = 0
        var bytes = 0
        var failures: [String] = []
        for item in archive.entries where !item.isDirectory {
            let components = sanitizedComponents(item.name)
            guard !components.isEmpty else { continue }
            do {
                let data = try archive.extract(item)
                let target = (folder as NSString).appendingPathComponent(components.joined(separator: "/"))
                try ViewerFileIO.writeFile(uniqueFilePath(target), data: data, workspace: app.workspace)
                files += 1
                bytes += data.count
            } catch {
                failures.append("\(item.name): \(error.localizedDescription)")
            }
        }
        if failures.isEmpty {
            statusMessage = "已解压 \(files) 个文件 → \(folder)（\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))）"
            statusIsError = false
            app.banner = "已解压 \(files) 个文件"
        } else {
            statusMessage = "已解压 \(files) 个文件 → \(folder)；\(failures.count) 项失败：\(failures.prefix(3).joined(separator: "; "))"
            statusIsError = true
        }
    }
}

struct ZipPreviewTarget: Identifiable {
    let id = UUID()
    let entry: ZipEntry
}

struct ZipPreviewSheet: View {
    let entry: ZipEntry
    let archive: ZipArchive?
    let canExtract: Bool
    let onExtract: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var data: Data?
    @State private var errorMessage: String?
    @State private var loading = true

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                if loading {
                    ProgressView().tint(Theme.mint)
                } else if let errorMessage {
                    ViewerMessageView(icon: "exclamationmark.triangle.fill", title: "无法读取条目", detail: errorMessage)
                } else if let data {
                    VStack(spacing: 0) {
                        HStack(spacing: 6) {
                            MetricChip(icon: "archivebox", text: entry.name)
                            MetricChip(icon: "internaldrive", text: ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.bg.opacity(0.65))
                        if let image = UIImage(data: data) {
                            ScrollView([.horizontal, .vertical]) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .padding(12)
                            }
                            .background(Theme.dynamicBlack(0.3))
                        } else if let text = ViewerFileIO.decodeText(data), !text.isEmpty {
                            ScrollView {
                                Text(text)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(Theme.textPrimary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                            }
                            .background(Theme.dynamicBlack(0.25))
                        } else {
                            ScrollView([.horizontal, .vertical]) {
                                Text(HexUtil.dump(data, maxBytes: 2048))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary)
                                    .textSelection(.enabled)
                                    .padding(14)
                            }
                            .background(Theme.dynamicBlack(0.25))
                        }
                        if canExtract {
                            Button {
                                onExtract()
                            } label: {
                                Label("解压到 zip 旁边", systemImage: "square.and.arrow.down")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(GradientButtonStyle())
                            .padding(14)
                        }
                    }
                }
            }
            .navigationTitle(entry.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .task { load() }
    }

    private func load() {
        loading = true
        defer { loading = false }
        guard let archive else {
            errorMessage = "压缩包已释放"
            return
        }
        do {
            data = try archive.extract(entry)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
