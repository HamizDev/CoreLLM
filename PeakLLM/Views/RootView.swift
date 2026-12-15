import SwiftUI
import Combine

struct RootView: View {
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var showLaunchAnimation = true

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()

            TabView(selection: $app.selectedTab) {
                ChatView()
                    .tabItem { Label("对话", systemImage: "bubble.left.and.text.bubble.right") }
                    .tag(0)

                ModelLibraryView()
                    .tabItem { Label("模型", systemImage: "square.stack.3d.up") }
                    .tag(1)

                WorkspaceView()
                    .tabItem { Label("工作区", systemImage: "folder.badge.gearshape") }
                    .tag(2)

                SettingsView()
                    .tabItem { Label("设置", systemImage: "slider.horizontal.3") }
                    .tag(3)

                #if PEAKLLM_DEVELOPER
                DebugView()
                    .tabItem { Label("调试", systemImage: "hammer.fill") }
                    .tag(4)
                #endif
            }
            .tint(Theme.mint)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        Keyboard.dismiss()
                    } label: {
                        Label("收起键盘", systemImage: "keyboard.chevron.compact.down")
                    }
                }
            }
            .keyboardDismissOverlay(enabled: app.selectedTab != 0)

            if let banner = app.banner {
                Text(L10n.t(banner))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Theme.bgElevated)
                            .overlay(Capsule().stroke(Theme.mint.opacity(0.25), lineWidth: 1))
                            .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
                    )
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .overlay {
            if showLaunchAnimation {
                PeakLaunchAnimationView()
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .task {
            guard showLaunchAnimation else { return }
            try? await Task.sleep(nanoseconds: 1_250_000_000)
            withAnimation(.easeOut(duration: 0.40)) {
                showLaunchAnimation = false
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: app.banner)
        .onChange(of: app.settings) { _, _ in
            app.saveSettings()
        }
        .onChange(of: app.banner) { _, newValue in
            if newValue != nil { app.dismissBannerSoon() }
        }
        .onChange(of: scenePhase) { _, newValue in
            if newValue != .active {
                app.saveMessages()
                app.saveSettings()
            }
            app.handleScenePhase(newValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            app.handleMemoryWarning()
        }
        .onReceive(NotificationCenter.default.publisher(for: .peakDebugPairingFinished)) { _ in
            app.syncBackgroundPiP()
        }
        .alert("提示", isPresented: Binding(
            get: { app.errorMessage != nil },
            set: { if !$0 { app.errorMessage = nil } }
        )) {
            Button("知道了", role: .cancel) { app.errorMessage = nil }
        } message: {
            Text(L10n.t(app.errorMessage ?? ""))
        }
        .fullScreenCover(item: $app.viewerRequest) { request in
            FilePreviewView(entry: request.entry, initialViewer: request.viewer, initialSQL: request.sql)
                .keyboardDismissOverlay()
        }
    }
}
