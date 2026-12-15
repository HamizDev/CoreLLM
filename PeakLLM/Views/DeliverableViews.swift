import SwiftUI
import UIKit

// MARK: - 交付文件卡片（回答下方）

struct DeliverableSectionView: View {
    let deliverables: [DeliverableFile]
    var messageText: String = ""

    /// 回答正文里已经有「交付文件」标题时不再重复渲染标题（对齐 harness 的输出样式）。
    private var showsTitle: Bool {
        !messageText.components(separatedBy: .newlines).contains(where: { DeliverableBuilder.isDeliverablesHeader($0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if showsTitle {
                HStack(spacing: 6) {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.mint)
                    Text("交付文件")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(L10n.t("\(deliverables.count) 个文件"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                }
                .padding(.top, 4)
            }
            VStack(spacing: 8) {
                ForEach(deliverables) { item in
                    DeliverableCardView(deliverable: item)
                }
            }
            .padding(.top, showsTitle ? 0 : 4)
        }
    }
}

struct DeliverableCardView: View {
    let deliverable: DeliverableFile
    @Environment(AppState.self) private var app

    @State private var entry: WorkspaceEntry?
    @State private var loaded = false
    @State private var errorText: String?

    private var displayViewer: BuiltInViewer {
        BuiltInViewer.recommended(name: deliverable.name, header: nil)
    }

    private var subtitle: String {
        let kind = ViewerFileIO.kindDescription(name: deliverable.name)
        if let entry {
            return "\(kind) · \(entry.sizeText)"
        }
        return kind
    }

    /// 模型写的说明属于用户内容，保持原文不做机器翻译；只有界面标签才走 L10n。
    private var displaySubtitle: String {
        if let note = deliverable.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            return note
        }
        return L10n.t(subtitle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Button {
                    openDefault()
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(displayViewer.tint)
                            Image(systemName: displayViewer.icon)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Color.white)
                        }
                        .frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(deliverable.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(displaySubtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 0) {
                    Button {
                        openDefault()
                    } label: {
                        Image(systemName: displayViewer.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(displayViewer.tint)
                            .frame(width: 36, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Rectangle().fill(Theme.hairline).frame(width: 1, height: 18)
                    Menu {
                        Section("打开方式") {
                            ForEach(BuiltInViewer.allCases) { viewer in
                                Button {
                                    open(viewer)
                                } label: {
                                    Label {
                                        Text(L10n.t(viewer.title))
                                    } icon: {
                                        Image(systemName: viewer.icon)
                                    }
                                }
                            }
                        }
                        Section("其他") {
                            Button {
                                shareFile()
                            } label: {
                                Label {
                                    Text("其他应用打开 / 分享…")
                                } icon: {
                                    Image(systemName: "square.and.arrow.up")
                                }
                            }
                            Button {
                                copyPath()
                            } label: {
                                Label {
                                    Text("复制路径")
                                } icon: {
                                    Image(systemName: "doc.on.doc")
                                }
                            }
                            Button {
                                copyMarkdownLink()
                            } label: {
                                Label {
                                    Text("复制 Markdown 链接")
                                } icon: {
                                    Image(systemName: "link")
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 28, height: 32)
                            .contentShape(Rectangle())
                    }
                }
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.dynamicWhite(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
            }
            if let errorText {
                Text(L10n.t(errorText))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.red)
                    .padding(.leading, 48)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.dynamicWhite(0.042))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
        .task(id: deliverable.path) {
            loadEntry()
        }
    }

    private func isSandboxPath(_ path: String) -> Bool {
        let home = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path
        let p = URL(fileURLWithPath: path).standardizedFileURL.path
        return p == home || p.hasPrefix(home + "/")
    }

    private func loadEntry() {
        let normalized = app.workspace.normalizeAppPath(deliverable.path)
        // 启动时不要为历史对话里的逃逸目录交付文件触发 Hotd0g 授权与 inode sweep（约 9 秒），
        // 否则会卡住主线程与启动动画；用户点按时再按需授权。
        if app.workspace.tier.isEscape && !isSandboxPath(normalized) {
            entry = nil
            loaded = true
            return
        }
        let parent = (normalized as NSString).deletingLastPathComponent
        let name = (normalized as NSString).lastPathComponent
        if let match = (try? app.workspace.list(parent))?.first(where: { $0.path == normalized || $0.name == name }) {
            entry = match.isDirectory ? nil : match
        } else if let stat = app.workspace.stat(normalized) {
            let size = (stat["NSFileSize"] as? NSNumber)?.int64Value ?? 0
            let modified = stat["NSFileModificationDate"] as? Date
            entry = WorkspaceEntry(name: name, path: normalized, isDirectory: false, size: size, modified: modified)
        } else {
            entry = nil
        }
        loaded = true
    }

    private func resolveEntry() -> WorkspaceEntry? {
        if let entry { return entry }
        loadEntry()
        if let entry { return entry }
        // 兜底：直接读取 1 字节验证文件存在（Hotd0g / 旧路径映射后）
        let normalized = app.workspace.normalizeAppPath(deliverable.path)
        if (try? app.workspace.read(normalized, maxBytes: 1)) != nil {
            return WorkspaceEntry(name: deliverable.name, path: normalized, isDirectory: false, size: 0, modified: nil)
        }
        return nil
    }

    private func openDefault() {
        guard let entry = resolveEntry() else {
            errorText = "文件不存在或不在允许的工作区范围内"
            return
        }
        let header = try? app.workspace.read(entry.path, maxBytes: 512)
        let viewer = BuiltInViewer.recommended(name: entry.name, header: header)
        errorText = nil
        app.viewerRequest = ViewerRequest(entry: entry, viewer: viewer)
    }

    private func open(_ viewer: BuiltInViewer) {
        guard let entry = resolveEntry() else {
            errorText = "文件不存在或不在允许的工作区范围内"
            return
        }
        errorText = nil
        app.viewerRequest = ViewerRequest(entry: entry, viewer: viewer)
    }

    private func shareFile() {
        guard let entry = resolveEntry() else {
            errorText = "文件不存在，无法分享"
            return
        }
        do {
            let result = try ViewerFileIO.localOrMaterialized(workspace: app.workspace,
                                                              entry: entry,
                                                              maxBytes: 256_000_000)
            errorText = nil
            presentShare(result.url, cleanupDir: result.tempDir)
        } catch {
            errorText = "无法准备分享文件：\(error.localizedDescription)"
        }
    }

    private func presentShare(_ url: URL, cleanupDir: URL?) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first,
            let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first,
            var top = window.rootViewController else {
            if let cleanupDir { try? FileManager.default.removeItem(at: cleanupDir) }
            errorText = "找不到活动窗口，无法打开分享面板"
            return
        }
        while let presented = top.presentedViewController { top = presented }
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        }
        controller.completionWithItemsHandler = { _, _, _, _ in
            if let cleanupDir { try? FileManager.default.removeItem(at: cleanupDir) }
        }
        top.present(controller, animated: true)
    }

    private func copyPath() {
        UIPasteboard.general.string = app.workspace.normalizeAppPath(deliverable.path)
        app.banner = "已复制文件路径"
    }

    private func copyMarkdownLink() {
        let path = app.workspace.normalizeAppPath(deliverable.path)
        UIPasteboard.general.string = "[\(deliverable.name)](\(path))"
        app.banner = "已复制 Markdown 链接"
    }
}
