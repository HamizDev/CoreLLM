import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import PDFKit
import ImageIO
import Vision

struct ChatView: View {
    @Environment(AppState.self) private var app
    @State private var input = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var isTakingPhoto = false
    @Environment(\.accessibilityReduceMotion) private var reduceComposerMotion
    @State private var attachedImage: Data?
    @State private var attachedImageName: String?
    @State private var attachedBinaryFile: Data?
    @State private var stagedOriginal: StagedChatAttachment?
    @State private var attachedFileText: String?
    @State private var attachedFileName: String?
    @State private var showFileImporter = false
    @State private var isReadingFile = false
    @State private var fileImportError: String?
    @State private var fileImportTruncated = false
    @State private var showSkills = ProcessInfo.processInfo.arguments.contains("--skills")
    @State private var showAgents = ProcessInfo.processInfo.arguments.contains("--agents")
    @State private var showContextInjection = ProcessInfo.processInfo.arguments.contains("--context-inject")
    @State private var showWorkspaceChoice =
        ProcessInfo.processInfo.arguments.contains("--workspace-choice")
    @State private var pendingTier: WorkspaceTier?
    @State private var showTierWarning = false
    @State private var showChatControls =
        ProcessInfo.processInfo.arguments.contains("--reasoning-open")
    @State private var showReasoningPopover = false
    @State private var autoFollow = true
    @State private var atBottom = true
    @State private var followTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                Rectangle().fill(Theme.hairline).frame(height: 1)
                transcript
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            composer
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.item],
                      allowsMultipleSelection: false) { result in
            handleFileResult(result)
        }
        .sheet(isPresented: Binding(
            get: { app.showHistory },
            set: { app.showHistory = $0 }
        )) {
            HistoryView().keyboardDismissOverlay()
        }
        .sheet(isPresented: $showSkills) {
            SkillsView().keyboardDismissOverlay()
        }
        .sheet(isPresented: $showAgents) {
            AgentsView().keyboardDismissOverlay()
        }
        .sheet(isPresented: $showContextInjection) {
            ContextInjectionView().keyboardDismissOverlay()
        }
        .sheet(isPresented: $showChatControls) {
            chatControlsSheet
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showWorkspaceChoice) {
            WorkspaceChoiceView()
        }
        .alert("启用沙盒逃逸？", isPresented: $showTierWarning, presenting: pendingTier) { tier in
            Button("继续", role: .destructive) {
                app.workspace.setTier(tier)
                app.banner = "权限 → \(tier.title)"
            }
            Button("取消", role: .cancel) { pendingTier = nil }
        } message: { tier in
            Text(tier.warning)
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadPhoto(item) }
        }
        .onAppear {
            guard ProcessInfo.processInfo.arguments.contains("--focus-input") else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                focused = true
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark(size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text("CoreLLM")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                HStack(spacing: 6) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(L10n.t(app.activeModelName))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    Text("·")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                    Text(L10n.t(app.statusLine))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                showContextInjection = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "text.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(app.injectedContext.isEmpty ? Theme.textSecondary : Theme.mint)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.dynamicWhite(0.05)))
                        .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
                    if !app.injectedContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Circle().fill(Theme.mint).frame(width: 7, height: 7)
                            .offset(x: -2, y: 2)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("上下文注入"))
            Button {
                app.showHistory = true
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.dynamicWhite(0.05)))
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            Button {
                showWorkspaceChoice = true
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.dynamicWhite(0.05)))
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private var statusColor: Color {
        if app.settings.useSystemModel { return app.systemAvailable ? Theme.cyan : Theme.red }
        switch app.phase {
        case .ready: return Theme.mint
        case .loading: return Theme.amber
        case .failed: return Theme.red
        case .idle: return Theme.textTertiary
        }
    }

    // MARK: - ChatGPT-style bottom composer controls

    private func reasoningShortTick(_ level: CloudReasoningLevel) -> String {
        switch level {
        case .none: return L10n.t("关")
        case .minimal: return L10n.t("极简")
        case .low: return L10n.t("低")
        case .medium: return L10n.t("中")
        case .high: return L10n.t("高")
        case .xhigh: return L10n.t("超高")
        case .max: return "Max"
        }
    }

    private var composerReasoningButton: some View {
        let isFast = app.cloud.enabled && app.cloud.isFastModeEnabled
        let iconName: String = isFast ? "bolt.fill" : "brain"
        let titleText: String = {
            if app.cloud.enabled {
                let tick = reasoningShortTick(app.cloud.activeReasoningLevel)
                if isFast {
                    return app.cloud.activeReasoningLevel == .none ? "Fast" : tick
                }
                return app.cloud.activeReasoningLevel == .none ? L10n.t("推理") : tick
            } else if app.settings.useSystemModel {
                return L10n.t("推理")
            } else {
                return L10n.t(app.settings.thinking ? "推理" : "关")
            }
        }()
        let tintColor: Color = {
            if isFast { return Theme.amber }
            if app.cloud.enabled { return app.cloud.activeReasoningLevel == .none ? Theme.textSecondary : Theme.mint }
            if !app.settings.useSystemModel && app.settings.thinking { return Theme.mint }
            return Theme.textSecondary
        }()
        let fillColor: Color = {
            if isFast { return Theme.amber.opacity(0.15) }
            if app.cloud.enabled && app.cloud.activeReasoningLevel != .none { return Theme.mint.opacity(0.12) }
            if !app.cloud.enabled && !app.settings.useSystemModel && app.settings.thinking { return Theme.mint.opacity(0.12) }
            return Theme.dynamicWhite(0.06)
        }()

        return Button {
            focused = false
            showReasoningPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: iconName)
                    .font(.system(size: 11, weight: .semibold))
                Text(titleText)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(tintColor)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(Capsule().fill(fillColor))
            .overlay(Capsule().stroke(isFast ? Theme.amber.opacity(0.45) : Theme.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.t("推理强度与速度"))
        .popover(isPresented: $showReasoningPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
            reasoningPopoverContent
                .presentationCompactAdaptation(.popover)
        }
    }

    private var reasoningPopoverContent: some View {
        let isCloud = app.cloud.enabled
        let fastTier = app.cloud.fastTierValue
        let canToggleFast = isCloud && fastTier != nil
        let isFast = isCloud && app.cloud.isFastModeEnabled
        let levels = isCloud ? app.cloud.supportedReasoningLevels : [.low, .medium, .high, .xhigh, .max]
        let activeCloudIdx = max(0, levels.firstIndex(of: app.cloud.activeReasoningLevel) ?? 0)

        return VStack(alignment: .leading, spacing: 14) {
            // Top bar: top-left lightning Fast button + top-right active reasoning level
            HStack(spacing: 10) {
                Button {
                    guard let fastTier else { return }
                    app.setCloudServiceTier(isFast ? nil : fastTier)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text("Fast")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(isFast ? Color.black : (canToggleFast ? Theme.textPrimary : Theme.textTertiary))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(isFast ? Theme.amber : Theme.dynamicWhite(0.08))
                    )
                    .overlay(
                        Capsule().stroke(isFast ? Theme.amber : Theme.hairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canToggleFast)
                .sensoryFeedback(.selection, trigger: isFast)

                Spacer()

                if isCloud {
                    Text(L10n.t("推理 · \(app.cloud.activeReasoningLevel.title)"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                } else if !app.settings.useSystemModel {
                    Text(L10n.t(app.settings.thinking ? "深度思考 · 开" : "深度思考 · 关"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                } else {
                    Text(L10n.t("系统自动推理"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            if isCloud && levels.count > 1 {
                VStack(spacing: 10) {
                    DiscreteReasoningSlider(
                        labels: levels.map { reasoningShortTick($0) },
                        selectedIndex: Binding(
                            get: { activeCloudIdx },
                            set: { idx in
                                let clamped = min(max(0, idx), levels.count - 1)
                                if app.cloud.activeReasoningLevel != levels[clamped] {
                                    app.setCloudReasoningLevel(levels[clamped])
                                }
                            }
                        ),
                        accent: isFast ? Theme.amber : Theme.mint,
                        disabled: false
                    )

                    Text(L10n.t(app.cloud.activeReasoningLevel.detail))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if !isCloud && !app.settings.useSystemModel {
                VStack(spacing: 10) {
                    DiscreteReasoningSlider(
                        labels: [L10n.t("关闭"), L10n.t("开启")],
                        selectedIndex: Binding(
                            get: { app.settings.thinking ? 1 : 0 },
                            set: { app.settings.thinking = ($0 == 1) }
                        ),
                        accent: Theme.mint,
                        disabled: false
                    )

                    Text(L10n.t("本地模型支持开关思考；切云端 API 可调节多档强度与 Fast"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(spacing: 10) {
                    DiscreteReasoningSlider(
                        labels: [L10n.t("低"), L10n.t("中"), L10n.t("高"), L10n.t("超高"), "Max"],
                        selectedIndex: .constant(2),
                        accent: Theme.textTertiary,
                        disabled: true
                    )

                    Text(L10n.t("在「模型」页开启云端 API 后，可拖动调节强度并点亮左上角 ⚡ Fast"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if isCloud {
                let extraTiers = app.cloud.supportedServiceTiers.filter { $0 != fastTier }
                HStack(spacing: 8) {
                    if !extraTiers.isEmpty {
                        ForEach(extraTiers, id: \.self) { tier in
                            let on = app.cloud.activeServiceTier == tier
                            Button {
                                app.setCloudServiceTier(on ? nil : tier)
                            } label: {
                                Text(L10n.t(serviceTierTitle(tier)))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(on ? Theme.cyan : Theme.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(on ? Theme.cyan.opacity(0.14) : Theme.dynamicWhite(0.06)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                    Button {
                        showReasoningPopover = false
                        showChatControls = true
                    } label: {
                        Label(L10n.t("更多设置"), systemImage: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .frame(width: 286)
        .background(Theme.bgElevated)
    }

    private var composerWebButton: some View {
        let on = app.settings.webAccessEnabled == true
        return Button {
            withAnimation(reduceComposerMotion ? nil : .easeInOut(duration: 0.16)) {
                app.settings.webAccessEnabled.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe")
                    .font(.system(size: 13.5, weight: .medium))
                if on {
                    Text(L10n.t("联网"))
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(on ? Theme.cyan : Theme.textSecondary)
            .padding(.horizontal, on ? 10 : 0)
            .frame(minWidth: 34, minHeight: 34)
            .frame(height: 34)
            .background(Capsule().fill(on ? Theme.cyan.opacity(0.14) : Theme.dynamicWhite(0.06)))
            .overlay(Capsule().stroke(on ? Theme.cyan.opacity(0.45) : Theme.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(L10n.t(on ? "关闭联网搜索" : "开启联网搜索"))
    }

    private var composerPermissionsMenu: some View {
        let isEscape = app.workspace.tier.isEscape
        let tintColor = isEscape ? Theme.amber : (app.chatAgentMode ? Theme.cyan : Theme.mint)
        let fillColor = tintColor.opacity(0.11)

        return Menu {
            Section(L10n.t("权限档位（\(app.workspace.roots.count) 根）")) {
                ForEach(WorkspaceTier.allCases) { tier in
                    Button {
                        requestTier(tier)
                    } label: {
                        Label(L10n.t(tier.chatTitle),
                              systemImage: app.workspace.tier == tier ? "checkmark" : tier.icon)
                    }
                }
            }

            Section(L10n.t("Agent")) {
                Button {
                    app.chatAgentMode.toggle()
                } label: {
                    Label(L10n.t(app.chatAgentMode ? "关闭 Agent 模式" : "开启 Agent 模式"),
                          systemImage: app.chatAgentMode ? "checkmark.circle.fill" : "sparkles")
                }

                Menu {
                    Button {
                        app.selectAgent(nil)
                    } label: {
                        Label(L10n.t("默认 Agent"),
                              systemImage: app.agentProfiles.activeID == nil ? "checkmark" : "sparkles")
                    }
                    ForEach(app.agentProfiles.profiles) { profile in
                        Button {
                            app.selectAgent(profile)
                        } label: {
                            Label(profile.name,
                                  systemImage: app.agentProfiles.activeID == profile.id ? "checkmark" : "person")
                        }
                    }
                    Divider()
                    Button {
                        focused = false
                        showAgents = true
                    } label: {
                        Label(L10n.t("管理 / 导入 Agents"), systemImage: "person.badge.plus")
                    }
                } label: {
                    Label(app.agentProfiles.activeProfile?.name ?? L10n.t("默认 Agent"),
                          systemImage: "person.crop.circle")
                }
            }

            Section(L10n.t("工具")) {
                Button {
                    app.settings.webAccessEnabled.toggle()
                } label: {
                    Label(L10n.t(app.settings.webAccessEnabled == true ? "关闭联网搜索" : "联网搜索"),
                          systemImage: app.settings.webAccessEnabled == true ? "checkmark" : "globe")
                }
                Button {
                    focused = false
                    showSkills = true
                } label: {
                    Label(L10n.t("技能"), systemImage: "wand.and.stars")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: app.workspace.tier.icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(L10n.t(app.workspace.tier.chatTitle))
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                if app.chatAgentMode {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.cyan)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(tintColor)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(Capsule().fill(fillColor))
            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
        }
        .accessibilityLabel(L10n.t("权限与 Agent"))
    }

    private var chatControlsSheet: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent(L10n.t("模型"), value: app.cloud.effectiveModelID)
                }
                sectionReasoning
                if !app.cloud.supportedServiceTiers.isEmpty {
                    sectionServiceTier
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(L10n.t("对话设置"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("完成")) { showChatControls = false }
                }
            }
        }
    }

    private var sectionReasoning: some View {
        Section(L10n.t("推理强度")) {
            ForEach(app.cloud.supportedReasoningLevels) { level in
                Button {
                    app.setCloudReasoningLevel(level)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        controlOption(L10n.t(level.title), selected: app.cloud.activeReasoningLevel == level)
                        Text(L10n.t(level.detail))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(.primary)
                .accessibilityAddTraits(app.cloud.activeReasoningLevel == level ? .isSelected : [])
            }
        }
    }

    private var sectionServiceTier: some View {
        Section {
            serviceTierOption(title: "标准", tier: nil)
            ForEach(app.cloud.supportedServiceTiers, id: \.self) { tier in
                serviceTierOption(title: serviceTierTitle(tier), tier: tier)
            }
        } header: {
            Text(L10n.t("请求速度"))
        } footer: {
            Text(L10n.t("速度档位和费用取决于当前服务商。"))
        }
    }

    private func serviceTierOption(title: String, tier: String?) -> some View {
        let selected = app.cloud.activeServiceTier == tier
        return Button {
            app.setCloudServiceTier(tier)
        } label: {
            controlOption(L10n.t(title), selected: selected)
        }
        .tint(.primary)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func controlOption(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            if selected {
                Image(systemName: "checkmark").foregroundStyle(Theme.mint)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    private func serviceTierTitle(_ tier: String) -> String {
        switch tier {
        case "flex": return "省流 (Flex)"
        case "priority": return "Fast (优先)"
        case "ultrafast": return "极速"
        case "fast": return "Fast"
        case "standby": return "待机"
        default: return tier
        }
    }

    private func requestTier(_ tier: WorkspaceTier) {
        if tier.isEscape {
            pendingTier = tier
            showTierWarning = true
        } else {
            app.workspace.setTier(tier)
        }
    }

    // MARK: - Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if app.messages.isEmpty {
                        EmptyChatView(input: $input, focused: $focused)
                            .padding(.top, 20)
                    } else {
                        ForEach(app.messages) { message in
                            MessageRow(message: message)
                                .equatable()
                                .id(message.id)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture {
                focused = false
                Keyboard.dismiss()
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let remaining = geometry.contentSize.height
                    - geometry.contentOffset.y
                    - geometry.containerSize.height
                return remaining < 120
            } action: { _, value in
                atBottom = value
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { _ in
                        autoFollow = false
                    }
                    .onEnded { _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            if atBottom { autoFollow = true }
                        }
                    }
            )
            .onChange(of: app.messages.count) { _, _ in
                autoFollow = true
                followBottom(proxy, force: true, animated: true)
            }
            .onChange(of: streamSignature) { _, _ in
                followBottom(proxy)
            }
            .onChange(of: app.isGenerating) { _, generating in
                if generating {
                    autoFollow = true
                    followBottom(proxy, force: true)
                }
            }
            .onChange(of: focused) { _, value in
                if value {
                    followBottom(proxy, force: true)
                }
            }
            .onAppear {
                followBottom(proxy, force: true)
            }
        }
    }

    /// 流式输出、思考内容和工具步骤的签名；任一增长都会触发跟随。
    private var streamSignature: String {
        let last = app.messages.last
        return [
            String(app.messages.count),
            String(last?.content.count ?? 0),
            String(last?.reasoning.count ?? 0),
            String(last?.toolSteps?.count ?? 0),
            String(last?.toolSteps?.last?.detail.count ?? 0),
            String(last?.isStreaming ?? false)
        ].joined(separator: "|")
    }

    /// 合并高频 token 更新，等 SwiftUI 完成布局后再滚动到底部。
    private func followBottom(_ proxy: ScrollViewProxy,
                              force: Bool = false,
                              animated: Bool = false) {
        guard force || autoFollow else { return }
        followTask?.cancel()
        followTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 25_000_000)
            guard !Task.isCancelled, force || autoFollow else { return }
            if animated {
                withAnimation(.easeOut(duration: 0.16)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            } else {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            // Markdown 排版可能让高度继续变化，再补一次贴底。
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard !Task.isCancelled, autoFollow else { return }
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 8) {
            if case .loading(let modelID, let progress) = app.phase {
                loadingStrip(modelID: modelID, progress: progress)
            }
            if case .failed(let message) = app.phase {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.red)
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                    Spacer()
                    Button("重试") { app.loadModel() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.mint)
                }
                .padding(.horizontal, 4)
            }
            if app.webSearching {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.mini).tint(Theme.mint)
                    Text("正在联网检索…")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                }
                .padding(.horizontal, 6)
            }

            if isReadingFile || isTakingPhoto {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t(isTakingPhoto ? "正在处理照片…" : "正在读取文件…"))
                }
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let fileImportError {
                Label(fileImportError, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(Theme.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if attachedBinaryFile != nil || stagedOriginal != nil {
                Text(L10n.t("本机附件 · 不会上传给模型"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if fileImportTruncated, attachedFileName != nil {
                Text(L10n.t("只附上了文档的前一部分。页数多的文件建议拆开分次发送。"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if app.chatAgentMode {
                HStack(spacing: 8) {
                    Button {
                        app.chatAgentMode = false
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10, weight: .semibold))
                            Text(app.agentProfiles.activeProfile?.name ?? "Agent")
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .opacity(0.7)
                        }
                        .foregroundStyle(Theme.mint)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.mint.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 6) {
                attachmentPreview

                TextField(L10n.t(inputPlaceholder), text: $input, axis: .vertical)
                    .focused($focused)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .tint(Theme.mint)
                    .lineLimit(1...6)
                    .padding(.horizontal, 6)
                    .padding(.top, 8)
                    .padding(.bottom, 2)
                    .frame(minHeight: 36)
                    .accessibilityLabel(L10n.t("消息"))

                HStack(spacing: 6) {
                    composerToolsMenu
                    composerReasoningButton
                    composerWebButton
                    Spacer(minLength: 4)
                    composerPermissionsMenu
                    composerPrimaryAction
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 8)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(
            Theme.bg
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        )
    }

    private func loadingStrip(modelID: String, progress: Double) -> some View {
        VStack(spacing: 6) {
            HStack {
                let name = ModelCatalog.model(id: modelID)?.shortName ?? modelID
                Text(L10n.t("正在加载 \(name)"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.mint)
                Button("取消") { app.cancelLoad() }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
                    .buttonStyle(.plain)
            }
            ProgressTrack(fraction: progress, height: 4)
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 2)
    }

    private var inputPlaceholder: String {
        if app.chatBusy { return "输入新消息…" }
        return app.chatAgentMode ? "给 Agent 发消息…" : "发消息…"
    }

    private var canSendInput: Bool {
        guard !isReadingFile, !isTakingPhoto else { return false }
        if (attachedBinaryFile != nil || stagedOriginal != nil) && app.chatBusy { return false }
        return !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || attachedImage != nil
            || attachedFileText != nil
            || attachedBinaryFile != nil
            || stagedOriginal != nil
    }

    private func sendOrInterject() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSendInput else { return }
        if let staged = stagedOriginal, let name = attachedFileName {
            do {
                try app.saveLocalBinaryAttachment(name: name, staged: staged, note: text)
                input = ""
                clearAttachments()
            } catch {
                fileImportError = L10n.t("无法保存大文件，请检查可用空间后重试。")
            }
            return
        }
        if let bytes = attachedBinaryFile, let name = attachedFileName {
            do {
                try app.saveLocalBinaryAttachment(name: name, bytes: bytes, note: text)
                input = ""
                clearAttachments()
            } catch {
                fileImportError = L10n.t("无法将附件保存到这段对话，请检查可用空间后重试。")
            }
            return
        }
        let sent: Bool
        if app.chatBusy {
            sent = app.interject(text,
                                 imageJPEG: attachedImage,
                                 imageName: attachedImageName,
                                 fileText: attachedFileText,
                                 fileName: attachedFileName)
        } else {
            sent = app.send(text,
                            imageJPEG: attachedImage,
                            imageName: attachedImageName,
                            fileText: attachedFileText,
                            fileName: attachedFileName)
        }
        if sent {
            input = ""
            clearAttachments()
        }
    }

    private func discardStagedFile() {
        stagedOriginal?.discard()
        stagedOriginal = nil
    }

    private func clearAttachments() {
        discardStagedFile()
        attachedImage = nil
        attachedImageName = nil
        attachedBinaryFile = nil
        attachedFileText = nil
        attachedFileName = nil
        photoItem = nil
        fileImportError = nil
        fileImportTruncated = false
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                await MainActor.run { app.errorMessage = "无法读取这张图片" }
                return
            }
            // 优先使用 Metal/CoreImage (CILanczosScaleTransform) 在 GPU 上缩放，降低 CPU 与大图内存占用。
            let jpeg = GPURender.downscaleJPEG(image, maxDimension: 1280, quality: 0.82) ?? data
            await MainActor.run {
                discardStagedFile()
                attachedImage = jpeg
                attachedImageName = "图片.jpg"
                fileImportError = nil
                fileImportTruncated = false
                attachedBinaryFile = nil
                attachedFileText = nil
                attachedFileName = nil
            }
        } catch {
            await MainActor.run { app.errorMessage = "读取图片失败：\(error.localizedDescription)" }
        }
    }

    private func handleFileResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first, !isReadingFile else { return }
            fileImportError = nil
            isReadingFile = true
            Task { @MainActor in
                defer { isReadingFile = false }
                do {
                    let payload = try await Task.detached(priority: .userInitiated) {
                        try Self.readSelectedFile(url)
                    }.value
                    switch payload {
                    case .text(let text, let truncated):
                        discardStagedFile()
                        attachedBinaryFile = nil
                        attachedFileText = text
                        attachedFileName = url.lastPathComponent
                        fileImportTruncated = truncated
                        attachedImage = nil
                        attachedImageName = nil
                    case .image(let data):
                        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                                  kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: 1280
                              ] as CFDictionary),
                              let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.82) else {
                            stageLocalFile(data, name: url.lastPathComponent)
                            break
                        }
                        discardStagedFile()
                        attachedImage = jpeg
                        attachedImageName = (url.deletingPathExtension().lastPathComponent) + ".jpg"
                        attachedBinaryFile = nil
                        attachedFileText = nil
                        attachedFileName = nil
                        fileImportTruncated = false
                    case .binary(let data):
                        stageLocalFile(data, name: url.lastPathComponent)
                    case .staged(let original):
                        discardStagedFile()
                        stagedOriginal = original
                        attachedBinaryFile = nil
                        attachedFileText = nil
                        attachedFileName = url.lastPathComponent
                        fileImportTruncated = false
                        attachedImage = nil
                        attachedImageName = nil
                    }
                } catch let reason as FileImportError {
                    fileImportError = L10n.t(reason.message)
                } catch {
                    fileImportError = L10n.t("读取失败：请确认文件已下载到本机，再重试。")
                }
            }
        case .failure(let error):
            fileImportError = L10n.t("选择文件失败：\(error.localizedDescription)")
        }
    }

    private func stageLocalFile(_ bytes: Data, name: String) {
        discardStagedFile()
        attachedBinaryFile = bytes
        attachedFileText = nil
        attachedFileName = name
        fileImportTruncated = false
        attachedImage = nil
        attachedImageName = nil
    }

    private enum FileImportPayload: Sendable {
        case text(String, truncated: Bool)
        case image(Data)
        case binary(Data)
        case staged(StagedChatAttachment)
    }

    private enum FileImportError: Error {
        case tooLarge, lowStorage, unsupported
        var message: String {
            switch self {
            case .tooLarge: return "文件超过 512 MB，请切成小文件后附到聊天。"
            case .lowStorage: return "本机可用空间不足，无法保留这份附件。"
            case .unsupported: return "请选择单个文件，而不是文件夹。"
            }
        }
    }

    nonisolated private static func readSelectedFile(_ url: URL) throws -> FileImportPayload {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        // The picker grants access to this selection only. Files providers can
        // supply a placeholder URL, so coordinate the read off the UI thread.
        var coordinationError: NSError?
        var result: Result<FileImportPayload, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
            result = Result { try decodeSelectedFile(at: file) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw FileImportError.unsupported }
        return try result.get()
    }

    nonisolated private static func decodeSelectedFile(at file: URL) throws -> FileImportPayload {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentTypeKey])
        guard values.isRegularFile == true else { throw FileImportError.unsupported }
        let limit = 32 * 1024 * 1024

        let inferred = UTType(filenameExtension: file.pathExtension)
        let isImage = [values.contentType, inferred].contains { $0?.conforms(to: .image) == true }
        let isPDF = file.pathExtension.lowercased() == "pdf" || values.contentType?.conforms(to: .pdf) == true
        let opaque = ["deb", "dylib", "zip"].contains(file.pathExtension.lowercased())
            || [values.contentType, inferred].contains {
                $0?.conforms(to: .archive) == true || $0?.conforms(to: .executable) == true
            }

        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let maxFileBytes = 512 * 1024 * 1024
        let fileLength = try handle.seekToEnd()
        guard fileLength <= UInt64(maxFileBytes) else { throw FileImportError.tooLarge }
        try handle.seek(toOffset: 0)
        let maxCharacters = 200_000
        if fileLength > UInt64(limit) {
            // Only PDFKit receives a file URL for page-based analysis. Archives,
            // executables, and unrecognized large files remain inert originals.
            if isPDF, let doc = PDFDocument(url: file),
               let (text, truncated) = readPDFText(doc, maxCharacters: maxCharacters) {
                return .text(text, truncated: truncated)
            }
            let knownText = [values.contentType, inferred].contains { $0?.conforms(to: .text) == true }
                || ["ips", "log", "txt", "csv", "md", "json", "jsonl"].contains(file.pathExtension.lowercased())
            if knownText, !opaque, !isPDF, !isImage,
               let head = try handle.read(upToCount: 768 * 1024),
               let text = decodeTextPrefix(head),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .text(String(text.prefix(maxCharacters)), truncated: true)
            }
            return .staged(try stageSelectedFile(handle, expectedBytes: Int(fileLength), cap: maxFileBytes))
        }
        var data = Data()
        while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
            guard data.count + chunk.count <= limit else { throw FileImportError.tooLarge }
            data.append(chunk)
        }

        if file.pathExtension.lowercased() == "docx" {
            guard let (text, truncated) = readDOCXText(data, maxCharacters: maxCharacters) else {
                return .binary(data)
            }
            return .text(text, truncated: truncated)
        }
        if opaque { return .binary(data) }
        if isImage { return .image(data) }

        if isPDF {
            guard let document = PDFDocument(data: data),
                  let (text, truncated) = readPDFText(document, maxCharacters: maxCharacters) else {
                return .binary(data)
            }
            return .text(text, truncated: truncated)
        }
        let isUTF16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        let decoded = isUTF16 ? String(data: data, encoding: .utf16) : String(data: data, encoding: .utf8)
        guard let decoded,
              !decoded.unicodeScalars.contains(where: {
                  $0.value < 32 && ![9, 10, 12, 13].contains($0.value)
              }) else { return .binary(data) }
        let prefix = decoded.prefix(maxCharacters)
        let text = String(prefix)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .binary(data) }
        return .text(text, truncated: prefix.endIndex != decoded.endIndex)
    }

    nonisolated private static func decodeTextPrefix(_ data: Data) -> String? {
        let utf16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        // A byte window can end mid-scalar; drop at most the incomplete last scalar.
        for removed in 0...min(3, data.count) {
            let candidate = data.dropLast(removed)
            if utf16 && candidate.count % 2 != 0 { continue }
            guard let text = String(data: candidate, encoding: utf16 ? .utf16 : .utf8) else { continue }
            guard !text.unicodeScalars.contains(where: {
                $0.value < 32 && ![9, 10, 12, 13].contains($0.value)
            }) else { return nil }
            return text
        }
        return nil
    }

    nonisolated private static func stageSelectedFile(_ input: FileHandle, expectedBytes: Int,
                                                      cap: Int) throws -> StagedChatAttachment {
        let files = FileManager.default
        let base = files.temporaryDirectory
        if let capacity = try? base.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage,
           capacity < Int64(expectedBytes) + 32 * 1024 * 1024 {
            throw FileImportError.lowStorage
        }
        let folder = base.appendingPathComponent("CoreLLMChatDrafts", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let payload = folder.appendingPathComponent("original", isDirectory: false)
        var ready = false
        defer { if !ready { try? files.removeItem(at: folder) } }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: payload, options: .completeFileProtection)
        let output = try FileHandle(forWritingTo: payload)
        defer { try? output.close() }

        // PDFKit may have moved a different file descriptor; explicitly rewind ours.
        try input.seek(toOffset: 0)
        var written = 0
        while let chunk = try input.read(upToCount: 256 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            guard written + chunk.count <= cap else { throw FileImportError.tooLarge }
            try output.write(contentsOf: chunk)
            written += chunk.count
        }
        guard written == expectedBytes else { throw CocoaError(.fileReadCorruptFile) }
        try output.close()
        ready = true
        return StagedChatAttachment(url: payload, byteCount: written)
    }

    nonisolated private static func readPDFText(_ document: PDFDocument,
                                                maxCharacters: Int) -> (String, Bool)? {
        guard !document.isLocked else { return nil }
        var text = ""
        var truncated = false
        let maxPDFPages = 120
        let maxScannedPages = 12
        var scannedPages = 0
        var remaining = maxCharacters
        let pagesToRead = min(document.pageCount, maxPDFPages)
        truncated = pagesToRead < document.pageCount
        for index in 0..<pagesToRead {
            if remaining == 0 { truncated = true; break }
            guard let pdfPage = document.page(at: index) else { truncated = true; break }
            let page = pdfPage
            var pageText = page.string ?? ""
            if pageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard scannedPages < maxScannedPages else { truncated = true; break }
                scannedPages += 1
                pageText = (try? recognizeScannedPage(page)) ?? ""
                if pageText.isEmpty { truncated = true }
            }
            guard !pageText.isEmpty else { continue }
            let block = "\(text.isEmpty ? "" : "\n\n")[PDF 第 \(index + 1) 页]\n" + pageText
            let prefix = block.prefix(remaining)
            text.append(contentsOf: prefix)
            remaining -= prefix.count
            if prefix.endIndex != block.endIndex { truncated = true; break }
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return (text, truncated)
    }

    nonisolated private static func readDOCXText(_ data: Data, maxCharacters: Int) -> (String, Bool)? {
        // Read one known text part only, in memory. No macros, package relationships,
        // nested archives, external URLs, or extracted paths are used.
        guard let archive = try? ZipArchive(data: data, maximumEntries: 4_096) else { return nil }
        let mainParts = archive.entries.filter { $0.name == "word/document.xml" }
        guard mainParts.count == 1, let entry = mainParts.first, !entry.isSymlink,
              let xml = try? archive.extract(entry, expandedByteLimit: 4 * 1024 * 1024) else { return nil }
        let utf16 = xml.starts(with: [0xFF, 0xFE]) || xml.starts(with: [0xFE, 0xFF])
        guard let source = String(data: xml, encoding: utf16 ? .utf16 : .utf8),
              source.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil else { return nil }

        let parser = XMLParser(data: xml)
        let body = WordBodyText(limit: maxCharacters)
        parser.delegate = body
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        let parsed = parser.parse()
        guard parsed || body.truncated else { return nil }
        let text = body.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return (text, body.truncated)
    }

    private final class WordBodyText: NSObject, XMLParserDelegate {
        private let namespaces: Set<String> = [
            "http://schemas.openxmlformats.org/wordprocessingml/2006/main",
            "http://purl.oclc.org/ooxml/wordprocessingml/main"
        ]
        private(set) var text = ""
        private(set) var truncated = false
        private var remaining: Int
        private var inBody = false
        private var inText = false

        init(limit: Int) { remaining = limit }

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?,
                    attributes attributeDict: [String: String]) {
            guard namespaces.contains(namespaceURI ?? "") else { return }
            if elementName == "body" { inBody = true }
            guard inBody else { return }
            if elementName == "t" { inText = true }
            if elementName == "tab" { append("\t", parser: parser) }
            if elementName == "br" || elementName == "cr" { append("\n", parser: parser) }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inBody && inText { append(string, parser: parser) }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?) {
            guard inBody, namespaces.contains(namespaceURI ?? "") else { return }
            if elementName == "t" { inText = false }
            if elementName == "p" { append("\n", parser: parser) }
            if elementName == "body" { inBody = false; inText = false }
        }

        private func append(_ value: String, parser: XMLParser) {
            let portion = value.prefix(remaining)
            text.append(contentsOf: portion)
            remaining -= portion.count
            if portion.endIndex != value.endIndex {
                truncated = true
                parser.abortParsing()
            }
        }
    }

    nonisolated private static func recognizeScannedPage(_ pdfPage: PDFPage) throws -> String {
        guard let page = pdfPage.pageRef else { return "" }
        let box = page.getBoxRect(.cropBox).standardized
        let needsRotation = abs(page.rotationAngle / 90) % 2 == 1
        let w = needsRotation ? box.height : box.width
        let h = needsRotation ? box.width : box.height
        guard w.isFinite, h.isFinite, min(w, h) > 0 else { return "" }
        let longestEdge = max(w, h)
        let width = max(1, Int((w / longestEdge * 1_800).rounded(.up)))
        let height = max(1, Int((h / longestEdge * 1_800).rounded(.up)))
        guard width <= 1_801, height <= 1_801,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return "" }
        let canvas = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(canvas)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: canvas, rotate: 0,
                                                    preserveAspectRatio: true))
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { return "" }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let preferred = ["zh-Hans", "zh-Hant", "en-US"].filter { supported.contains($0) }
        if !preferred.isEmpty { request.recognitionLanguages = preferred }
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    @ViewBuilder
    private var attachmentPreview: some View {
        if attachedImage != nil || attachedFileName != nil {
            HStack(spacing: 8) {
                if let data = attachedImage, let ui = UIImage(data: data) {
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: ui)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button {
                            attachedImage = nil
                            attachedImageName = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.textPrimary, Theme.bg)
                        }
                        .buttonStyle(.plain)
                        .offset(x: 6, y: -6)
                    }
                }
                if let name = attachedFileName {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.mint)
                        Text(name)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        Button {
                            discardStagedFile()
                            attachedBinaryFile = nil
                            attachedFileText = nil
                            attachedFileName = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.dynamicWhite(0.05)))
                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                }
                Spacer()
            }
            .padding(.horizontal, 4)
        }
    }

    private func attachCameraPhoto() {
        guard !isReadingFile, !isTakingPhoto else { return }
        focused = false
        fileImportError = nil
        isTakingPhoto = true
        Task { @MainActor in
            defer { isTakingPhoto = false }
            do {
                let data = try await SystemTools.shared.capturePhoto()
                guard let photo = UIImage(data: data),
                      let jpeg = GPURender.downscaleJPEG(photo, maxDimension: 1280, quality: 0.82) else {
                    fileImportError = L10n.t("无法读取这张照片")
                    return
                }
                discardStagedFile()
                attachedImage = jpeg
                attachedImageName = "照片.jpg"
                attachedBinaryFile = nil
                attachedFileText = nil
                attachedFileName = nil
                fileImportTruncated = false
            } catch SystemToolError.failed(let reason) where reason == "用户取消了拍照" {
                // Keep the current draft and attachment on cancellation.
            } catch {
                fileImportError = error.localizedDescription
            }
        }
    }

    private var composerToolsMenu: some View {
        Menu {
            Section(L10n.t("添加附件")) {
                Button {
                    focused = false
                    photoItem = nil
                    showPhotoPicker = true
                } label: {
                    Label(L10n.t("照片"), systemImage: "photo.on.rectangle")
                }
                Button {
                    attachCameraPhoto()
                } label: {
                    Label(L10n.t("拍照上传图片"), systemImage: "camera")
                }
                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                Button {
                    guard !isReadingFile else { return }
                    focused = false
                    fileImportError = nil
                    showFileImporter = true
                } label: {
                    Label(L10n.t("文件"), systemImage: "folder")
                }
            }

            Section(L10n.t("工具")) {
                Button {
                    app.settings.webAccessEnabled.toggle()
                } label: {
                    Label(L10n.t(app.settings.webAccessEnabled == true ? "关闭联网搜索" : "联网搜索"),
                          systemImage: app.settings.webAccessEnabled == true ? "checkmark" : "globe")
                }
                Button {
                    focused = false
                    showSkills = true
                } label: {
                    Label(L10n.t("技能"), systemImage: "wand.and.stars")
                }
            }

            if app.chatBusy {
                Section {
                    Button(role: .destructive) { app.stop() } label: {
                        Label(L10n.t("停止生成"), systemImage: "stop.fill")
                    }
                }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 34, height: 34)
                .background(Theme.dynamicWhite(0.06), in: Circle())
                .overlay { Circle().strokeBorder(Theme.hairline, lineWidth: 1).allowsHitTesting(false) }
        }
        .disabled(isReadingFile || isTakingPhoto)
        .accessibilityLabel(L10n.t("添加附件"))
    }

    private var composerPrimaryAction: some View {
        let shouldStop = app.chatBusy && !canSendInput
        let enabled = shouldStop || canSendInput
        return Button {
            if shouldStop { app.stop() } else { sendOrInterject() }
        } label: {
            Image(systemName: shouldStop ? "stop.fill" : "arrow.up")
                .font(.system(size: 15, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(enabled ? Color.white : Theme.textTertiary)
                .frame(width: 34, height: 34)
                .background(enabled ? AnyShapeStyle(Theme.accentGradient)
                                    : AnyShapeStyle(Theme.dynamicWhite(0.07)), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .animation(reduceComposerMotion ? nil : .easeInOut(duration: 0.18), value: shouldStop)
        .accessibilityLabel(L10n.t(shouldStop ? "停止生成"
            : (attachedBinaryFile != nil || stagedOriginal != nil) ? "保存本机附件" : app.chatBusy ? "插入对话" : "发送"))
    }

}

// MARK: - ChatGPT-style discrete stepped reasoning slider

private struct DiscreteReasoningSlider: View {
    let labels: [String]
    @Binding var selectedIndex: Int
    let accent: Color
    var disabled: Bool = false

    @State private var dragX: CGFloat? = nil

    private let thumbDiameter: CGFloat = 22
    private let trackHeight: CGFloat = 10

    var body: some View {
        let count = max(labels.count, 2)
        let clamped = min(max(0, selectedIndex), count - 1)
        let radius = thumbDiameter / 2

        VStack(spacing: 8) {
            GeometryReader { geo in
                let width = max(geo.size.width, thumbDiameter + 1)
                let usable = max(1, width - thumbDiameter)
                let activeX: CGFloat = {
                    if let dragX {
                        return min(max(radius, dragX), width - radius)
                    }
                    return radius + usable * CGFloat(clamped) / CGFloat(count - 1)
                }()

                ZStack(alignment: .leading) {
                    // Full background capsule track
                    Capsule()
                        .fill(Theme.dynamicWhite(0.11))
                        .frame(height: trackHeight)
                        .overlay(
                            Capsule().stroke(Theme.hairline, lineWidth: 0.75)
                        )

                    // Active filled capsule track
                    Capsule()
                        .fill(disabled ? Theme.textTertiary.opacity(0.35) : accent)
                        .frame(width: min(width, max(trackHeight, activeX + trackHeight / 2)), height: trackHeight)

                    // Visible stepped notch ticks along the track
                    ForEach(0..<count, id: \.self) { idx in
                        let notchX = radius + usable * CGFloat(idx) / CGFloat(count - 1)
                        let passed = idx <= clamped
                        let isThumb = idx == clamped && dragX == nil
                        Circle()
                            .fill(passed ? Color.white.opacity(isThumb ? 0 : 0.85) : Theme.textTertiary.opacity(0.65))
                            .frame(width: passed ? 5 : 4.5, height: passed ? 5 : 4.5)
                            .position(x: notchX, y: geo.size.height / 2)
                    }

                    // Tactile sliding thumb
                    Circle()
                        .fill(Color.white)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .overlay(
                            Circle()
                                .stroke(disabled ? Theme.hairline : accent.opacity(0.55), lineWidth: 1.5)
                        )
                        .shadow(color: Color.black.opacity(0.24), radius: 4, y: 2)
                        .scaleEffect(dragX != nil ? 1.12 : 1.0)
                        .position(x: activeX, y: geo.size.height / 2)
                        .animation(.spring(response: 0.22, dampingFraction: 0.82), value: dragX == nil)
                        .animation(.spring(response: 0.22, dampingFraction: 0.82), value: clamped)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard !disabled else { return }
                            let x = min(max(radius, value.location.x), width - radius)
                            dragX = x
                            let fraction = (x - radius) / usable
                            let nearest = min(max(0, Int((fraction * CGFloat(count - 1)).rounded())), count - 1)
                            if nearest != selectedIndex {
                                selectedIndex = nearest
                            }
                        }
                        .onEnded { value in
                            guard !disabled else { return }
                            let x = min(max(radius, value.location.x), width - radius)
                            let fraction = (x - radius) / usable
                            let nearest = min(max(0, Int((fraction * CGFloat(count - 1)).rounded())), count - 1)
                            selectedIndex = nearest
                            dragX = nil
                        }
                )
            }
            .frame(height: 30)
            .sensoryFeedback(.selection, trigger: clamped)

            // Aligned stop labels below each notch
            HStack(spacing: 0) {
                ForEach(Array(labels.enumerated()), id: \.offset) { idx, label in
                    let isSelected = idx == clamped
                    Button {
                        guard !disabled else { return }
                        selectedIndex = idx
                    } label: {
                        Text(label)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(
                                disabled ? Theme.textTertiary : (isSelected ? accent : Theme.textTertiary)
                            )
                            .lineLimit(1)
                            .frame(maxWidth: .infinity,
                                   alignment: idx == 0 ? .leading : (idx == labels.count - 1 ? .trailing : .center))
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                }
            }
        }
        .opacity(disabled ? 0.6 : 1.0)
    }
}

// MARK: - Empty state

private struct EmptyChatView: View {
    @Environment(AppState.self) private var app
    @Binding var input: String
    var focused: FocusState<Bool>.Binding

    private let prompts = [
        "用三句话解释 Metal 统一内存",
        "写一个带重试和并发的 Swift 下载器",
        "把这段话润色成更专业的邮件",
        "给我一个 7 天入门力量训练计划"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Theme.mint.opacity(0.12))
                        .frame(width: 70, height: 70)
                        .blur(radius: 18)
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(Theme.accentGradient)
                }
                Text("把大模型装进口袋")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(L10n.t(app.cloud.enabled ? "云端 API 已启用，数据会发送给所选服务商。" : "完全离线，权重在 Metal 上跑，数据不离开这台设备。"))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(3)
                HStack(spacing: 6) {
                    MetricChip(icon: "memorychip", text: String(format: "%.1fGB RAM", Hardware.physicalGB))
                    MetricChip(icon: "cpu", text: app.cloud.enabled ? app.cloud.provider.title : ModelCatalog.recommended(forRAMGB: Hardware.physicalGB).shortName)
                    MetricChip(icon: app.cloud.enabled ? "cloud.fill" : "lock.shield", text: app.cloud.enabled ? "API" : "0 云端")
                }
                .padding(.top, 2)
            }

            engineCard

            VStack(alignment: .leading, spacing: 9) {
                Text("试试")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                ForEach(prompts, id: \.self) { prompt in
                    Button {
                        input = prompt
                        focused.wrappedValue = true
                    } label: {
                        HStack {
                            Text(L10n.t(prompt))
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.dynamicWhite(0.032))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.hairline, lineWidth: 1))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var engineCard: some View {
        let recommended = ModelCatalog.model(id: ModelCatalog.recommendedID)!
        let installed = app.installedIDs.contains(ModelCatalog.recommendedID)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(recommended.displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(recommended.sizeText) · \(recommended.citation)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                FitBadge(model: recommended)
            }

            switch app.phase {
            case .loading(_, let progress):
                VStack(alignment: .leading, spacing: 6) {
                    ProgressTrack(fraction: progress)
                    Text(L10n.t("正在映射权重到 Metal · \(Int(progress * 100))%"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
            case .ready:
                if app.loadedModelID == ModelCatalog.recommendedID {
                    Button {
                        focused.wrappedValue = true
                    } label: {
                        Label("开始提问", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(GradientButtonStyle())
                } else {
                    Button {
                        app.loadModel(id: ModelCatalog.recommendedID)
                    } label: {
                        Label("加载模型", systemImage: "bolt.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                }
            default:
                if installed {
                    Button {
                        app.loadModel(id: ModelCatalog.recommendedID)
                    } label: {
                        Label(L10n.t("加载 \(recommended.shortName) 到内存"), systemImage: "bolt.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                } else {
                    Button {
                        app.startDownload(recommended)
                    } label: {
                        Label(L10n.t("下载 \(recommended.shortName) · \(recommended.sizeText)"), systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                }
            }

            HStack(spacing: 10) {
                Button("模型库") { app.selectedTab = 1 }
                    .buttonStyle(GhostButtonStyle())
                if app.systemAvailable {
                    Button {
                        app.setSystemMode(true)
                    } label: {
                        Label("系统模型 ANE", systemImage: "sparkles")
                    }
                    .buttonStyle(GhostButtonStyle())
                }
                Spacer()
                if !installed {
                    Text("可断点续传")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .card(radius: 18, padding: 16)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.mint.opacity(0.16), lineWidth: 1)
        )
    }
}

// MARK: - Message row

private struct MessageRow: View, Equatable {
    let message: ChatMessage
    @Environment(AppState.self) private var app

    /// 轻量比较：长上下文含数百条工具步骤时，避免每次流式更新都深比较/重排所有历史消息行。
    static func == (lhs: MessageRow, rhs: MessageRow) -> Bool {
        guard lhs.message.id == rhs.message.id,
              lhs.message.content == rhs.message.content,
              lhs.message.reasoning == rhs.message.reasoning,
              lhs.message.stats == rhs.message.stats,
              lhs.message.isStreaming == rhs.message.isStreaming,
              lhs.message.isError == rhs.message.isError,
              lhs.message.deliverables == rhs.message.deliverables,
              lhs.message.imageJPEG == rhs.message.imageJPEG,
              lhs.message.fileName == rhs.message.fileName,
              lhs.message.localAttachment == rhs.message.localAttachment else { return false }
        let lSteps = lhs.message.toolSteps
        let rSteps = rhs.message.toolSteps
        return lSteps?.count == rSteps?.count && lSteps?.last == rSteps?.last
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activityExpanded = false
    @State private var thinkingDetailExpanded = false
    @State private var detailExpanded: Set<String> = []
    @State private var selectingText = false
    @State private var answerRate = VisibleTextRate()
    @State private var thinkingRate = VisibleTextRate()

    private struct VisibleTextRate {
        private var sample: (count: Int, time: TimeInterval)?
        private var lastRateUpdate: TimeInterval?
        private var visibleCharactersPerSecond: Double?

        mutating func observe(count: Int, now: TimeInterval) {
            guard count > 0 else { return }
            guard let sample, count >= sample.count, now - sample.time <= 3 else {
                sample = (count, now)
                visibleCharactersPerSecond = nil
                return
            }
            let elapsed = now - sample.time
            if elapsed >= 0.45, count > sample.count {
                visibleCharactersPerSecond = Double(count - sample.count) / elapsed
                lastRateUpdate = now
                self.sample = (count, now)
            }
        }

        func freshRate(at now: TimeInterval) -> Double? {
            guard let lastRateUpdate, now - lastRateUpdate < 3 else { return nil }
            return visibleCharactersPerSecond
        }
    }

    /// 旧的思考/原始模型输出步骤不再放进工具调用卡片；仅保留真实工具调用、结果与错误。
    private var visibleSteps: [ChatToolStep] {
        (message.toolSteps ?? []).filter { $0.kind != "thought" }
    }

    private var visibleToolCallCount: Int {
        let calls = visibleSteps.filter { $0.kind == "tool" }.count
        if calls > 0 { return calls }
        return visibleSteps.filter { $0.kind == "result" }.count
    }

    private var liveActivityLabel: String? {
        guard message.isStreaming else { return nil }
        if let last = visibleSteps.last {
            if last.kind == "tool" {
                return L10n.t("正在执行 · \(last.title)")
            }
            if last.kind == "result" && message.content.isEmpty {
                return L10n.t("正在分析结果…")
            }
        }
        if !message.reasoning.isEmpty && message.content.isEmpty {
            return L10n.t("正在深度思考…")
        }
        if message.content.isEmpty {
            return L10n.t("正在思考与规划…")
        }
        return L10n.t("正在输出…")
    }

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 40)
                VStack(alignment: .trailing, spacing: 7) {
                    if let data = message.imageJPEG, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 240, maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    if let attachment = message.localAttachment {
                        localFileBadge(attachment)
                    } else if let name = message.fileName {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.text.fill")
                                .font(.system(size: 9))
                            Text(name)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Theme.userBubbleText.opacity(0.75))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Theme.dynamicWhite(0.07)))
                    }
                    if !message.content.isEmpty {
                        Text(message.content)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.userBubbleText)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.userBubble)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Theme.hairline, lineWidth: 1)
                        )
                )
                .frame(maxWidth: 320, alignment: .trailing)
            }
        } else {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    BrandMark(size: 20)
                    Text("CoreLLM")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                }

                if message.isStreaming || !message.reasoning.isEmpty || !visibleSteps.isEmpty {
                    activityTimeline(steps: visibleSteps)
                }

                if selectingText && !message.isStreaming && !message.isError && !message.content.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "text.cursor")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.mint)
                            Text("选择模式：长按或双击文字，拖动选择片段后点按「拷贝」")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textSecondary)
                            Spacer(minLength: 4)
                            Button("完成") {
                                selectingText = false
                                Keyboard.dismiss()
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.mint)
                        }
                        SelectableAnswerTextView(text: MarkdownText.plainText(message.content))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.dynamicBlack(0.28))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.mint.opacity(0.35), lineWidth: 1)
                            )
                    }
                } else if message.isError {
                    Text(message.content.isEmpty ? L10n.t("生成失败") : message.content)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Theme.red.opacity(0.08))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.red.opacity(0.25), lineWidth: 1))
                        )
                } else if !message.content.isEmpty || message.isStreaming {
                    MarkdownText(text: message.content + (message.isStreaming && !message.content.isEmpty ? " ▍" : ""))
                }

                if !message.isStreaming, let deliverables = message.deliverables, !deliverables.isEmpty {
                    DeliverableSectionView(deliverables: deliverables, messageText: message.content)
                }

                if !message.isStreaming && !message.isError && !message.content.isEmpty {
                    HStack(spacing: 8) {
                        Button {
                            selectingText.toggle()
                            Keyboard.dismiss()
                        } label: {
                            Label(L10n.t(selectingText ? "退出选择" : "选择复制"),
                                  systemImage: selectingText ? "checkmark.circle.fill" : "text.cursor")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(selectingText ? Theme.mint : Theme.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selectingText ? Theme.mint.opacity(0.14) : Theme.dynamicWhite(0.055))
                                )
                        }
                        .buttonStyle(.plain)
                        Button {
                            UIPasteboard.general.string = message.content
                            app.banner = "已复制全文"
                        } label: {
                            Label("复制全文", systemImage: "doc.on.doc")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Theme.dynamicWhite(0.035))
                                )
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 2)
                }

                if let stats = message.stats {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if stats.outputTokens > 0 {
                                if stats.answerRateIsUnverified != true, stats.decodeTPS > 0 {
                                    MetricChip(icon: "speedometer", text: String(format: "%.1f t/s", stats.decodeTPS))
                                }
                                MetricChip(icon: "text.word.spacing", text: "\(stats.outputTokens) tok")
                            }
                            if stats.promptTokens > 0 {
                                MetricChip(icon: "arrow.up.circle", text: "\(stats.promptTokens) in")
                            }
                            if stats.ttft > 0 {
                                MetricChip(icon: "timer", text: String(format: L10n.t("首字 %.1fs"), stats.ttft))
                            }
                            if let cost = stats.costUSD, cost > 0 {
                                MetricChip(icon: "dollarsign.circle", text: String(format: "$%.4f", cost))
                            }
                        }
                    }
                    .padding(.top, 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func localFileBadge(_ attachment: LocalChatAttachment) -> some View {
        if let url = app.localAttachmentURL(attachment) {
            ShareLink(item: url) {
                HStack(spacing: 8) {
                    Image(systemName: "doc")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: attachment.name).lineLimit(1)
                        Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.byteCount),
                                                       countStyle: .file))
                            .font(.caption2)
                    }
                    Image(systemName: "square.and.arrow.up")
                }
                .font(.footnote)
                .foregroundStyle(Theme.userBubbleText)
                .padding(7)
                .background(Theme.dynamicWhite(0.07), in: RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityHint(L10n.t("分享本机原件"))
        } else {
            Label(attachment.name, systemImage: "doc")
                .font(.footnote)
                .foregroundStyle(Theme.userBubbleText)
        }
    }

    private func activityTimeline(steps: [ChatToolStep]) -> some View {
        let entries = activityExpanded ? Self.activityEntries(from: steps) : []
        let start = max(0, entries.count - 300)
        let canExpand = !message.reasoning.isEmpty || !steps.isEmpty
        return VStack(alignment: .leading, spacing: 7) {
            if canExpand {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { activityExpanded.toggle() }
                } label: {
                    activityHeader(expandable: true)
                }
                .buttonStyle(.plain)
                .accessibilityValue(L10n.t(activityExpanded ? "已展开" : "已折叠"))
            } else {
                activityHeader(expandable: false)
            }

            if activityExpanded && canExpand {
                VStack(alignment: .leading, spacing: 6) {
                    if !message.reasoning.isEmpty {
                        DisclosureGroup(isExpanded: $thinkingDetailExpanded) {
                            Text(verbatim: message.reasoning)
                                .font(.footnote)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 5)
                        } label: {
                            Label(L10n.t("模型返回的思考"), systemImage: "sparkles")
                                .font(.footnote)
                        }
                    }
                    if start > 0 {
                        Text(L10n.t("仅显示最近 300 步（共 \(entries.count) 步）"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(entries.suffix(300)) { entry in
                        toolStepRow(entry)
                    }
                }
                .padding(.leading, 13)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, 3)
        .onChange(of: message.content.count, initial: true) { _, count in
            guard message.isStreaming else { return }
            answerRate.observe(count: count, now: ProcessInfo.processInfo.systemUptime)
        }
        .onChange(of: message.reasoning.count, initial: true) { _, count in
            guard message.isStreaming else { return }
            thinkingRate.observe(count: count, now: ProcessInfo.processInfo.systemUptime)
        }
    }

    private func activityHeader(expandable: Bool) -> some View {
        HStack(spacing: 7) {
            if message.isStreaming && !reduceMotion {
                Image(systemName: "terminal")
                    .symbolEffect(.pulse, options: .repeating)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: message.isError ? "exclamationmark.circle" : "terminal")
                    .accessibilityHidden(true)
            }
            Text(liveActivityLabel ?? L10n.t(message.isError ? "运行未完成" : "活动记录"))
                .lineLimit(1)
                .truncationMode(.tail)
            if message.isStreaming {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let elapsed = max(0, context.date.timeIntervalSince(message.createdAt))
                    let now = ProcessInfo.processInfo.systemUptime
                    if let rate = answerRate.freshRate(at: now) {
                        Text(String(format: L10n.t("%.0f 字符/秒"), rate))
                            .monospacedDigit()
                            .fixedSize()
                    } else if message.content.isEmpty, let rate = thinkingRate.freshRate(at: now),
                              visibleSteps.last?.kind != "tool" {
                        Text(String(format: L10n.t("思考文本 %.0f 字符/秒"), rate))
                            .monospacedDigit()
                            .fixedSize()
                    } else {
                        Text(String(format: "%.0f s", elapsed))
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
            Spacer(minLength: 0)
            if expandable {
                Image(systemName: activityExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2)
                    .accessibilityHidden(true)
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.textSecondary)
        .frame(minHeight: 30)
        .contentShape(Rectangle())
    }

    private struct ToolActivityEntry: Identifiable {
        let id: String
        let step: ChatToolStep
        var result: ChatToolStep?
    }

    // Persisted events may come from concurrent tool batches. Pair only the recorded
    // counterparts for the same tool in emission order; keep orphan events visible.
    private static func activityEntries(from steps: [ChatToolStep]) -> [ToolActivityEntry] {
        var entries: [ToolActivityEntry] = []
        var pendingByTool: [String: [Int]] = [:]
        for (offset, step) in steps.enumerated() {
            let key = step.title.range(of: " · ").map { String(step.title[$0.upperBound...]) }
            if step.kind == "result", let key, let index = pendingByTool[key]?.first {
                pendingByTool[key]?.removeFirst()
                entries[index].result = step
                continue
            }
            if step.kind == "tool", let key {
                pendingByTool[key, default: []].append(entries.count)
            }
            entries.append(ToolActivityEntry(id: step.eventID?.uuidString ?? "legacy-\(offset)", step: step))
        }
        return entries
    }

    @ViewBuilder
    private func toolStepRow(_ entry: ToolActivityEntry) -> some View {
        if entry.step.detail.isEmpty && entry.result == nil {
            toolStepLabel(entry)
        } else {
            DisclosureGroup(isExpanded: Binding(
                get: { detailExpanded.contains(entry.id) },
                set: { if $0 { detailExpanded.insert(entry.id) } else { detailExpanded.remove(entry.id) } }
            )) {
                VStack(alignment: .leading, spacing: 7) {
                    if !entry.step.detail.isEmpty {
                        toolDetailBlock(entry.step.detail, title: entry.step.kind == "tool" ? "输入" : "详情")
                    }
                    if let result = entry.result {
                        toolDetailBlock(result.detail, title: "输出")
                    }
                }
                .padding(9)
                .background(Theme.dynamicWhite(0.055), in: RoundedRectangle(cornerRadius: 8))
                .padding(.vertical, 3)
            } label: {
                toolStepLabel(entry)
            }
        }
    }

    private func toolDetailBlock(_ detail: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.t(title))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(verbatim: detail)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func toolStepLabel(_ entry: ToolActivityEntry) -> some View {
        HStack(spacing: 5) {
            Image(systemName: toolIcon(entry.step.kind))
                .foregroundStyle(toolColor(entry.step.kind))
                .accessibilityHidden(true)
            Text(verbatim: entry.step.title).lineLimit(1)
            if !entry.step.detail.isEmpty {
                Text(verbatim: entry.step.detail)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toolIcon(_ kind: String) -> String {
        switch kind {
        case "tool": return "terminal"
        case "result": return "checkmark.circle"
        case "error": return "exclamationmark.circle"
        default: return "ellipsis"
        }
    }

    private func toolColor(_ kind: String) -> Color {
        switch kind {
        case "tool": return Theme.amber
        case "result": return Theme.textSecondary
        case "thought": return Theme.textTertiary
        case "error": return Theme.red
        default: return Theme.textSecondary
        }
    }
}
