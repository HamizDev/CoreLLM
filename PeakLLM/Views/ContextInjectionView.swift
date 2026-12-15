import SwiftUI
import UniformTypeIdentifiers

struct ContextInjectionView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var showImporter = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 12) {
                    Text("注入的上下文会附加到之后的每次请求。使用云端 API 时会发送给所选服务商；使用本地模型时不会离开设备。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineSpacing(2)

                    TextEditor(text: $text)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .frame(minHeight: 220)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.dynamicBlack(0.22))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Theme.hairline, lineWidth: 1)
                                )
                        )

                    HStack(spacing: 10) {
                        Text(L10n.t("\(text.count) 字"))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                        Spacer()
                        Button {
                            showImporter = true
                        } label: {
                            Label("从文件导入", systemImage: "doc.badge.plus")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.mint)
                        }
                        .buttonStyle(.plain)
                        Button("清空") {
                            text = ""
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.red)
                        .buttonStyle(.plain)
                    }

                    if let errorText {
                        Text(L10n.t(errorText))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.red)
                    }

                    Spacer(minLength: 0)
                }
                .padding(16)
            }
            .navigationTitle("上下文注入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        app.setInjectedContext(text)
                        app.banner = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "已清空注入上下文"
                            : "已更新注入上下文"
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.mint)
                }
            }
            .onAppear { text = app.injectedContext }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: Self.fileTypes,
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        guard let value = String(data: data, encoding: .utf8) else {
                            errorText = "文件不是 UTF-8 文本"
                            return
                        }
                        if !text.isEmpty { text += "\n\n" }
                        text += value
                        errorText = nil
                    } catch {
                        errorText = "读取文件失败：\(error.localizedDescription)"
                    }
                case .failure(let error):
                    errorText = "选择文件失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private static var fileTypes: [UTType] {
        var types: [UTType] = [.plainText, .sourceCode, .json, .text]
        if let markdown = UTType(filenameExtension: "md") { types.append(markdown) }
        return types
    }
}
