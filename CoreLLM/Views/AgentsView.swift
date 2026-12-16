import SwiftUI
import UniformTypeIdentifiers

struct AgentsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var showImporter = false
    @State private var viewing: AgentProfile?
    @State private var deleteTarget: AgentProfile?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        intro
                        defaultRow
                        ForEach(app.agentProfiles.profiles) { profile in
                            row(profile)
                        }
                        Text(L10n.t("目录：\(app.agentProfiles.directory.path)"))
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.top, 4)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Agents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showImporter = true
                    } label: {
                        Label("导入", systemImage: "doc.badge.plus")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.mint)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(Theme.mint)
                }
            }
            .onAppear { app.agentProfiles.load() }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [UTType(filenameExtension: "md") ?? .plainText, .plainText],
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        app.agentProfiles.importProfile(from: url)
                        if let active = app.agentProfiles.activeProfile {
                            app.selectAgent(active)
                        }
                    }
                case .failure(let error):
                    app.errorMessage = "导入 Agent 失败：\(error.localizedDescription)"
                }
            }
            .sheet(item: $viewing) { profile in
                AgentDetailView(profile: profile).keyboardDismissOverlay()
            }
            .confirmationDialog(L10n.t("删除 \(deleteTarget?.name ?? "Agent")？"),
                                isPresented: Binding(get: { deleteTarget != nil },
                                                     set: { if !$0 { deleteTarget = nil } }),
                                titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    if let target = deleteTarget { app.agentProfiles.remove(target) }
                    deleteTarget = nil
                }
                Button("取消", role: .cancel) { deleteTarget = nil }
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("导入 Agent 的 Markdown 定义，给对话页的 Agent 模式使用。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
            Text("""
            ---
            name: Code Reviewer
            description: 审查工作区代码
            tools: list, read, write, search
            permission: appReadWrite
            ---
            你是一名严格的代码审查员……
            """)
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(Theme.textTertiary)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.dynamicBlack(0.25)))
        }
        .card(radius: 16, padding: 14)
    }

    private var defaultRow: some View {
        Button {
            app.selectAgent(nil)
        } label: {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.mint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("默认 Agent")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("内置工作区代理，权限由对话页的四档选择控制")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                if app.agentProfiles.activeID == nil {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.mint)
                }
            }
            .card(radius: 14, padding: 12)
        }
        .buttonStyle(.plain)
    }

    private func row(_ profile: AgentProfile) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "person.crop.square")
                .font(.system(size: 14))
                .foregroundStyle(Theme.cyan)
            VStack(alignment: .leading, spacing: 3) {
                Text(profile.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(profile.description)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let permission = profile.permission {
                        Text(permission.chatTitle)
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Theme.amber)
                    }
                    if let tools = profile.tools {
                        Text(tools.sorted().joined(separator: ", "))
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer()
            if app.agentProfiles.activeID == profile.id {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.mint)
            }
            Menu {
                Button { viewing = profile } label: { Label("查看指令", systemImage: "eye") }
                Button(role: .destructive) { deleteTarget = profile } label: { Label("删除", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 24, height: 24)
            }
        }
        .card(radius: 14, padding: 12)
        .contentShape(Rectangle())
        .onTapGesture { app.selectAgent(profile) }
    }
}

private struct AgentDetailView: View {
    let profile: AgentProfile
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(profile.description)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                        if let tools = profile.tools {
                            Text(L10n.t("工具：\(tools.sorted().joined(separator: ", "))"))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        Text(profile.instructions)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                    }
                    .padding(16)
                }
            }
            .navigationTitle(profile.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.foregroundStyle(Theme.mint)
                }
            }
        }
    }
}
