import SwiftUI
import UIKit

// MARK: - iOS 16 兼容层
// 本工程的最低系统版本为 iOS 16.0，这里集中封装 iOS 17+ 才有的便利 API，
// 所有界面统一走这些包装，避免在业务代码里散落 #available。

extension View {
    /// iOS 17 的 onChange 双参数闭包在 iOS 16 上不存在，这里统一降级为单参数。
    @ViewBuilder
    func rexOnChange<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some View {
        if #available(iOS 17.0, *) {
            self.onChange(of: value) { _, newValue in
                action(newValue)
            }
        } else {
            self.onChange(of: value, perform: action)
        }
    }

    /// iOS 16 没有 ContentUnavailableView，统一用 RexEmptyStateView。
    func rexCardBackground(cornerRadius: CGFloat = 16) -> some View {
        self.background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(RexTheme.cardBackground)
        )
    }
}

struct RexEmptyStateView: View {
    var systemImage: String = "tray"
    let title: String
    var message: String = ""
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(RexTheme.textTertiary)
            Text(title)
                .font(.headline)
                .foregroundStyle(RexTheme.textPrimary)
                .multilineTextAlignment(.center)
            if !message.isEmpty {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(RexTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(RexSecondaryButtonStyle())
                    .padding(.top, 4)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

enum RexHaptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

/// iOS 16 上没有 TipKit / sensoryFeedback，用轻量状态记录替代。
enum RexTips {
    private static let seenKey = "rex.seen.tips"

    static func showOnce(_ key: String) -> Bool {
        var seen = UserDefaults.standard.stringArray(forKey: seenKey) ?? []
        if seen.contains(key) { return false }
        seen.append(key)
        UserDefaults.standard.set(seen, forKey: seenKey)
        return true
    }
}
