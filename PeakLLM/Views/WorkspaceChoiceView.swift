import SwiftUI

struct WorkspaceChoiceView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var showBrowser = false
    @State private var selectedPath: String?
    @State private var previousTier: WorkspaceTier?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("选择工作区")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        Text("新对话将使用所选目录；文件工具和终端会按沙盒规则自动切换权限。")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                            .lineSpacing(2)
                    }

                    Button {
                        dismiss()
                        app.newChat(workspaceURL: nil)
                    } label: {
                        choiceCard(title: "默认工作区",
                                   subtitle: app.workspace.appWorkspacePath,
                                   detail: "App 沙盒内 · 自动使用 App 读写",
                                   icon: "folder.badge.gearshape",
                                   color: Theme.mint)
                    }
                    .buttonStyle(.plain)

                    Button {
                        previousTier = app.workspace.tier
                        if app.workspace.tier != .escapeFull {
                            app.workspace.setTier(.escapeFull)
                        }
                        showBrowser = true
                    } label: {
                        choiceCard(title: "自定义工作区",
                                   subtitle: "使用内置文件管理器选择",
                                   detail: "App 沙盒内 → App 读写；沙盒外 → 逃逸完整",
                                   icon: "folder.badge.plus",
                                   color: Theme.cyan)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 7) {
                        Label("规则", systemImage: "info.circle")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Text("• App 沙盒内（Documents / Library / tmp）默认 App 读写。\n• App 沙盒外默认沙盒逃逸完整；实际可访问范围由 Hotd0g / worse_query 决定。\n• 选择后会切换当前对话的工作区根目录，Agent、终端和文件工具都使用它。")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                            .lineSpacing(3)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.dynamicWhite(0.03)))

                    Spacer(minLength: 0)
                }
                .padding(18)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("--workspace-browser"),
               previousTier == nil {
                previousTier = app.workspace.tier
                if app.workspace.tier != .escapeFull {
                    app.workspace.setTier(.escapeFull)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    showBrowser = true
                }
            }
        }
        .fullScreenCover(isPresented: $showBrowser, onDismiss: {
            if let path = selectedPath {
                selectedPath = nil
                dismiss()
                app.newChat(workspaceURL: URL(fileURLWithPath: path))
            } else if let previousTier {
                app.workspace.setTier(previousTier)
                self.previousTier = nil
            }
        }) {
            NavigationStack {
                WorkspaceBrowserView { path in
                    selectedPath = path
                }
            }
        }
    }

    private func choiceCard(title: String,
                             subtitle: String,
                             detail: String,
                             icon: String,
                             color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t(title))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(L10n.t(subtitle))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(2)
                Text(L10n.t(detail))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Theme.dynamicWhite(0.035))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.hairline, lineWidth: 1))
        )
    }
}
