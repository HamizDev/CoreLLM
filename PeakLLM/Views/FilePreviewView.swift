import SwiftUI
import UIKit
import QuickLook
import AVKit
import WebKit
import Observation

// MARK: - 文件查看器选择器

/// 点击文件后弹出的内置查看器选择器（文本编辑器 / 快速查看 / 媒体播放器 / 十六进制编辑器 /
/// 属性表编辑器 / 图片浏览器 / SQLite3 编辑器 / Web Viewer / ZIP 浏览器）。
/// 同时作为模型 `viewer` 工具打开界面的入口（initialViewer 非空时直接进入对应查看器）。
struct FilePreviewView: View {
    let entry: WorkspaceEntry
    let initialViewer: BuiltInViewer?
    let initialSQL: String?
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var path: [BuiltInViewer] = []
    @State private var defaultViewer: BuiltInViewer

    init(entry: WorkspaceEntry, initialViewer: BuiltInViewer? = nil, initialSQL: String? = nil) {
        self.entry = entry
        self.initialViewer = initialViewer
        self.initialSQL = initialSQL
        _defaultViewer = State(initialValue: BuiltInViewer.recommended(name: entry.name, header: nil))
        _path = State(initialValue: initialViewer.map { [$0] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            picker
                .navigationDestination(for: BuiltInViewer.self) { viewer in
                    destination(for: viewer)
                }
        }
        .task { refineDefaultViewer() }
    }

    @ViewBuilder
    private func destination(for viewer: BuiltInViewer) -> some View {
        switch viewer {
        case .text:
            TextViewer(entry: entry, onClose: { dismiss() })
        case .quickLook:
            QuickLookViewer(entry: entry, onClose: { dismiss() })
        case .media:
            MediaPlayerViewer(entry: entry, onClose: { dismiss() })
        case .hex:
            HexEditorView(entry: entry, onClose: { dismiss() })
        case .plist:
            PlistEditorView(entry: entry, onClose: { dismiss() })
        case .image:
            ImageViewer(entry: entry, onClose: { dismiss() })
        case .sqlite:
            SQLiteEditorView(entry: entry, initialSQL: initialSQL, onClose: { dismiss() })
        case .web:
            WebViewerView(entry: entry, onClose: { dismiss() })
        case .zip:
            ZipBrowserView(entry: entry, onClose: { dismiss() })
        }
    }

    private var picker: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    fileHeader
                    VStack(alignment: .leading, spacing: 8) {
                        Text("PEAKLLM 查看器")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(1.1)
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.leading, 6)
                        VStack(spacing: 0) {
                            ForEach(Array(BuiltInViewer.allCases.enumerated()), id: \.element) { index, viewer in
                                NavigationLink(value: viewer) {
                                    viewerRow(viewer)
                                }
                                .buttonStyle(.plain)
                                if index < BuiltInViewer.allCases.count - 1 {
                                    Rectangle()
                                        .fill(Theme.hairline)
                                        .frame(height: 1)
                                        .padding(.leading, 62)
                                }
                            }
                        }
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Theme.dynamicWhite(0.045))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(Theme.hairline, lineWidth: 1)
                        )
                    }
                    Text("点击查看器即可打开当前文件；也可以让 Agent 调用 viewer 工具用相同的内置查看器查看或检查文件。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 6)
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var fileHeader: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.dynamicWhite(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
                VStack(spacing: 2) {
                    Image(systemName: ViewerFileIO.headerIcon(name: entry.name))
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.mint)
                    let ext = (entry.name as NSString).pathExtension.uppercased()
                    if !ext.isEmpty {
                        Text(String(ext.prefix(4)))
                            .font(.system(size: 7, weight: .bold, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .frame(width: 54, height: 62)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(L10n.t("\(ViewerFileIO.kindDescription(name: entry.name)) · \(entry.sizeText)"))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                Text(entry.path)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 4)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Theme.dynamicWhite(0.08)))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }

    private func viewerRow(_ viewer: BuiltInViewer) -> some View {
        HStack(spacing: 13) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(viewer.tint)
                .frame(width: 32, height: 32)
                .overlay(
                    Image(systemName: viewer.icon)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.white)
                )
            Text(L10n.t(viewer.title))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            if viewer == defaultViewer {
                Text("默认")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textTertiary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func refineDefaultViewer() {
        if entry.path.hasPrefix("http://") || entry.path.hasPrefix("https://") {
            defaultViewer = .web
            return
        }
        let header = try? app.workspace.read(entry.path, maxBytes: 512)
        let recommended = BuiltInViewer.recommended(name: entry.name, header: header)
        if recommended != defaultViewer {
            defaultViewer = recommended
        }
    }
}

// MARK: - 查看器通用

extension View {
    /// 查看器导航栏：文件名标题 + 关闭整个弹层按钮。
    func viewerChrome(title: String, onClose: @escaping () -> Void) -> some View {
        self
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { onClose() }
                        .foregroundStyle(Theme.mint)
                }
            }
    }
}

struct ViewerMessageView: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
            Text(L10n.t(title))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            Text(L10n.t(detail))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 文本编辑器

struct TextViewer: View {
    let entry: WorkspaceEntry
    let onClose: () -> Void
    @Environment(AppState.self) private var app

    @State private var text = ""
    @State private var originalText = ""
    @State private var errorMessage: String?
    @State private var loadMessage: String?
    @State private var saveMessage: String?
    @State private var nonUTF8 = false
    @State private var loading = true
    @State private var saving = false

    private var dirty: Bool { text != originalText }
    private var lineCount: Int { text.isEmpty ? 0 : text.components(separatedBy: "\n").count }

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            if loading {
                ProgressView().tint(Theme.mint)
            } else if let errorMessage {
                ViewerMessageView(icon: "exclamationmark.triangle.fill", title: "无法打开文件", detail: errorMessage)
            } else if let loadMessage {
                ViewerMessageView(icon: "doc.badge.gearshape", title: "不是文本文件", detail: loadMessage)
            } else {
                VStack(spacing: 0) {
                    metadata
                    if let saveMessage {
                        Text(L10n.t(saveMessage))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                    }
                    TextEditor(text: $text)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(Theme.dynamicBlack(0.25))
                        .disabled(!app.workspace.canWrite)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                }
            }
        }
        .viewerChrome(title: entry.name, onClose: onClose)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !loading && errorMessage == nil && loadMessage == nil && app.workspace.canWrite && dirty {
                    Button(L10n.t(saving ? "保存中…" : "保存")) { save() }
                        .foregroundStyle(Theme.mint)
                        .disabled(saving)
                }
            }
        }
        .task { load() }
    }

    private var metadata: some View {
        HStack(spacing: 6) {
            MetricChip(icon: "internaldrive", text: entry.sizeText)
            MetricChip(icon: "textformat.size", text: "\(text.count) 字")
            MetricChip(icon: "number", text: "\(lineCount) 行")
            if nonUTF8 {
                MetricChip(icon: "character", text: "GB18030/Big5", color: Theme.amber)
            }
            if !app.workspace.canWrite {
                MetricChip(icon: "lock", text: "只读")
            }
            if dirty {
                MetricChip(icon: "circle.fill", text: "未保存", color: Theme.amber)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.bg.opacity(0.6))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func load() {
        loading = true
        defer { loading = false }
        do {
            let limit = 8_000_000
            let data = try app.workspace.read(entry.path, maxBytes: limit + 1)
            if data.count > limit {
                loadMessage = "文件超过 8 MB，请使用十六进制编辑器、快速查看或终端工具查看。"
                return
            }
            guard let decoded = ViewerFileIO.decodeText(data) else {
                loadMessage = "该文件包含二进制数据或未知编码，建议使用十六进制编辑器，或快速查看 / 媒体播放器 / 图片浏览器等专用查看器。"
                return
            }
            if let utf8 = String(data: data, encoding: .utf8), ViewerFileIO.isProbablyText(utf8) {
                text = utf8
                nonUTF8 = false
            } else {
                text = decoded
                nonUTF8 = true
            }
            originalText = text
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        saving = true
        defer { saving = false }
        do {
            try app.workspace.write(entry.path, data: Data(text.utf8))
            originalText = text
            nonUTF8 = false
            saveMessage = nil
            app.banner = "已保存 \(entry.name)"
        } catch {
            saveMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 快速查看（QuickLook）

struct QuickLookViewer: View {
    let entry: WorkspaceEntry
    let onClose: () -> Void
    @Environment(AppState.self) private var app

    @State private var url: URL?
    @State private var tempDir: URL?
    @State private var errorMessage: String?
    @State private var loading = true

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            if let url {
                QuickLookPreview(url: url)
                    .ignoresSafeArea(edges: .bottom)
            } else if loading {
                ProgressView().tint(Theme.mint)
            } else {
                ViewerMessageView(icon: "eye.slash",
                                  title: "无法快速查看",
                                  detail: errorMessage ?? "系统 QuickLook 无法预览该文件。")
            }
        }
        .viewerChrome(title: entry.name, onClose: onClose)
        .task { load() }
        .onDisappear {
            if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        }
    }

    private func load() {
        loading = true
        defer { loading = false }
        do {
            let result = try ViewerFileIO.localOrMaterialized(workspace: app.workspace,
                                                              entry: entry,
                                                              maxBytes: 256_000_000)
            url = result.url
            tempDir = result.tempDir
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {
        context.coordinator.url = url
        controller.reloadData()
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            url as NSURL
        }
    }
}

// MARK: - 媒体播放器

struct MediaPlayerViewer: View {
    let entry: WorkspaceEntry
    let onClose: () -> Void
    @Environment(AppState.self) private var app

    @State private var url: URL?
    @State private var tempDir: URL?
    @State private var errorMessage: String?
    @State private var loading = true
    @State private var playable: Bool?
    @State private var duration: Double?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let url, playable == true {
                VStack(spacing: 0) {
                    PlayerViewControllerRepresentable(url: url)
                        .ignoresSafeArea(edges: .bottom)
                    HStack(spacing: 8) {
                        MetricChip(icon: "internaldrive", text: entry.sizeText)
                        if let duration, duration.isFinite, duration > 0 {
                            MetricChip(icon: "clock", text: formattedDuration(duration))
                        }
                        MetricChip(icon: "waveform", text: (entry.name as NSString).pathExtension.uppercased())
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.bg)
                }
            } else if loading || playable == nil {
                VStack(spacing: 12) {
                    ProgressView().tint(Theme.mint)
                    Text("正在准备媒体…")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
            } else {
                ViewerMessageView(icon: "play.slash.fill",
                                  title: "无法播放媒体",
                                  detail: errorMessage ?? "系统 AVPlayer 不支持该文件格式。可尝试快速查看，或使用终端 ffmpeg 转码。")
            }
        }
        .viewerChrome(title: entry.name, onClose: onClose)
        .task { await load() }
        .onDisappear {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        }
    }

    private func load() async {
        do {
            let result = try ViewerFileIO.localOrMaterialized(workspace: app.workspace,
                                                              entry: entry,
                                                              maxBytes: 256_000_000)
            url = result.url
            tempDir = result.tempDir
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [])
            try? session.setActive(true)
            let asset = AVURLAsset(url: result.url)
            let isPlayable = try await asset.load(.isPlayable)
            let assetDuration = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(assetDuration)
            duration = seconds.isFinite && seconds > 0 ? seconds : nil
            playable = isPlayable
            if !isPlayable { errorMessage = "系统 AVPlayer 不支持该文件格式：\(entry.name)" }
            loading = false
        } catch {
            errorMessage = error.localizedDescription
            playable = false
            loading = false
        }
    }

    private func formattedDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let minutes = total / 60
        let secs = total % 60
        if minutes >= 60 { return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, secs) }
        return String(format: "%d:%02d", minutes, secs)
    }
}

struct PlayerViewControllerRepresentable: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let player = AVPlayer(url: url)
        controller.player = player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        player.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause()
        controller.player = nil
    }
}

// MARK: - 图片浏览器

struct ImageViewer: View {
    let entry: WorkspaceEntry
    let onClose: () -> Void
    @Environment(AppState.self) private var app

    @State private var image: UIImage?
    @State private var errorMessage: String?
    @State private var loading = true
    @State private var pixelSize: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                VStack(spacing: 0) {
                    ZoomableImageView(image: image)
                        .ignoresSafeArea(edges: .bottom)
                    HStack(spacing: 8) {
                        if pixelSize.width > 0 {
                            MetricChip(icon: "aspectratio", text: "\(Int(pixelSize.width)) × \(Int(pixelSize.height)) px")
                        }
                        MetricChip(icon: "internaldrive", text: entry.sizeText)
                        Spacer()
                        Text("双指缩放 · 双击放大")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.bg)
                }
            } else if loading {
                ProgressView().tint(Theme.mint)
            } else {
                ViewerMessageView(icon: "photo",
                                  title: "无法解码图片",
                                  detail: errorMessage ?? "该文件不是系统支持的图片格式，可用十六进制编辑器查看文件头。")
            }
        }
        .viewerChrome(title: entry.name, onClose: onClose)
        .task { load() }
    }

    private func load() {
        loading = true
        defer { loading = false }
        do {
            let data = try app.workspace.read(entry.path, maxBytes: 128_000_000)
            guard let decoded = UIImage(data: data) else {
                errorMessage = "无法解码 \(entry.name)（\(entry.sizeText)）"
                return
            }
            image = decoded
            if let cg = decoded.cgImage {
                pixelSize = CGSize(width: cg.width, height: cg.height)
            } else {
                pixelSize = CGSize(width: decoded.size.width * decoded.scale, height: decoded.size.height * decoded.scale)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 10
        scrollView.delegate = context.coordinator
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.backgroundColor = .clear
        scrollView.contentInsetAdjustmentBehavior = .never

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        context.coordinator.scrollView = scrollView
        context.coordinator.imageView = imageView
        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.imageView?.image = image
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var scrollView: UIScrollView?
        weak var imageView: UIImageView?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView else { return }
            if scrollView.zoomScale > scrollView.minimumZoomScale + 0.01 {
                scrollView.setZoomScale(scrollView.minimumZoomScale, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let width = scrollView.bounds.width / 3
                let height = scrollView.bounds.height / 3
                let rect = CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
                scrollView.zoom(to: rect, animated: true)
            }
        }
    }
}

// MARK: - 十六进制编辑器

struct HexEditRow: Identifiable {
    let id = UUID()
    let offset: Int
    let byteCount: Int
    let originalHex: String
}

struct HexEditorView: View {
    let entry: WorkspaceEntry
    let onClose: () -> Void
    @Environment(AppState.self) private var app

    @State private var data = Data()
    @State private var originalData = Data()
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var truncated = false
    @State private var saving = false
    @State private var page = 0
    @State private var jumpText = ""
    @State private var searchText = ""
    @State private var searchMode = 0
    @State private var searchFrom = 0
    @State private var notice: String?
    @State private var editRow: HexEditRow?

    private let pageSize = 4096
    private let rowSize = 16
    private let maxEditable = 8_000_000

    private var canEdit: Bool { app.workspace.canWrite && !truncated }
    private var dirty: Bool { data != originalData }
    private var pageCount: Int { max(1, (data.count + pageSize - 1) / pageSize) }

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            if loading {
                ProgressView().tint(Theme.mint)
            } else if let errorMessage {
                ViewerMessageView(icon: "exclamationmark.triangle.fill", title: "无法打开文件", detail: errorMessage)
            } else {
                VStack(spacing: 0) {
                    headerBar
                    controlsBar
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    hexScroll
                    footerBar
                }
            }
        }
        .viewerChrome(title: entry.name, onClose: onClose)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if canEdit && dirty {
                    Button(L10n.t(saving ? "保存中…" : "保存")) { save() }
                        .foregroundStyle(Theme.mint)
                        .disabled(saving)
                }
            }
        }
        .task { load() }
        .sheet(item: $editRow) { row in
            HexRowEditSheet(row: row) { bytes in
                applyEdit(row: row, bytes: bytes)
            }
            .presentationDetents([.height(300)])
            .keyboardDismissOverlay()
        }
    }

    private var headerBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                MetricChip(icon: "internaldrive", text: ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))
                if truncated {
                    MetricChip(icon: "lock.fill", text: "超过 8 MB · 只读预览", color: Theme.red)
                } else if !app.workspace.canWrite {
                    MetricChip(icon: "lock", text: "只读")
                }
                MetricChip(icon: "number", text: "0x\(String(format: "%X", page * pageSize)) – 0x\(String(format: "%X", min((page + 1) * pageSize, data.count)))", color: Theme.cyan)
                if dirty {
                    MetricChip(icon: "circle.fill", text: "未保存", color: Theme.amber)
                }
                if canEdit && !dirty {
                    MetricChip(icon: "pencil", text: "点按行编辑")
                }
                if let notice {
                    Text(L10n.t(notice))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.amber)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var controlsBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                TextField("偏移 0x…", text: $jumpText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.dynamicWhite(0.06)))
                    .onSubmit { jump() }
                Button("跳转") { jump() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.mint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.mint.opacity(0.12)))
                if dirty && canEdit {
                    Button("还原") { data = originalData; notice = "已还原为原始内容" }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.amber)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
            }
            HStack(spacing: 6) {
                TextField("搜索 ASCII / 十六进制…", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.dynamicWhite(0.06)))
                    .onSubmit { findNext() }
                Picker("模式", selection: $searchMode) {
                    Text("ASCII").tag(0)
                    Text("Hex").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 104)
                Button("搜索") { findNext() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.mint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.mint.opacity(0.12)))
            }
            if let notice {
                Text(L10n.t(notice))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private struct HexLine {
        let offset: Int
        let data: Data
        let hex: String
        let ascii: String
    }

    private var pageLines: [HexLine] {
        let start = min(page * pageSize, data.count)
        let end = min(start + pageSize, data.count)
        guard start < end else { return [] }
        var lines: [HexLine] = []
        var offset = start
        while offset < end {
            let rowEnd = min(offset + rowSize, end)
            let row = data.subdata(in: offset..<rowEnd)
            lines.append(HexLine(offset: offset,
                                 data: row,
                                 hex: HexUtil.groupedHex(row),
                                 ascii: HexUtil.asciiText(row)))
            offset = rowEnd
        }
        return lines
    }

    private var hexScroll: some View {
        ScrollView([.horizontal, .vertical]) {
            if data.isEmpty {
                Text("空文件")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(20)
            } else {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(pageLines, id: \.offset) { line in
                        lineView(line)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.dynamicBlack(0.25))
    }

    @ViewBuilder
    private func lineView(_ line: HexLine) -> some View {
        let content = HStack(spacing: 10) {
            Text(String(format: "%08X", line.offset))
                .foregroundStyle(Theme.cyan.opacity(0.9))
                .frame(width: 62, alignment: .leading)
            Text(line.hex)
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 250, alignment: .leading)
            Text(line.ascii)
                .foregroundStyle(Theme.mint.opacity(0.85))
        }
        .font(.system(size: 10.5, design: .monospaced))
        .lineLimit(1)
        .padding(.vertical, 1)

        if canEdit {
            Button {
                editRow = HexEditRow(offset: line.offset,
                                     byteCount: line.data.count,
                                     originalHex: HexUtil.groupedHex(line.data))
            } label: {
                content
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            content.textSelection(.enabled)
        }
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button {
                if page > 0 { page -= 1 }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 34, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.dynamicWhite(0.06)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(page > 0 ? Theme.mint : Theme.textTertiary)
            .disabled(page <= 0)
            Text("第 \(page + 1) / \(pageCount) 页")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
            Button {
                if page + 1 < pageCount { page += 1 }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 34, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.dynamicWhite(0.06)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(page + 1 < pageCount ? Theme.mint : Theme.textTertiary)
            .disabled(page + 1 >= pageCount)
            Spacer()
            Text("每行 16 字节 · 每页 4 KB")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.bg.opacity(0.85))
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func load() {
        loading = true
        defer { loading = false }
        do {
            let raw = try app.workspace.read(entry.path, maxBytes: maxEditable + 1)
            if raw.count > maxEditable {
                data = Data(raw.prefix(maxEditable))
                truncated = true
            } else {
                data = Data(raw)
            }
            originalData = data
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyEdit(row: HexEditRow, bytes: Data) {
        guard canEdit, bytes.count == row.byteCount, row.offset + row.byteCount <= data.count else {
            notice = "编辑失败：字节数必须保持不变"
            return
        }
        data.replaceSubrange(row.offset..<(row.offset + row.byteCount), with: bytes)
        notice = "已修改偏移 0x\(String(format: "%X", row.offset)) 的 \(bytes.count) 字节，保存后写入文件"
    }

    private func save() {
        guard canEdit else { return }
        saving = true
        defer { saving = false }
        do {
            try app.workspace.write(entry.path, data: data)
            originalData = data
            notice = "已保存 \(data.count) 字节"
            app.banner = "已保存 \(entry.name)"
        } catch {
            notice = "保存失败：\(error.localizedDescription)"
        }
    }

    private func jump() {
        let raw = jumpText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let value: Int?
        if raw.hasPrefix("0x") || raw.hasPrefix("0X") {
            value = Int(raw.dropFirst(2), radix: 16)
        } else {
            value = Int(raw) ?? Int(raw, radix: 16)
        }
        guard let offset = value, offset >= 0 else {
            notice = "无效偏移：请输入十进制或 0x 十六进制地址"
            return
        }
        let clamped = data.isEmpty ? 0 : min(offset, max(0, data.count - 1))
        page = clamped / pageSize
        jumpText = ""
        notice = "已跳转到 0x\(String(format: "%X", clamped))"
    }

    private func findNext() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            notice = "请输入要搜索的内容"
            return
        }
        let needle: Data
        if searchMode == 1 {
            guard let parsed = HexUtil.parseHex(query), !parsed.isEmpty else {
                notice = "无效的十六进制搜索串（需为偶数位 0-9 A-F）"
                return
            }
            needle = parsed
        } else {
            needle = Data(query.utf8)
        }
        guard !needle.isEmpty, data.count >= needle.count else {
            notice = "未找到 \"\(query)\""
            return
        }
        let start = min(max(0, searchFrom), data.count)
        var found: Range<Data.Index>?
        if start < data.count {
            found = data.range(of: needle, options: [], in: start..<data.count)
        }
        if found == nil {
            found = data.range(of: needle, options: [], in: 0..<data.count)
        }
        guard let match = found else {
            notice = "未找到 \"\(query)\""
            return
        }
        page = match.lowerBound / pageSize
        searchFrom = match.upperBound < data.count ? match.upperBound : 0
        notice = "找到于 0x\(String(format: "%X", match.lowerBound))（\(match.lowerBound)）"
    }
}

struct HexRowEditSheet: View {
    let row: HexEditRow
    let onApply: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(row: HexEditRow, onApply: @escaping (Data) -> Void) {
        self.row = row
        self.onApply = onApply
        _text = State(initialValue: row.originalHex)
    }

    private var parsed: Data? { HexUtil.parseHex(text) }
    private var valid: Bool { parsed?.count == row.byteCount }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        MetricChip(icon: "number", text: "偏移 0x\(String(format: "%X", row.offset))")
                        MetricChip(icon: "square.stack.3d.up", text: "\(row.byteCount) 字节")
                    }
                    TextField("十六进制字节", text: $text)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
                    Text(parsed.map { "ASCII：\(HexUtil.asciiText($0))" } ?? "请输入偶数位十六进制，可带空格")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(valid ? Theme.mint : Theme.amber)
                    Text("这一行包含 \(row.byteCount) 字节，必须输入恰好 \(row.byteCount) 字节（\(row.byteCount * 2) 个十六进制字符）。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                    Button {
                        if let parsed, valid {
                            onApply(parsed)
                            dismiss()
                        }
                    } label: {
                        Label("应用修改", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GradientButtonStyle(enabled: valid))
                    .disabled(!valid)
                }
                .padding(16)
            }
            .navigationTitle("编辑字节")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
}

// MARK: - Web Viewer

struct WebViewerView: View {
    let entry: WorkspaceEntry
    let onClose: () -> Void
    @Environment(AppState.self) private var app
    @StateObject private var store = WebViewStore()

    @State private var address = ""
    @State private var loading = true
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            VStack(spacing: 0) {
                browserBar
                if store.isLoading {
                    ProgressView(value: max(0.02, min(1, store.progress)))
                        .progressViewStyle(.linear)
                        .tint(Theme.mint)
                } else {
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                }
                ZStack {
                    WebViewContainer(webView: store.webView)
                    if loading {
                        ProgressView().tint(Theme.mint)
                    } else if let message = errorMessage ?? store.errorMessage {
                        VStack {
                            ViewerMessageView(icon: "wifi.exclamationmark", title: "网页无法加载", detail: message)
                            Button {
                                if let url = URL(string: address), address.hasPrefix("http") {
                                    store.load(url: url)
                                } else {
                                    loadInitial()
                                }
                            } label: {
                                Label("重试", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(GhostButtonStyle())
                            Spacer()
                        }
                        .padding(.top, 40)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.bg.opacity(0.88))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .viewerChrome(title: entry.name, onClose: onClose)
        .task { loadInitial() }
    }

    private var browserBar: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Button {
                    store.webView.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(store.canGoBack ? Theme.mint : Theme.textTertiary)
                }
                .buttonStyle(.plain)
                .disabled(!store.canGoBack)
                Button {
                    store.webView.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(store.canGoForward ? Theme.mint : Theme.textTertiary)
                }
                .buttonStyle(.plain)
                .disabled(!store.canGoForward)
                TextField("输入网址或搜索…", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicWhite(0.07)))
                    .onSubmit { navigate() }
                Button {
                    navigate()
                } label: {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.mint)
                }
                .buttonStyle(.plain)
                Button {
                    store.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 6) {
                if !store.title.isEmpty {
                    Text(store.title)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                }
                if let url = store.webView.url, url.absoluteString != "about:blank" {
                    Text(url.absoluteString)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.bg)
    }

    private func navigate() {
        var raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        if !raw.contains("://") {
            if raw.contains(".") && !raw.contains(" ") {
                raw = "https://" + raw
            } else {
                let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? raw
                raw = "https://www.bing.com/search?q=\(encoded)"
            }
        }
        guard let url = URL(string: raw) else {
            errorMessage = "无效的网址：\(address)"
            return
        }
        errorMessage = nil
        loading = false
        address = url.absoluteString
        store.load(url: url)
    }

    private func loadInitial() {
        loading = true
        errorMessage = nil
        let path = entry.path
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            address = path
            loading = false
            if let url = URL(string: path) { store.load(url: url) }
            return
        }
        do {
            let data = try app.workspace.read(path, maxBytes: 8_000_000)
            guard let html = ViewerFileIO.decodeText(data) else {
                loading = false
                errorMessage = "无法解码 \(entry.name)，它不是可显示的网页文件。"
                return
            }
            let ext = (entry.name as NSString).pathExtension.lowercased()
            let lower = html.lowercased()
            if ext == "svg" {
                store.webView.load(data, mimeType: "image/svg+xml", characterEncodingName: "utf-8", baseURL: URL(fileURLWithPath: path).deletingLastPathComponent())
                address = entry.name
                loading = false
                return
            }
            if ["html", "htm", "xhtml"].contains(ext) || lower.contains("<html") || lower.contains("<!doctype html") {
                if let direct = app.workspace.directURL(for: path),
                   FileManager.default.fileExists(atPath: direct.path) {
                    store.webView.loadFileURL(direct, allowingReadAccessTo: direct.deletingLastPathComponent())
                } else {
                    store.webView.loadHTMLString(html, baseURL: nil)
                }
                address = entry.name
                loading = false
                return
            }
            if ext == "webarchive" {
                loading = false
                errorMessage = "Web 归档文件建议使用「快速查看」打开。"
                return
            }
            let escaped = html
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            let document = """
            <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
            <style>body{margin:0;padding:14px;background:#0b1114;color:#e6f0f4;font:13px/1.55 ui-monospace,Menlo,monospace;white-space:pre-wrap;word-break:break-word}a{color:#5eead4}</style></head>
            <body>\(escaped)</body></html>
            """
            store.webView.loadHTMLString(document, baseURL: nil)
            address = entry.name
            loading = false
        } catch {
            loading = false
            errorMessage = error.localizedDescription
        }
    }
}

final class WebViewStore: NSObject, ObservableObject, WKNavigationDelegate {
    let webView: WKWebView
    @Published var title = ""
    @Published var progress: Double = 0
    @Published var isLoading = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var errorMessage: String?
    private var observations: [NSKeyValueObservation] = []

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        observations = [
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async { self?.progress = view.estimatedProgress }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async { self?.isLoading = view.isLoading }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async { self?.canGoBack = view.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async { self?.canGoForward = view.canGoForward }
            },
            webView.observe(\.title, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async { self?.title = view.title ?? "" }
            }
        ]
    }

    func load(url: URL) {
        errorMessage = nil
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        webView.load(request)
    }

    func reload() {
        errorMessage = nil
        if webView.url == nil || webView.url?.absoluteString == "about:blank" {
            return
        }
        if webView.url?.isFileURL == true {
            webView.reload()
        } else {
            webView.reload()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async { self.errorMessage = nil }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    private func handle(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        DispatchQueue.main.async {
            self.errorMessage = error.localizedDescription
        }
    }
}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct WorkspaceAuditView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if app.workspace.auditLines.isEmpty {
                            Text("还没有文件操作记录")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textTertiary)
                                .padding(.top, 40)
                        } else {
                            ForEach(Array(app.workspace.auditLines.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("工作区日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清空") { app.workspace.clearAudit() }
                        .foregroundStyle(Theme.textTertiary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(Theme.mint)
                }
            }
        }
    }
}
