import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @State private var showSkills = false
    @State private var storageSummary = StorageCleaner.Summary()
    @State private var scanningStorage = false
    @State private var showClearWorkspaceConfirm = false
    @State private var showClearAttachmentsConfirm = false

    var body: some View {
        @Bindable var app = app
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        deviceBestPresetCard
                        appearanceCard
                        modelCard
                        thinkingCard
                        inferenceCard
                        samplingCard
                        promptCard.id("promptCard")
                        networkCard
                        backgroundPiPCard
                        storageCleanerCard
                        diagnosticsCard
                        aboutCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 110)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear {
                    refreshStorageSummary()
                    guard ProcessInfo.processInfo.arguments.contains("--scroll-prompt") else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                        withAnimation { proxy.scrollTo("promptCard", anchor: .top) }
                    }
                }
            }
        }
        .alert("清空 Workspace 工作区？", isPresented: $showClearWorkspaceConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认清空", role: .destructive) {
                let freed = StorageCleaner.clearWorkspaceContents()
                refreshStorageSummary()
                app.banner = "已清空工作区，释放 \(Hardware.formatBytes(freed))"
            }
        } message: {
            Text("仅删除 Documents/Workspace 里的文件和项目，不会删除已下载的 GGUF 模型、聊天记录、Agent 配置和 API Key。")
        }
        .alert("清空对话本地附件？", isPresented: $showClearAttachmentsConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认清空", role: .destructive) {
                let freed = StorageCleaner.clearChatAttachments()
                refreshStorageSummary()
                app.banner = "已清理对话本地附件，释放 \(Hardware.formatBytes(freed))"
            }
        } message: {
            Text("仅删除聊天里保留在本地的原始二进制附件文件，不会删除文字聊天记录、模型、Workspace 或 Agent 配置。")
        }
        .sheet(isPresented: Binding(
            get: { app.showDiagnostics },
            set: { app.showDiagnostics = $0 }
        )) {
            NavigationStack {
                DiagnosticsView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { app.showDiagnostics = false }
                                .foregroundStyle(Theme.mint)
                        }
                    }
            }
        }
        .sheet(isPresented: $showSkills) {
            SkillsView().keyboardDismissOverlay()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("设置")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Text("推理参数、上下文与设备诊断")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private var deviceBestPresetCard: some View {
        SettingsCard(title: "\(Hardware.marketingName) 最佳配置", icon: "wand.and.stars") {
            VStack(alignment: .leading, spacing: 10) {
                Text("针对 A19 Pro / 12GB 统一内存与 iOS 27.3 调优：8K 上下文、Q8_0 KV、Flash Attention、Metal 全层卸载、2P 解码 / 4 批处理、1024/512 预填、4096 最大输出、完整显示思考过程、PiP 后台保活与自动清理临时文件。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(2)
                HStack(spacing: 6) {
                    MetricChip(icon: "cpu", text: Hardware.chipName, color: Theme.mint)
                    MetricChip(icon: "bolt.fill", text: Hardware.inferenceProfile.label, color: Theme.cyan)
                    Spacer()
                }
                Button {
                    app.apply17ProMaxBestPreset()
                } label: {
                    HStack {
                        Spacer()
                        Label("一键应用本机最佳设置", systemImage: "checkmark.seal.fill")
                        Spacer()
                    }
                }
                .buttonStyle(GradientButtonStyle())
            }
        }
    }

    private var appearanceCard: some View {
        SettingsCard(title: "外观模式", icon: "circle.lefthalf.filled") {
            VStack(alignment: .leading, spacing: 10) {
                Text("自动跟随系统外观，或手动指定普通模式（白色背景）与暗黑模式（黑色背景）。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Picker("外观模式", selection: Binding(
                    get: { app.settings.colorSchemeMode ?? "auto" },
                    set: { app.settings.colorSchemeMode = $0 }
                )) {
                    Text("自动（跟随系统）").tag("auto")
                    Text("普通（白）").tag("light")
                    Text("暗黑（黑）").tag("dark")
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private var modelCard: some View {
        SettingsCard(title: "当前模型", icon: "cpu") {
            if app.cloud.enabled {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.t("云端 API") + " · " + app.cloud.provider.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(app.cloud.effectiveModelID + " · " + L10n.t(app.cloud.effectiveProtocol.title))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Button("管理") { app.selectedTab = 1 }
                        .buttonStyle(GhostButtonStyle())
                    Button("切回本地") { app.setCloudEnabled(false) }
                        .buttonStyle(GhostButtonStyle())
                }
            } else if app.settings.useSystemModel {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Apple 系统模型")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(L10n.t(app.systemAvailability))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { true }, set: { _ in app.setSystemMode(false) }))
                        .labelsHidden()
                        .tint(Theme.mint)
                }
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.t(app.selectedModel?.displayName ?? "未选择"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(L10n.t(app.statusLine))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    if app.loadedModelID != nil {
                        Button("卸载") { app.unloadModel() }
                            .buttonStyle(GhostButtonStyle())
                    } else {
                        Button("加载") { app.loadModel() }
                            .buttonStyle(GradientButtonStyle())
                            .disabled(app.selectedModel == nil)
                    }
                }
                if app.loadedModelID != nil {
                    HStack {
                        Button("按当前参数重载") { app.loadModel() }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.mint)
                            .buttonStyle(.plain)
                        Spacer()
                        Text("修改上下文 / KV 后需重载")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.top, 2)
                }
                HStack {
                    Toggle(isOn: Binding(
                        get: { app.settings.useSystemModel },
                        set: { app.setSystemMode($0) }
                    )) {
                        Text("改用系统模型（ANE）")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .tint(Theme.cyan)
                    .disabled(!app.systemAvailable)
                }
                .padding(.top, 2)
            }
        }
    }

    private var thinkingCard: some View {
        SettingsCard(title: "思考与执行过程", icon: "brain.head.profile") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(
                    get: { app.settings.thinking },
                    set: { app.settings.thinking = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("让模型先思考再回答")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Qwen3.5 会生成 <think> 推理块，复杂排查质量更高。")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.mint)

                Toggle(isOn: Binding(
                    get: { app.settings.alwaysExpandThinking ?? true },
                    set: { app.settings.alwaysExpandThinking = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("完整展开思考与工具执行过程")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("实时展开思考全文、当前正在执行的工具/命令与完整结果，不再折叠截断。")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.cyan)
            }
        }
    }

    private var inferenceCard: some View {
        SettingsCard(title: "推理引擎", icon: "bolt.fill") {
            VStack(alignment: .leading, spacing: 12) {
                Text("上下文长度")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Picker("上下文", selection: Binding(
                    get: { app.settings.contextSize },
                    set: { app.settings.contextSize = $0 }
                )) {
                    ForEach(AppSettings.contextChoices, id: \.self) { value in
                        Text("\(value / 1024)K").tag(value)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("KV 缓存精度")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Picker("KV", selection: Binding(
                        get: { app.settings.kvType },
                        set: { app.settings.kvType = $0 }
                    )) {
                        Text("F16 · 最稳").tag("f16")
                        Text("Q8_0 · 推荐").tag("q8_0")
                        Text("Q4_0 · 最省").tag("q4_0")
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.mint)
                }

                Toggle(isOn: Binding(
                    get: { app.settings.flashAttention },
                    set: { app.settings.flashAttention = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Flash Attention")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Metal 上的分块注意力，长上下文更快、更省内存。")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.mint)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GPU 层数")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("全部层常驻 Metal（-1）")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Text("ALL")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.mint)
                }

                HStack {
                    Text("CPU 线程")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Stepper(value: Binding(
                        get: { app.settings.threads },
                        set: { app.settings.threads = $0 }
                    ), in: 1...6) {
                        Text("\(app.settings.threads)")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .fixedSize()
                }

                if app.loadedModelID != nil {
                    Button("应用并重载模型") { app.loadModel() }
                        .buttonStyle(GhostButtonStyle())
                }
            }
        }
    }

    private var samplingCard: some View {
        SettingsCard(title: "采样", icon: "dial.medium") {
            VStack(spacing: 13) {
                sliderRow("温度", value: Binding(get: { app.settings.temperature }, set: { app.settings.temperature = $0 }), range: 0...2, step: 0.05, format: "%.2f")
                sliderRow("Top P", value: Binding(get: { app.settings.topP }, set: { app.settings.topP = $0 }), range: 0.1...1, step: 0.01, format: "%.2f")
                sliderRow("Top K", value: Binding(get: { Double(app.settings.topK) }, set: { app.settings.topK = Int($0) }), range: 0...100, step: 1, format: "%.0f")
                sliderRow("Min P", value: Binding(get: { app.settings.minP }, set: { app.settings.minP = $0 }), range: 0...0.5, step: 0.01, format: "%.2f")
                sliderRow("重复惩罚", value: Binding(get: { app.settings.repeatPenalty }, set: { app.settings.repeatPenalty = $0 }), range: 1...1.5, step: 0.01, format: "%.2f")
                // 本地模型最大输出上限 1M（实际生成仍受上下文窗口约束）；云端不设固定上限。
                sliderRow("最大输出", value: Binding(get: { Double(app.settings.maxTokens) }, set: { app.settings.maxTokens = Int($0) }), range: 256...1_000_000, step: 64, format: "%.0f")
            }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: String) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(L10n.t(title))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.mint)
            }
            Slider(value: value, in: range, step: step)
                .tint(Theme.mint)
        }
    }

    private var promptCard: some View {
        SettingsCard(title: "系统提示词", icon: "text.quote") {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("预设")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Picker("", selection: promptModeBinding) {
                        Text("自动（本地 / 云端）").tag("auto")
                        Text("自定义").tag("custom")
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.mint)
                }

                if app.settings.resolvedPromptMode == .auto {
                    Text(app.cloud.enabled ? "当前：云端预设" : "当前：本地预设")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.mint)
                    ScrollView {
                        Text(app.effectiveSystemPrompt)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(minHeight: 110, maxHeight: 180)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.dynamicBlack(0.22))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline, lineWidth: 1))
                    )
                    Button {
                        app.settings.systemPrompt = app.effectiveSystemPrompt
                        app.settings.systemPromptMode = SystemPromptMode.custom.rawValue
                    } label: {
                        Label("自定义此预设", systemImage: "square.and.pencil")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.mint)
                    }
                    .buttonStyle(.plain)
                } else {
                    TextEditor(text: Binding(
                        get: { app.settings.systemPrompt },
                        set: {
                            app.settings.systemPrompt = $0
                            app.settings.systemPromptMode = SystemPromptMode.custom.rawValue
                        }
                    ))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 130)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.dynamicBlack(0.22))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline, lineWidth: 1))
                    )
                    HStack {
                        Text("编辑内容会保存为自定义预设。")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.textTertiary)
                        Spacer()
                        Button("恢复自动预设") {
                            app.settings.systemPromptMode = SystemPromptMode.auto.rawValue
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.mint)
                        .buttonStyle(.plain)
                    }
                }

                Text("自动模式会在启用云端 API 时切换到云端预设；预设跟随 App 语言。")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private var networkSummary: String {
        let state = app.settings.webAccessEnabled ? L10n.t("开") : L10n.t("关")
        if L10n.isChinese {
            return "当前联网：\(state) · Skills：\(app.skills.skills.count) 个（启用 \(app.skills.enabledSkills.count)）"
        }
        return "Web: \(state) · Skills: \(app.skills.skills.count) (\(app.skills.enabledSkills.count) enabled)"
    }

    private var promptModeBinding: Binding<String> {
        Binding(
            get: { app.settings.resolvedPromptMode.rawValue },
            set: { newValue in
                if newValue == SystemPromptMode.custom.rawValue,
                   app.settings.resolvedPromptMode == .auto {
                    app.settings.systemPrompt = app.effectiveSystemPrompt
                }
                app.settings.systemPromptMode = newValue
            }
        )
    }

    private var backgroundPiPCard: some View {
        SettingsCard(title: "后台运行（画中画悬浮窗）", icon: "pip") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(
                    get: { app.settings.backgroundPiPEnabled ?? false },
                    set: { app.setBackgroundPiPEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("模型后台运行时显示 PiP 悬浮窗")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("开启后，本地模型生成、云端请求或 Agent 工具运行时自动启动画中画悬浮窗，切到后台或锁屏后继续推理/调用工具；任务完成自动关闭悬浮窗。")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.mint)
                HStack(spacing: 6) {
                    Image(systemName: CorePiPController.isSupported ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(CorePiPController.isSupported ? Theme.mint : Theme.amber)
                    Text(CorePiPController.isSupported
                         ? L10n.t("当前设备支持画中画（PiP）· 需要系统「设置 → 通用 → 画中画」处于开启状态")
                         : L10n.t("当前设备或系统不支持画中画（PiP）"))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
    }

    private var networkCard: some View {
        SettingsCard(title: "联网与 Skills", icon: "globe") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(
                    get: { app.settings.webAccessEnabled },
                    set: { app.settings.webAccessEnabled = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("对话联网检索")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("发送时用 Bing / 百度检索并把结果注入上下文；查询内容会发送给搜索引擎。")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.mint)

                Toggle(isOn: Binding(
                    get: { app.settings.skillsInChat },
                    set: { app.settings.skillsInChat = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("对话中注入已启用的 Skills")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("工作区 Agent 也可以通过 load_skill 按需加载。")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.mint)

                Toggle(isOn: Binding(
                    get: { app.workspaceAgent.allowDelete },
                    set: { value in
                        app.workspaceAgent.allowDelete = value
                        app.settings.agentAllowDelete = value
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("允许 Agent 删除文件")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("默认关闭；只读档位仍然会拒绝删除。")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.red)

                HStack(spacing: 9) {
                    Button {
                        showSkills = true
                    } label: {
                        Label("管理 Skills", systemImage: "sparkles")
                    }
                    .buttonStyle(GhostButtonStyle())

                    Button {
                        app.selectedTab = 2
                    } label: {
                        Label(L10n.t("工作区 · \(app.workspace.tier.title)"), systemImage: "folder.badge.gearshape")
                    }
                    .buttonStyle(GhostButtonStyle())
                    Spacer()
                }

                Text(networkSummary)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private var storageCleanerCard: some View {
        SettingsCard(title: "存储与中间文件清理", icon: "trash.slash") {
            VStack(alignment: .leading, spacing: 11) {
                Text("安全清理调试、编译、下载过程中产生的临时与中间垃圾，绝不删除已下载的 GGUF 模型、聊天记录、Agent 配置和 API Key。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(2)

                VStack(spacing: 6) {
                    storageRow("临时文件与缓存（/tmp · Caches · 下载残片）",
                               bytes: storageSummary.tempAndCacheBytes + storageSummary.incompleteDownloadBytes)
                    storageRow("工作区构建中间产物（build · .o · DerivedData · __pycache__）",
                               bytes: storageSummary.buildArtifactBytes)
                    storageRow("Workspace 工作区总占用",
                               bytes: storageSummary.workspaceTotalBytes)
                    storageRow("对话本地附件占用（.Attachments）",
                               bytes: storageSummary.chatAttachmentBytes)
                }

                Toggle(isOn: Binding(
                    get: { app.settings.autoCleanTempFiles ?? true },
                    set: { app.settings.autoCleanTempFiles = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("任务完成后自动清理临时文件")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Agent / 编译任务结束时自动清理 /tmp 残留。")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.mint)

                HStack(spacing: 8) {
                    Button {
                        let freed = StorageCleaner.cleanAllIntermediate()
                        refreshStorageSummary()
                        app.banner = freed > 0
                            ? "已清理中间垃圾，释放 \(Hardware.formatBytes(freed))"
                            : "当前很干净，没有可清理的中间垃圾"
                    } label: {
                        Label("一键清理中间垃圾（\(Hardware.formatBytes(storageSummary.totalCleanableBytes))）",
                              systemImage: "sparkles")
                    }
                    .buttonStyle(GradientButtonStyle())

                    Button {
                        refreshStorageSummary()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(scanningStorage)
                }

                HStack(spacing: 8) {
                    Button("仅清构建产物") {
                        let freed = StorageCleaner.cleanBuildArtifacts()
                        refreshStorageSummary()
                        app.banner = "已清理构建产物，释放 \(Hardware.formatBytes(freed))"
                    }
                    .buttonStyle(GhostButtonStyle())

                    Button("清空整个 Workspace") {
                        showClearWorkspaceConfirm = true
                    }
                    .buttonStyle(GhostButtonStyle())
                    .foregroundStyle(Theme.red)

                    if storageSummary.chatAttachmentBytes > 0 {
                        Button("清本地附件") {
                            showClearAttachmentsConfirm = true
                        }
                        .buttonStyle(GhostButtonStyle())
                        .foregroundStyle(Theme.amber)
                    }
                    Spacer()
                }
            }
        }
    }

    private func storageRow(_ title: String, bytes: UInt64) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(2)
            Spacer(minLength: 8)
            Text(Hardware.formatBytes(bytes))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(bytes > 50_000_000 ? Theme.amber : Theme.textPrimary)
        }
    }

    private func refreshStorageSummary() {
        scanningStorage = true
        DispatchQueue.global(qos: .utility).async {
            let result = StorageCleaner.scan()
            DispatchQueue.main.async {
                storageSummary = result
                scanningStorage = false
            }
        }
    }

    private var diagnosticsCard: some View {
        SettingsCard(title: "性能与诊断", icon: "stethoscope") {
            VStack(spacing: 10) {
                HStack {
                    MetricChip(icon: "memorychip", text: "\(Hardware.formatGB(Hardware.availableGB())) 可用")
                    MetricChip(icon: "thermometer.medium", text: Hardware.thermalText)
                    Spacer()
                }
                Button {
                    app.showDiagnostics = true
                } label: {
                    HStack {
                        Label("打开诊断面板", systemImage: "waveform.path.ecg")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.dynamicWhite(0.04)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var aboutCard: some View {
        SettingsCard(title: "关于", icon: "info.circle") {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("CoreLLM").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("1.0.2 · llama.cpp b13171").font(.system(size: 9, design: .monospaced)).foregroundStyle(Theme.textTertiary)
                }
                Text("本地推理优先；启用云端 API 后，聊天内容和 API Key 的使用会按所选服务商的条款处理。")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                    .lineSpacing(2)
                HStack(spacing: 6) {
                    MetricChip(icon: "iphone", text: Hardware.deviceIdentifier)
                    MetricChip(icon: "cpu", text: Hardware.metalName)
                }
            }
        }
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.mint)
                Text(L10n.t(title))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
            }
            content
        }
        .card(radius: 18, padding: 15)
    }
}
