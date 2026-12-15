import SwiftUI
import UIKit

struct WorkspaceView: View {
    @Environment(AppState.self) private var app

    @State private var currentPath = ""
    @State private var entries: [WorkspaceEntry] = []
    @State private var errorMessage: String?
    @State private var previewEntry: WorkspaceEntry?
    @State private var showSkills = false
    @State private var showAudit = false
    @State private var showNewFile = false
    @State private var showNewFolder = false
    @State private var newName = ""
    @State private var deleteTarget: WorkspaceEntry?
    @State private var pendingTier: WorkspaceTier?
    @State private var showTierWarning = false
    @State private var showSearch = false
    @State private var searchText = ""
    @State private var searchResults: [WorkspaceEntry]?
    @State private var command = ""
    @State private var terminalOutput = ""
    @State private var showTerminal = false
    @State private var showFileManager = ProcessInfo.processInfo.arguments.contains("--workspace-files")

    var body: some View {
        @Bindable var agent = app.workspaceAgent
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    tierCard
                    if app.workspace.tier.isEscape { escapeCard }
                    agentCard(agent: agent)
                    browserCard
                    terminalCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 110)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            // 避免 TabView 预加载非当前标签时触发逃逸目录授权与 Hotd0g inode sweep，拖慢启动。
            guard app.selectedTab == 2 else { return }
            activateWorkspace()
        }
        .onChange(of: app.selectedTab) { _, tab in
            if tab == 2 { activateWorkspace() }
        }
        .onChange(of: app.workspace.selectedRootID) { _, _ in
            currentPath = app.workspace.selectedRoot?.path ?? app.workspace.appWorkspacePath
            app.terminalSession.syncWorkingDirectory()
            load()
        }
        .sheet(item: $previewEntry) { entry in
            FilePreviewView(entry: entry).keyboardDismissOverlay()
        }
        .sheet(isPresented: $showSkills) {
            SkillsView().keyboardDismissOverlay()
        }
        .sheet(isPresented: $showAudit) {
            WorkspaceAuditView()
        }
        .sheet(isPresented: $showTerminal) {
            TerminalView().keyboardDismissOverlay()
        }
        .fullScreenCover(isPresented: $showFileManager, onDismiss: { load() }) {
            NavigationStack {
                WorkspaceBrowserView(initialPath: currentPath,
                                     enforceEscape: false,
                                     selectTitle: "打开当前文件夹",
                                     showSetAsWorkspace: false) { path in
                    currentPath = path
                }
            }
        }
        .alert("新建文件", isPresented: $showNewFile) {
            TextField("文件名，例如 notes.md", text: $newName)
            Button("创建") { createFile() }
            Button("取消", role: .cancel) { newName = "" }
        }
        .alert("新建文件夹", isPresented: $showNewFolder) {
            TextField("文件夹名", text: $newName)
            Button("创建") { createFolder() }
            Button("取消", role: .cancel) { newName = "" }
        }
        .alert("启用沙盒逃逸？", isPresented: $showTierWarning, presenting: pendingTier) { tier in
            Button("继续", role: .destructive) {
                app.workspace.setTier(tier)
                currentPath = app.workspace.selectedRoot?.path ?? app.workspace.appWorkspacePath
                load()
            }
            Button("取消", role: .cancel) { pendingTier = nil }
        } message: { tier in
            Text(tier.warning)
        }
        .confirmationDialog(L10n.t("删除 \(deleteTarget?.name ?? "该项")？"),
                            isPresented: Binding(get: { deleteTarget != nil },
                                                 set: { if !$0 { deleteTarget = nil } }),
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let target = deleteTarget {
                    do { try app.workspace.remove(target.path); load() }
                    catch { errorMessage = error.localizedDescription }
                }
                deleteTarget = nil
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("会真实删除文件，无法恢复。")
        }
    }

    // MARK: - Header / tier

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("工作区")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text("文件、联网、Skills 与本地 Agent")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            Button {
                showTerminal = true
            } label: {
                Label("终端", systemImage: "terminal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.mint)
            }
            .buttonStyle(GhostButtonStyle())
            Menu {
                ForEach(WorkspaceTier.allCases) { tier in
                    Button {
                        requestTier(tier)
                    } label: {
                        Label(tier.title, systemImage: tier.icon)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: app.workspace.tier.icon)
                    Text(app.workspace.tier.title)
                        .lineLimit(1)
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.mint)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(Theme.mint.opacity(0.10)))
            }
        }
    }

    private var tierCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: app.workspace.tier.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(app.workspace.tier.isEscape ? Theme.amber : Theme.mint)
                Text(app.workspace.tier.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(app.workspace.canWrite ? "READ/WRITE" : "READ ONLY")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(app.workspace.canWrite ? Theme.mint : Theme.textTertiary)
            }
            Text(app.workspace.tier.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
            HStack(spacing: 6) {
                MetricChip(icon: "folder", text: "App 工作区")
                MetricChip(icon: app.workspace.tier.isEscape ? "shield.slash" : "shield", text: app.workspace.tier.isEscape ? "漏洞目录" : "App 沙盒")
                MetricChip(icon: "doc.on.doc", text: "\(app.workspace.roots.count) 个根")
            }
        }
        .card(radius: 18, padding: 14)
    }

    private var escapeCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("沙盒扩展", systemImage: "exclamationmark.shield")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.amber)
                Spacer()
                Button("重新检测") {
                    app.workspace.connectHotd0gIfNeeded()
                    app.workspace.testWorseQuery()
                    app.workspace.prepareRoots()
                    load()
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.mint)
                .buttonStyle(.plain)
            }
            Text("Hotd0g：\(app.workspace.hotd0gStatus)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(app.workspace.hotd0gStatus.hasPrefix("已连接") ? Theme.mint : Theme.textTertiary)
            Text("worse_query：\(app.workspace.worseQueryStatus)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(app.workspace.worseQueryStatus.hasPrefix("可用") ? Theme.mint : Theme.textTertiary)
            Text("重合目录优先 Hotd0g（应用容器、共享容器、媒体、Library）；系统容器 / 系统组用 worse_query。Hotd0g 不支持的目录会自动回退。")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(2)
        }
        .card(radius: 16, padding: 14)
    }

    private func requestTier(_ tier: WorkspaceTier) {
        if tier.isEscape {
            pendingTier = tier
            showTierWarning = true
        } else {
            app.workspace.setTier(tier)
            currentPath = app.workspace.selectedRoot?.path ?? app.workspace.appWorkspacePath
            load()
        }
    }

    // MARK: - Agent

    private func agentCard(agent: WorkspaceAgent) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("AI 工作区代理", systemImage: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(L10n.t(app.activeModelName))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }

            TextField("让模型在工作区做什么？例如：读取 README.md 并写一份摘要到 summary.md", text: Binding(
                get: { agent.task },
                set: { agent.task = $0 }
            ), axis: .vertical)
            .font(.system(size: 13))
            .lineLimit(2...5)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.dynamicWhite(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline, lineWidth: 1))

            HStack(spacing: 9) {
                if agent.running {
                    Button {
                        app.stop()
                    } label: {
                        Label("停止", systemImage: "stop.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                } else {
                    Button {
                        app.startWorkspaceAgent()
                    } label: {
                        Label("运行 Agent", systemImage: "play.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                    .disabled(agent.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || app.isGenerating)
                }
                Toggle(isOn: Binding(
                    get: { agent.allowDelete },
                    set: { agent.allowDelete = $0; app.settings.agentAllowDelete = $0 }
                )) {
                    Text("允许删除")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                }
                .labelsHidden()
                .tint(Theme.red)
                Spacer()
                if !agent.answer.isEmpty {
                    Button {
                        saveAnswer(agent.answer)
                    } label: {
                        Label("保存回答", systemImage: "square.and.arrow.down")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(GhostButtonStyle())
                }
            }

            if !agent.steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(agent.steps.filter { $0.kind != .final && $0.kind != .thought }.suffix(7))) { step in
                        AgentStepRow(step: step)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.dynamicBlack(0.22)))
            }

            if !agent.answer.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("最终回答")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    Text(agent.answer)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.mint.opacity(0.06)))
            }

            if let error = agent.errorMessage {
                Text(L10n.t(error))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.red)
            }
        }
        .card(radius: 18, padding: 14)
    }

    private func saveAnswer(_ text: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let path = (app.workspace.appWorkspacePath as NSString)
            .appendingPathComponent("agent-answer-\(formatter.string(from: Date())).md")
        do {
            try app.workspace.write(path, data: Data(text.utf8))
            app.banner = "回答已保存到工作区"
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Browser

    private var browserCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(app.workspace.roots) { root in
                        Button {
                            app.workspace.selectedRootID = root.id
                            currentPath = root.path
                            searchResults = nil
                            app.terminalSession.syncWorkingDirectory()
                            load()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: root.id == "app" ? "folder" : (root.engine == .hotd0g ? "eye" : "wrench.and.screwdriver"))
                                Text(L10n.t(root.name))
                                    .lineLimit(1)
                            }
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(app.workspace.selectedRootID == root.id ? Theme.mint : Theme.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(app.workspace.selectedRootID == root.id ? Theme.mint.opacity(0.12) : Theme.dynamicWhite(0.04)))
                            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    goUp()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Theme.dynamicWhite(0.04)))
                }
                .buttonStyle(.plain)
                Text(currentPath)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button {
                    showFileManager = true
                } label: {
                    Label("文件", systemImage: "folder.badge.gearshape")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Theme.mint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Theme.mint.opacity(0.10)))
                }
                .buttonStyle(.plain)
                Menu {
                    Button { showNewFile = true; newName = "" } label: { Label("新建文件", systemImage: "doc.badge.plus") }
                    Button { showNewFolder = true; newName = "" } label: { Label("新建文件夹", systemImage: "folder.badge.plus") }
                    Button { showSkills = true } label: { Label("Skills", systemImage: "sparkles") }
                    Button { showAudit = true } label: { Label("操作日志", systemImage: "text.alignleft") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                }
                Button {
                    load()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                TextField("搜索当前根目录…", text: $searchText)
                    .font(.system(size: 11))
                    .onSubmit { runSearch() }
                if !searchText.isEmpty {
                    Button("清除") { searchText = ""; searchResults = nil }
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textTertiary)
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule().fill(Theme.dynamicWhite(0.035)))

            if let errorMessage {
                Text(L10n.t(errorMessage))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.red)
                    .padding(.vertical, 2)
            }

            let items = searchResults ?? entries
            if items.isEmpty {
                Text(L10n.t(searchResults == nil ? "空目录" : "没有匹配结果"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 22)
            } else {
                VStack(spacing: 1) {
                    ForEach(items) { entry in
                        entryRow(entry)
                        if entry.id != items.last?.id {
                            Rectangle().fill(Theme.hairline).frame(height: 1)
                        }
                    }
                }
            }
        }
        .card(radius: 18, padding: 14)
    }

    private func entryRow(_ entry: WorkspaceEntry) -> some View {
        HStack(spacing: 9) {
            Image(systemName: entry.isDirectory ? "folder.fill" :
                    (isImage(entry.name) ? "photo.fill" : "doc.text.fill"))
                .font(.system(size: 12))
                .foregroundStyle(entry.isDirectory ? Theme.mint : Theme.textSecondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(entry.path)
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if !entry.isDirectory {
                Text(entry.sizeText)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture {
            if entry.isDirectory {
                currentPath = entry.path
                searchResults = nil
                load()
            } else {
                previewEntry = entry
            }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = entry.path
            } label: {
                Label("复制路径", systemImage: "doc.on.doc")
            }
            if app.workspace.canWrite {
                Button(role: .destructive) {
                    deleteTarget = entry
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
        }
    }

    private func activateWorkspace() {
        if currentPath.isEmpty {
            currentPath = app.workspace.selectedRoot?.path ?? app.workspace.appWorkspacePath
        }
        load()
        if app.workspace.tier.isEscape { app.workspace.prepareEscape() }
    }

    private func load() {
        if currentPath.isEmpty {
            currentPath = app.workspace.selectedRoot?.path ?? app.workspace.appWorkspacePath
        }
        do {
            entries = try app.workspace.list(currentPath)
            errorMessage = nil
        } catch {
            entries = []
            errorMessage = error.localizedDescription
        }
    }

    private func goUp() {
        guard let root = app.workspace.root(for: currentPath) else { return }
        if currentPath == root.path { return }
        currentPath = (currentPath as NSString).deletingLastPathComponent
        searchResults = nil
        load()
    }

    private func createFile() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let path = (currentPath as NSString).appendingPathComponent(name)
        do {
            try app.workspace.write(path, data: Data())
            newName = ""
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createFolder() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let path = (currentPath as NSString).appendingPathComponent(name)
        do {
            try app.workspace.mkdir(path)
            newName = ""
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func runSearch() {
        do {
            searchResults = try app.workspace.search(currentPath, query: searchText)
        } catch {
            errorMessage = error.localizedDescription
            searchResults = []
        }
    }

    private func isImage(_ name: String) -> Bool {
        ["png", "jpg", "jpeg", "heic", "gif", "webp", "bmp"].contains((name as NSString).pathExtension.lowercased())
    }

    // MARK: - Terminal

    private var terminalCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("终端", systemImage: "terminal")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                if !TerminalSession.isDeveloper {
                    Text("path-only shell · 无进程列表")
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
                Button {
                    showTerminal = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.mint)
                }
                .buttonStyle(.plain)
            }
            if !terminalOutput.isEmpty {
                ScrollView {
                    Text(terminalOutput)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(height: 150)
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.32)))
            }
            HStack(spacing: 6) {
                Text("$")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.mint)
                TextField("ls / cat README.md / write note.md hello / search 今天的新闻", text: $command)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { runCommand() }
                Button {
                    runCommand()
                } label: {
                    Image(systemName: "return")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.mint)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicWhite(0.04)))
            Text(TerminalSession.isDeveloper
                 ? L10n.t("Developer 版：支持 ls / cd / cat / write / mkdir / rm / find / ps / top 以及完整 a-Shell 终端命令。")
                 : L10n.t("支持 ls / cd / cat / write / mkdir / rm / find / roots / tier / search / fetch / skill / agent。iOS 不提供 ps/top/kill 或任意二进制执行。"))
                .font(.system(size: 8.5))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(2)
        }
        .card(radius: 16, padding: 14)
    }

    private func runCommand() {
        let raw = command.trimmingCharacters(in: .whitespacesAndNewlines)
        command = ""
        guard !raw.isEmpty else { return }
        appendTerminal("$ \(raw)")
        let pieces = raw.split(separator: " ", maxSplits: 1).map(String.init)
        let cmd = pieces.first?.lowercased() ?? ""
        let arg = pieces.count > 1 ? pieces[1] : ""

        switch cmd {
        case "help":
            appendTerminal("ls [path] · cd <path> · cat <path> · write <path> <text> · mkdir <path> · rm <path>")
            appendTerminal("find <path> <query> · roots · tier <0-3> · search <query> · fetch <url> · skill <name> · agent <task> · clear")
        case "clear":
            terminalOutput = ""
        case "pwd":
            appendTerminal(currentPath)
        case "roots":
            for root in app.workspace.roots {
                appendTerminal("\(root.name) [\(root.engine.label)] \(root.path)\(root.readOnly ? " (ro)" : "")")
            }
        case "ls":
            let target = resolve(arg.isEmpty ? currentPath : arg)
            do {
                let items = try app.workspace.list(target)
                appendTerminal(L10n.t("\(target) · \(items.count) 项"))
                for item in items.prefix(60) {
                    appendTerminal("\(item.isDirectory ? "d" : "-") \(item.name)\(item.isDirectory ? "/" : "  \(item.sizeText)")")
                }
            } catch { appendTerminal("ls: \(error.localizedDescription)") }
        case "cd":
            let target = resolve(arg.isEmpty ? (app.workspace.selectedRoot?.path ?? currentPath) : arg)
            do {
                _ = try app.workspace.list(target)
                currentPath = target
                searchResults = nil
                load()
                appendTerminal("cd \(target)")
            } catch { appendTerminal("cd: \(error.localizedDescription)") }
        case "cat":
            let target = resolve(arg)
            do {
                let data = try app.workspace.read(target, maxBytes: 200_000)
                appendTerminal(String(decoding: data, as: UTF8.self))
            } catch { appendTerminal("cat: \(error.localizedDescription)") }
        case "write":
            let writeParts = arg.split(separator: " ", maxSplits: 1).map(String.init)
            guard writeParts.count == 2 else { appendTerminal(L10n.t("用法：write <path> <text>")); break }
            let target = resolve(writeParts[0])
            do {
                try app.workspace.write(target, data: Data(writeParts[1].utf8))
                appendTerminal(L10n.t("写入 \(target)"))
                load()
            } catch { appendTerminal("write: \(error.localizedDescription)") }
        case "mkdir":
            let target = resolve(arg)
            do { try app.workspace.mkdir(target); appendTerminal(L10n.t("创建 \(target)")); load() }
            catch { appendTerminal("mkdir: \(error.localizedDescription)") }
        case "rm":
            let target = resolve(arg)
            do { try app.workspace.remove(target); appendTerminal(L10n.t("删除 \(target)")); load() }
            catch { appendTerminal("rm: \(error.localizedDescription)") }
        case "find":
            let findParts = arg.split(separator: " ", maxSplits: 1).map(String.init)
            guard findParts.count == 2 else { appendTerminal(L10n.t("用法：find <path> <query>")); break }
            do {
                let hits = try app.workspace.search(resolve(findParts[0]), query: findParts[1])
                appendTerminal(L10n.t("找到 \(hits.count) 项"))
                for hit in hits.prefix(60) { appendTerminal(hit.path) }
            } catch { appendTerminal("find: \(error.localizedDescription)") }
        case "tier":
            guard let index = Int(arg), let tier = WorkspaceTier(rawValue: index) else {
                appendTerminal(L10n.t("用法：tier 0|1|2|3"))
                break
            }
            requestTier(tier)
            appendTerminal(L10n.t("切换权限 → \(tier.title)"))
        case "search":
            guard app.settings.webAccessEnabled else { appendTerminal(L10n.t("联网未开启，请先打开“联网”")); break }
            appendTerminal(L10n.t("搜索 \(arg)…"))
            Task { @MainActor in
                do {
                    let hits = try await WebTools.search(arg, limit: 5)
                    for hit in hits { appendTerminal("\(hit.title)\n\(hit.url)\n\(hit.snippet)") }
                } catch { appendTerminal("search: \(error.localizedDescription)") }
            }
        case "fetch":
            guard app.settings.webAccessEnabled else { appendTerminal(L10n.t("联网未开启")); break }
            guard let url = URL(string: arg) else { appendTerminal(L10n.t("URL 无效")); break }
            Task { @MainActor in
                do {
                    let page = try await WebTools.fetch(url)
                    appendTerminal(String(page.text.prefix(4000)))
                } catch { appendTerminal("fetch: \(error.localizedDescription)") }
            }
        case "skill":
            if let skill = app.skills.skill(named: arg) {
                appendTerminal("# \(skill.name)\n\(String(skill.content.prefix(4000)))")
            } else {
                appendTerminal(L10n.t("未找到 Skill：\(arg)"))
            }
        case "agent":
            guard !arg.isEmpty else { appendTerminal(L10n.t("用法：agent <任务>")); break }
            app.workspaceAgent.task = arg
            app.startWorkspaceAgent()
            appendTerminal(L10n.t("Agent 已启动"))
        case "ps":
            if TerminalSession.isDeveloper {
                Task { @MainActor in
                    let output = await SystemProcessTools.psOutput(filter: arg.isEmpty ? nil : arg)
                    appendTerminal(output)
                }
            } else {
                appendTerminal(L10n.t("iOS 沙盒不提供进程列表或任意二进制执行。可用工作区文件工具、Agent、联网搜索；沙盒逃逸档位可浏览漏洞支持的目录。"))
            }
        case "top":
            if TerminalSession.isDeveloper {
                Task { @MainActor in
                    appendTerminal(await SystemProcessTools.topOutput())
                }
            } else {
                appendTerminal(L10n.t("iOS 沙盒不提供进程列表或任意二进制执行。可用工作区文件工具、Agent、联网搜索；沙盒逃逸档位可浏览漏洞支持的目录。"))
            }
        case "kill", "sudo", "ssh":
            if TerminalSession.isDeveloper {
                if cmd == "ssh" {
                    appendTerminal(L10n.t("请在终端页使用 ssh / sshd；这里仅提供工作区快捷命令。"))
                } else {
                    appendTerminal(L10n.t("iOS 沙盒不提供 kill/sudo；进程信息可用 ps。"))
                }
            } else {
                appendTerminal(L10n.t("iOS 沙盒不提供进程列表或任意二进制执行。可用工作区文件工具、Agent、联网搜索；沙盒逃逸档位可浏览漏洞支持的目录。"))
            }
        default:
            appendTerminal(L10n.t("未知命令：\(cmd)。输入 help 查看。"))
        }
    }

    private func resolve(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("/") { return trimmed }
        if trimmed.isEmpty { return currentPath }
        return (currentPath as NSString).appendingPathComponent(trimmed)
    }

    private func appendTerminal(_ line: String) {
        terminalOutput += line + "\n"
        if terminalOutput.count > 300_000 {
            terminalOutput = String(terminalOutput.suffix(240_000))
        }
    }
}

private struct AgentStepRow: View {
    let step: AgentStep

    private var color: Color {
        switch step.kind {
        case .user: return Theme.cyan
        case .thought: return Theme.textTertiary
        case .tool: return Theme.amber
        case .result: return Theme.textSecondary
        case .final: return Theme.mint
        case .error: return Theme.red
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(color).frame(width: 5, height: 5).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t(step.title))
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(color)
                if !step.detail.isEmpty {
                    Text(L10n.t(step.detail))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
