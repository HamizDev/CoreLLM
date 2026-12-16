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

    /// 保留扩展签名兼容调用处（不再显示悬浮“收起键盘”按钮，改为系统交互下拉/点击空白收起）。
    func keyboardDismissOverlay(enabled: Bool = true) -> some View {
        self
    }
}
