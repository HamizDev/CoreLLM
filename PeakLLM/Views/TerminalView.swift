import SwiftUI
import UIKit

struct TerminalView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var historyIndex = -1
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var session = app.terminalSession
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            Text(session.transcript.isEmpty ? L10n.t(welcome) : session.transcript)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(red: 0.80, green: 0.86, blue: 0.82))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .padding(12)
                                .id("bottom")
                        }
                        .onChange(of: session.transcript) { _, _ in
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                        .onChange(of: session.busy) { _, _ in
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }

                    Rectangle().fill(Theme.dynamicWhite(0.08)).frame(height: 1)

                    HStack(spacing: 6) {
                        Text("\(session.prompt) $")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(Theme.mint)
                            .lineLimit(1)
                        TextField("输入命令，help 查看全部", text: $input)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.white)
                            .tint(Theme.mint)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($focused)
                            .onSubmit { send() }
                        if session.busy {
                            ProgressView().controlSize(.mini).tint(Theme.mint)
                        } else {
                            Button {
                                send()
                            } label: {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.system(size: 19))
                                    .foregroundStyle(Theme.mint)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Theme.dynamicWhite(0.05))

                    HStack(spacing: 8) {
                        Button { history(-1) } label: { Image(systemName: "chevron.up") }
                            .disabled(session.history.isEmpty)
                        Button { history(1) } label: { Image(systemName: "chevron.down") }
                            .disabled(session.history.isEmpty)
                        Menu {
                            ForEach(["help", "sbxhelp", "sbx_status", "sbx_probe", "ls", "pwd", "neofetch", "df"], id: \.self) { command in
                                Button(command) {
                                    input = command
                                    focused = true
                                }
                            }
                        } label: {
                            Label("快捷", systemImage: "terminal")
                        }
                        Spacer()
                        Text(session.busy ? "running…" : "permission-aware shell · no fork")
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black)
                }
            }
            .navigationTitle("Terminal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清空") { app.terminalSession.clear() }
                        .foregroundStyle(Theme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(Theme.mint)
                }
                ToolbarItem(placement: .bottomBar) {
                    Text("\(app.workspace.tier.chatTitle) · \(app.workspace.roots.count) roots")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .onAppear { focused = true }
    }

    private var welcome: String {
        """
        CoreLLM Terminal
        in-process · no fork · iOS sandbox aware
        tier: \(app.workspace.tier.title) · roots: \(app.workspace.roots.count)
        输入 help 查看命令，sbxhelp 查看沙盒扩展命令。
        """
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !app.terminalSession.busy else { return }
        input = ""
        historyIndex = -1
        Task { @MainActor in
            await app.terminalSession.run(text)
            focused = true
        }
    }

    private func history(_ direction: Int) {
        guard !app.terminalSession.history.isEmpty else { return }
        if historyIndex == -1 { historyIndex = app.terminalSession.history.count }
        historyIndex = max(0, min(app.terminalSession.history.count, historyIndex + direction))
        if historyIndex < app.terminalSession.history.count {
            input = app.terminalSession.history[historyIndex]
        }
    }
}
