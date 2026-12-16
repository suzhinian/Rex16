import SwiftUI

struct MeView: View {
    @EnvironmentObject private var store: RexStore

    private var activeEnvironmentName: String {
        store.activeEnvironment?.name ?? "我的环境"
    }

    private var libraryCount: Int {
        store.librariesInActiveEnvironment().count
    }

    private var enabledModuleCount: Int {
        store.modules.filter(\.enabled).count
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                profileCard

                section("观影") {
                    NavigationLink {
                        EnvironmentsView()
                    } label: {
                        RexSettingRow(systemImage: "person.2.crop.square.stack", title: "环境管理", subtitle: "多观影环境、PIN 与 Face ID 锁定")
                    }
                    divider
                    NavigationLink {
                        WatchingView()
                    } label: {
                        RexSettingRow(systemImage: "calendar.badge.clock", title: "待看与追剧日历", subtitle: "\(store.watchlist.count) 部待看 · \(store.calendarEntries.count) 个播出日期")
                    }
                    divider
                    NavigationLink {
                        DownloadsView()
                    } label: {
                        RexSettingRow(systemImage: "arrow.down.circle", title: "离线下载", subtitle: downloadSubtitle)
                    }
                }

                section("内容") {
                    NavigationLink {
                        HomeEditorView()
                    } label: {
                        RexSettingRow(systemImage: "square.grid.2x2", title: "首页编辑", subtitle: "当前：\(store.activeHome.name)")
                    }
                    divider
                    NavigationLink {
                        ModulesSettingsView()
                    } label: {
                        RexSettingRow(systemImage: "puzzlepiece.extension", title: "脚本模块", subtitle: "\(enabledModuleCount)/\(store.modules.count) 个模块已启用")
                    }
                    divider
                    NavigationLink {
                        StorageSyncSettingsView()
                    } label: {
                        RexSettingRow(systemImage: "icloud.and.arrow.up", title: "数据、同步与分享", subtitle: iCloudSubtitle)
                    }
                }

                section("播放与字幕") {
                    NavigationLink {
                        PlaybackSettingsView()
                    } label: {
                        RexSettingRow(systemImage: "play.rectangle", title: "播放设置", subtitle: "内核、倍速、画中画、弹幕、HDR")
                    }
                    divider
                    NavigationLink {
                        SubtitleSettingsView()
                    } label: {
                        RexSettingRow(systemImage: "captions.bubble", title: "字幕与 AI 字幕", subtitle: "字幕样式、语言偏好、语音转字幕与翻译")
                    }
                }

                section("支持") {
                    NavigationLink {
                        ProView()
                    } label: {
                        RexSettingRow(systemImage: "crown", title: "PRO 与授权", subtitle: store.settings.isPro ? "已解锁 PRO" : "解锁多环境、多资源库与 AI 字幕")
                    }
                    divider
                    NavigationLink {
                        FeedbackView()
                    } label: {
                        RexSettingRow(systemImage: "bubble.left.and.bubble.right", title: "反馈与支持", subtitle: "问题反馈、诊断信息与功能建议")
                    }
                    divider
                    NavigationLink {
                        AboutView()
                    } label: {
                        RexSettingRow(systemImage: "info.circle", title: "关于 Rex", subtitle: "版本 \(RexStore.appVersion) (\(RexStore.buildNumber))")
                    }
                }

                Text("Rex iOS 16 Rewrite · 根据原版 IPA 重新实现")
                    .font(.caption2)
                    .foregroundStyle(RexTheme.textTertiary)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 36)
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationBarHidden(true)
    }

    private var header: some View {
        HStack {
            Text("我的")
                .font(.system(size: 32, weight: .heavy))
                .foregroundStyle(RexTheme.textPrimary)
            Spacer()
            if store.settings.isPro {
                RexChip(text: "PRO")
            }
        }
    }

    private var profileCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(RexTheme.color(hex: store.activeEnvironment?.accentHex ?? "#F2C14E").opacity(0.2))
                    .frame(width: 58, height: 58)
                Image(systemName: "person.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(RexTheme.color(hex: store.activeEnvironment?.accentHex ?? "#F2C14E"))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(activeEnvironmentName)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(RexTheme.textPrimary)
                Text("\(libraryCount) 个资源库 · \(store.items.filter { !$0.isFolder && $0.kind != .episode }.count) 部作品")
                    .font(.caption)
                    .foregroundStyle(RexTheme.textSecondary)
                if store.activeEnvironment?.isLocked == true {
                    Label("已开启环境锁", systemImage: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(RexTheme.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .rexCardBackground(cornerRadius: 18)
    }

    private var downloadSubtitle: String {
        let active = store.downloads.filter { $0.state == .completed }.count
        let running = store.downloads.filter { $0.state == .downloading || $0.state == .queued }.count
        if running > 0 { return "\(running) 个下载中 · \(active) 个已完成" }
        return "\(active) 个已完成下载"
    }

    private var iCloudSubtitle: String {
        if store.settings.iCloudSyncEnabled {
            return store.settings.iCloudSyncPaused ? "iCloud 同步已暂停" : "iCloud 同步已开启"
        }
        return "iCloud、备份与首页分享"
    }

    private var divider: some View {
        Divider().background(RexTheme.separator).padding(.leading, 40)
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(RexTheme.textTertiary)
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                content()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .rexCardBackground(cornerRadius: 16)
        }
    }
}

struct DownloadsView: View {
    @EnvironmentObject private var store: RexStore

    var body: some View {
        ScrollView {
            if store.downloads.isEmpty {
                RexEmptyStateView(
                    systemImage: "arrow.down.circle",
                    title: "还没有离线下载",
                    message: "在详情页或播放器菜单里选择「下载到离线」，下载完成后可在没有网络时播放。"
                )
                .padding(.top, 60)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(store.downloads) { record in
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                                Image(systemName: "arrow.down.circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(RexTheme.accent)
                            }
                            .frame(width: 54, height: 54)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(RexTheme.textPrimary)
                                    .lineLimit(1)
                                Text(record.state.label)
                                    .font(.caption)
                                    .foregroundStyle(record.state == .failed ? RexTheme.danger : RexTheme.textSecondary)
                                if let error = record.errorMessage, !error.isEmpty {
                                    Text(error)
                                        .font(.caption2)
                                        .foregroundStyle(RexTheme.danger)
                                        .lineLimit(2)
                                } else if record.state == .downloading {
                                    RexProgressBar(progress: record.progress)
                                }
                            }
                            Spacer(minLength: 0)
                            Button {
                                store.removeDownload(id: record.id)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(RexTheme.danger)
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .rexCardBackground(cornerRadius: 14)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationTitle("离线下载")
        .navigationBarTitleDisplayMode(.inline)
    }
}
