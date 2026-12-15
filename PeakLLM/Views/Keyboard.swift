import SwiftUI
import UIKit
import Combine

enum Keyboard {
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil,
                                        from: nil,
                                        for: nil)
    }
}

extension View {
    /// 点击空白区域时收回键盘；不会阻断子视图自身的点击。
    func dismissKeyboardOnTap() -> some View {
        simultaneousGesture(TapGesture().onEnded {
            Keyboard.dismiss()
        })
    }

    /// 全界面悬浮“收起键盘”按钮：跟随键盘高度，覆盖所有 Tab / Sheet。
    func keyboardDismissOverlay(enabled: Bool = true) -> some View {
        modifier(KeyboardDismissOverlay(enabled: enabled))
    }
}

private struct KeyboardDismissOverlay: ViewModifier {
    let enabled: Bool
    @State private var keyboardHeight: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard enabled,
                      let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
                    keyboardHeight = 0
                    return
                }
                let height = max(0, UIScreen.main.bounds.height - frame.minY)
                withAnimation(.easeOut(duration: 0.18)) {
                    keyboardHeight = height
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                withAnimation(.easeOut(duration: 0.18)) {
                    keyboardHeight = 0
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if enabled && keyboardHeight > 0 {
                    Button {
                        Keyboard.dismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "keyboard.chevron.compact.down")
                                .font(.system(size: 11, weight: .semibold))
                            Text("收起键盘")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Theme.bgElevated)
                                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 14)
                    .padding(.bottom, keyboardHeight + 8)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
    }
}
