import SwiftUI
import UniformTypeIdentifiers

struct StorageSyncSettingsView: View {
    @EnvironmentObject private var store: RexStore

    @State private var statusMessage: String?
    @State private var statusStyle: RexBanner.Style = .info
    @State private var cacheSize: Int64 = 0
    @State private var exportedBackupURL: URL?
    @State private var pendingRestoreURL: URL?
    @State private var showResetConfirm = false
    @State private var showDeleteCloudConfirm = false
    @State private var showRestorePicker = false
    @State private var isWorking = false
    @State private var backups: [URL] = []

    var body: some View {
        Form {
            icloudSection
            cacheSection
            backupSection
            resetSection
        }
        .scrollContentBackground(.hidden)
        .background(RexTheme.background)
        .navigationTitle("数据、同步与分享")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            refreshLocalInfo()
        }
        .fileImporter(isPresented: $showRestorePicker, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url):
                pendingRestoreURL = url
            case .failure(let error):
                statusMessage = "选择文件失败：\(error.localizedDescription)"
                statusStyle = .error
            }
        }
        .confirmationDialog("恢复备份", isPresented: Binding(
            get: { pendingRestoreURL != nil },
            set: { if !$0 { pendingRestoreURL = nil } }
        ), titleVisibility: .visible) {
            Button("合并到当前数据") {
                restore(merge: true)
            }
            Button("覆盖当前数据", role: .destructive) {
                restore(merge: false)
            }
            Button("取消", role: .cancel) { pendingRestoreURL = nil }
        } message: {
            Text("备份包含环境、首页、待看、播放记录与设置，不包含资源库密码。")
        }
        .confirmationDialog("清空本机全部数据？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("清空全部数据", role: .destructive) {
                store.resetAllData()
                refreshLocalInfo()
                statusMessage = "本机数据已清空"
                statusStyle = .success
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("会删除本机资源库、索引、播放记录、模块与钥匙串凭据，且无法撤销。")
        }
        .confirmationDialog("重置 iCloud 数据？", isPresented: $showDeleteCloudConfirm, titleVisibility: .visible) {
            Button("清除云端并用本机覆盖", role: .destructive) {
                resetCloud()
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("这会清除 iCloud 中的数据，再上传当前设备的数据。")
        }
    }

    // MARK: - iCloud

    private var icloudSection: some View {
        Section {
            Toggle("启用 iCloud 同步", isOn: Binding(
                get: { store.settings.iCloudSyncEnabled },
                set: { newValue in
                    store.updateSettings {
                        $0.iCloudSyncEnabled = newValue
                        if !newValue { $0.iCloudSyncPaused = false }
                    }
                    if newValue { runSync("sync") }
                }
            ))
            Toggle("暂停同步", isOn: Binding(
                get: { store.settings.iCloudSyncPaused },
                set: { newValue in store.updateSettings { $0.iCloudSyncPaused = newValue } }
            ))
            .disabled(!store.settings.iCloudSyncEnabled)

            Button {
                runSync("sync")
            } label: {
                HStack {
                    if isWorking || store.isSyncing { ProgressView().scaleEffect(0.8) }
                    Text("立即同步")
                }
            }
            .disabled(isWorking || store.isSyncing || !store.settings.iCloudSyncEnabled)

            Button("上传本机数据覆盖云端") {
                runSync("upload")
            }
            .disabled(isWorking || !store.settings.iCloudSyncEnabled)

            Button("从云端数据覆盖本机") {
                runSync("download")
            }
            .disabled(isWorking || !store.settings.iCloudSyncEnabled)

            Button(role: .destructive) {
                showDeleteCloudConfirm = true
            } label: {
                Text("重置 iCloud 数据")
            }
            .disabled(isWorking || !store.settings.iCloudSyncEnabled)

            if let error = store.lastSyncError {
                RexBanner(text: error, style: .error)
            }
            if let statusMessage {
                RexBanner(text: statusMessage, style: statusStyle)
            }
        } header: {
            Text("iCloud 同步")
        } footer: {
            Text("使用 CloudKit 私有数据库同步本机状态（环境、首页、待看与播放记录）。模拟器或未登录 iCloud 的设备会提示先登录 iCloud。")
        }
    }

    // MARK: - 缓存

    private var cacheSection: some View {
        Section {
            HStack {
                Text("缓存占用")
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file))
                    .foregroundStyle(RexTheme.textSecondary)
            }
            Stepper("缓存有效期：\(store.settings.cacheTTLHours) 小时", value: Binding(
                get: { store.settings.cacheTTLHours },
                set: { newValue in store.updateSettings { $0.cacheTTLHours = newValue } }
            ), in: 1...168)
            Button {
                AppDatabase.clearCache()
                refreshLocalInfo()
                store.toast("缓存已清理")
            } label: {
                Label("清理缓存", systemImage: "trash.slash")
            }
        } header: {
            Text("缓存")
        } footer: {
            Text("清理模块脚本缓存、字幕/图片临时文件与 iCloud 同步临时文件，不会删除离线下载。")
        }
    }

    // MARK: - 备份

    private var backupSection: some View {
        Section {
            Button {
                exportBackup()
            } label: {
                Label("导出本地备份", systemImage: "square.and.arrow.up")
            }
            if let exportedBackupURL {
                ShareLink(item: exportedBackupURL) {
                    Label("分享备份文件：\(exportedBackupURL.lastPathComponent)", systemImage: "doc.badge.arrow.up")
                }
            }
            Button {
                showRestorePicker = true
            } label: {
                Label("从文件恢复备份", systemImage: "square.and.arrow.down")
            }
            if !backups.isEmpty {
                ForEach(backups.prefix(5), id: \.self) { url in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent)
                                .font(.footnote)
                                .foregroundStyle(RexTheme.textPrimary)
                                .lineLimit(1)
                            if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                                Text(date.rexRelativeText)
                                    .font(.caption2)
                                    .foregroundStyle(RexTheme.textTertiary)
                            }
                        }
                        Spacer()
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
        } header: {
            Text("本地备份")
        } footer: {
            Text("备份文件为 .rexbackup（JSON），包含首页、环境、待看、播放记录、设置与已安装模块脚本；不包含资源库账号密码。")
        }
    }

    // MARK: - 重置

    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                showResetConfirm = true
            } label: {
                Label("清空本机全部数据", systemImage: "trash")
            }
        } header: {
            Text("重置")
        }
    }

    // MARK: - 方法

    private func refreshLocalInfo() {
        cacheSize = AppDatabase.cacheSize()
        backups = BackupService.shared.backupFileList()
    }

    private func runSync(_ action: String) {
        guard !isWorking else { return }
        isWorking = true
        store.isSyncing = true
        store.lastSyncError = nil
        statusMessage = nil
        Task {
            do {
                let message: String
                switch action {
                case "upload":
                    try await CloudSyncService.shared.uploadLocal(store: store)
                    message = "本机数据已覆盖上传到 iCloud"
                case "download":
                    try await CloudSyncService.shared.downloadRemote(store: store)
                    message = "已从 iCloud 覆盖本机数据"
                default:
                    message = try await CloudSyncService.shared.syncNow(store: store)
                }
                await MainActor.run {
                    isWorking = false
                    store.isSyncing = false
                    statusMessage = message
                    statusStyle = .success
                    store.toast(message)
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    store.isSyncing = false
                    store.lastSyncError = error.localizedDescription
                    statusMessage = error.localizedDescription
                    statusStyle = .error
                }
            }
        }
    }

    private func resetCloud() {
        guard !isWorking else { return }
        isWorking = true
        store.isSyncing = true
        Task {
            do {
                try await CloudSyncService.shared.deleteRemote()
                try await CloudSyncService.shared.uploadLocal(store: store)
                await MainActor.run {
                    isWorking = false
                    store.isSyncing = false
                    statusMessage = "iCloud 数据已重置并上传本机数据"
                    statusStyle = .success
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    store.isSyncing = false
                    store.lastSyncError = error.localizedDescription
                    statusMessage = error.localizedDescription
                    statusStyle = .error
                }
            }
        }
    }

    private func exportBackup() {
        do {
            let url = try BackupService.shared.exportBackup(store: store)
            exportedBackupURL = url
            refreshLocalInfo()
            statusMessage = "备份已生成：\(url.lastPathComponent)"
            statusStyle = .success
        } catch {
            statusMessage = error.localizedDescription
            statusStyle = .error
        }
    }

    private func restore(merge: Bool) {
        guard let url = pendingRestoreURL else { return }
        pendingRestoreURL = nil
        do {
            let manifest = try BackupService.shared.importBackup(from: url, store: store, merge: merge)
            statusMessage = "已恢复 \(manifest.homeConfigurations.count) 个首页、\(manifest.environments.count) 个环境、\(manifest.watchlist.count) 部待看"
            statusStyle = .success
            refreshLocalInfo()
            store.toast("备份恢复完成")
        } catch {
            statusMessage = error.localizedDescription
            statusStyle = .error
        }
    }
}
