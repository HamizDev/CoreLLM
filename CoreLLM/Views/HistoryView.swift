import SwiftUI

struct HistoryView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var renameTarget: Conversation?
    @State private var renameText = ""
    @State private var deleteTarget: Conversation?
    @State private var showWorkspaceChoice = false

    private var filtered: [Conversation] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return app.conversations }
        return app.conversations.filter {
            $0.title.localizedCaseInsensitiveContains(text) ||
            $0.preview.localizedCaseInsensitiveContains(text)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                content
            }
            .navigationTitle("历史对话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showWorkspaceChoice = true
                    } label: {
                        Label("新对话", systemImage: "square.and.pencil")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.mint)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(Theme.mint)
                }
            }
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "搜索标题或内容")
        }
        .alert("重命名对话", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("对话标题", text: $renameText)
            Button("保存") {
                if let target = renameTarget {
                    app.renameConversation(target.id, title: renameText)
                }
                renameTarget = nil
            }
            Button("取消", role: .cancel) { renameTarget = nil }
        }
        .confirmationDialog("删除这个对话？", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        ), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let target = deleteTarget {
                    app.deleteConversation(target.id)
                }
                deleteTarget = nil
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("删除后无法恢复，模型文件不会受影响。")
        }
        .sheet(isPresented: $showWorkspaceChoice) {
            WorkspaceChoiceView()
        }
    }

    @ViewBuilder
    private var content: some View {
        if filtered.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.textTertiary)
                Text(L10n.t(query.isEmpty ? "还没有历史对话" : "没有匹配的对话"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                Text("每次发送后会自动存档，点击历史对话即可接着聊。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(filtered) { conversation in
                        row(conversation)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 30)
            }
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Text(conversation.title == "新对话" ? L10n.t("新对话") : conversation.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                if conversation.id == app.currentConversationID {
                    Text("当前")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.mint)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.mint.opacity(0.12)))
                }
                Spacer(minLength: 8)
                Text(Self.dateText(conversation.updatedAt))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                Menu {
                    Button {
                        renameTarget = conversation
                        renameText = conversation.title
                    } label: {
                        Label("重命名", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        deleteTarget = conversation
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Theme.dynamicWhite(0.04)))
                }
            }

            Text(conversation.preview)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 6) {
                Text(L10n.t(conversation.messageCountText))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                if let model = conversation.modelName, !model.isEmpty {
                    Text("·").foregroundStyle(Theme.textTertiary)
                    Text(L10n.t(model))
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .card(radius: 16, padding: 13)
        .contentShape(Rectangle())
        .onTapGesture {
            app.openConversation(conversation)
            dismiss()
        }
    }

    private static func dateText(_ date: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "HH:mm"
            return L10n.t("今天 \(formatter.string(from: date))")
        }
        if calendar.isDateInYesterday(date) {
            formatter.dateFormat = "HH:mm"
            return L10n.t("昨天 \(formatter.string(from: date))")
        }
        formatter.dateFormat = "MM-dd"
        return formatter.string(from: date)
    }
}
