import SwiftUI
import UniformTypeIdentifiers

struct SkillsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var showImporter = false
    @State private var viewing: Skill?
    @State private var deleteTarget: Skill?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        intro
                        if app.skills.skills.isEmpty {
                            empty
                        } else {
                            ForEach(app.skills.skills) { skill in
                                row(skill)
                            }
                        }
                        Text(L10n.t("目录：\(app.skills.directory.path)"))
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.top, 4)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Skills")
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
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.plainText, UTType(filenameExtension: "md") ?? .plainText],
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { app.skills.importSkill(from: url) }
                case .failure(let error):
                    app.errorMessage = "导入 Skill 失败：\(error.localizedDescription)"
                }
            }
            .sheet(item: $viewing) { skill in
                SkillDetailView(skill: skill).keyboardDismissOverlay()
            }
            .confirmationDialog(L10n.t("删除 \(deleteTarget?.name ?? "Skill")？"),
                                isPresented: Binding(get: { deleteTarget != nil },
                                                     set: { if !$0 { deleteTarget = nil } }),
                                titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    if let target = deleteTarget { app.skills.remove(target) }
                    deleteTarget = nil
                }
                Button("取消", role: .cancel) { deleteTarget = nil }
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { app.settings.skillsInChat },
                set: { app.settings.skillsInChat = $0 }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("在对话中自动注入已启用的 Skills")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Agent 也可以随时用 load_skill 工具按需加载。")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .tint(Theme.mint)
            Text("Skill 是 Markdown 文件（可带 name/description frontmatter），放在 App 的 Documents/Skills 或从“文件”导入。")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(2)
        }
        .card(radius: 16, padding: 14)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.textTertiary)
            Text("还没有 Skill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Text("导入一个 .md 文件，模型就能在对话或工作区中按需加载它。")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .card(radius: 16, padding: 14)
    }

    private func row(_ skill: Skill) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: Binding(
                get: { skill.enabled },
                set: { _ in app.skills.toggle(skill) }
            ))
            .labelsHidden()
            .tint(Theme.mint)
            VStack(alignment: .leading, spacing: 3) {
                Text(skill.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(skill.description)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(2)
                Text(L10n.t("\(skill.content.count) 字 · \(skill.id)"))
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            Menu {
                Button { viewing = skill } label: { Label("查看", systemImage: "eye") }
                Button(role: .destructive) { deleteTarget = skill } label: { Label("删除", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 24, height: 24)
            }
        }
        .card(radius: 14, padding: 12)
        .contentShape(Rectangle())
        .onTapGesture { viewing = skill }
    }
}

private struct SkillDetailView: View {
    let skill: Skill
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(skill.description)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                        Text(skill.content)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(16)
                }
            }
            .navigationTitle(skill.name)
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
