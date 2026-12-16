import SwiftUI
import UIKit

struct AboutView: View {
    @EnvironmentObject private var store: RexStore

    private let components: [(String, String)] = [
        ("SwiftUI / UIKit", "界面与导航"),
        ("AVFoundation / AVKit", "播放、画中画与音频"),
        ("JavaScriptCore", "第三方脚本模块引擎"),
        ("CloudKit", "iCloud 私有数据库同步"),
        ("Speech", "本机语音转字幕（iOS 16 兼容）"),
        ("LocalAuthentication", "Face ID / 触控 ID 环境锁"),
        ("StoreKit 2", "PRO 购买与恢复"),
        ("Network", "Bonjour 首页分享"),
        ("CryptoKit", "PIN 摘要与离线文件命名"),
        ("UniformTypeIdentifiers", "文件导入"),
        ("AMSMB2（可选）", "SMB 客户端（需手动添加 Swift Package）"),
        ("KSPlayer / FFmpeg（可选）", "FFmpeg 播放内核（需手动添加 Swift Package）")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                infoCard
                links
                componentsCard
                diagnosticsCard
                disclaimer
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationTitle("关于 Rex")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [RexTheme.accent.opacity(0.35), RexTheme.accent.opacity(0.1)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 96, height: 96)
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(RexTheme.accent)
            }
            Text("Rex")
                .font(.system(size: 28, weight: .heavy))
                .foregroundStyle(RexTheme.textPrimary)
            Text("版本 \(RexStore.appVersion) (\(RexStore.buildNumber)) · iOS 16.0+ 重写版")
                .font(.footnote)
                .foregroundStyle(RexTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            infoRow("原版 Bundle ID", "tv.rexnow.app")
            infoRow("原版最低系统", "iOS 17.0")
            infoRow("重写版 Bundle ID", Bundle.main.bundleIdentifier ?? "tv.rexnow.app.rebuild")
            infoRow("重写版最低系统", "iOS 16.0")
            infoRow("当前环境", store.activeEnvironment?.name ?? "我的环境")
            infoRow("资源库", "\(store.libraries.count) 个")
            infoRow("已安装模块", "\(store.modules.count) 个")
        }
        .padding(14)
        .rexCardBackground(cornerRadius: 16)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .foregroundStyle(RexTheme.textTertiary)
            Spacer()
            Text(value)
                .font(.caption)
                .foregroundStyle(RexTheme.textSecondary)
        }
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 0) {
            Link(destination: URL(string: "https://rexnow.tv/privacy")!) {
                RexSettingRow(systemImage: "hand.raised", title: "隐私协议")
            }
            Divider().background(RexTheme.separator).padding(.leading, 40)
            Link(destination: URL(string: "https://rexnow.tv/terms")!) {
                RexSettingRow(systemImage: "doc.text", title: "使用条款")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .rexCardBackground(cornerRadius: 16)
    }

    private var componentsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("技术组件")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(RexTheme.textPrimary)
            ForEach(components.indices, id: \.self) { index in
                let item = components[index]
                HStack(alignment: .top) {
                    Text(item.0)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(RexTheme.textPrimary)
                    Spacer()
                    Text(item.1)
                        .font(.caption)
                        .foregroundStyle(RexTheme.textSecondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .padding(14)
        .rexCardBackground(cornerRadius: 16)
    }

    private var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("诊断信息")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(RexTheme.textPrimary)
                Spacer()
                Button("复制") {
                    UIPasteboard.general.string = RexDiagnostics.summary()
                    store.toast("诊断信息已复制")
                }
                .font(.caption)
                .foregroundStyle(RexTheme.accent)
            }
            Text(RexDiagnostics.summary())
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(RexTheme.textSecondary)
                .textSelection(.enabled)
        }
        .padding(14)
        .rexCardBackground(cornerRadius: 16)
    }

    private var disclaimer: some View {
        Text("本工程根据 Rex 1.0.1 (7) 的 IPA 结构与行为重新实现，使用公开系统框架，最低支持 iOS 16.0。界面文案与功能布局参考原版，代码为全新编写。")
            .font(.caption2)
            .foregroundStyle(RexTheme.textTertiary)
            .padding(.horizontal, 4)
    }
}
