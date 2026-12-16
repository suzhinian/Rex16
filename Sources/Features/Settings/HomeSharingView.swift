import SwiftUI
import Network

struct HomeShareExportView: View {
    @EnvironmentObject private var store: RexStore
    @ObservedObject private var service = HomeSharingService.shared

    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill((service.isRunning ? RexTheme.success : RexTheme.textTertiary).opacity(0.16))
                            .frame(width: 48, height: 48)
                        Image(systemName: service.isRunning ? "antenna.radiowaves.left.and.right" : "wifi.slash")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(service.isRunning ? RexTheme.success : RexTheme.textSecondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(service.isRunning ? "正在分享「\(store.activeHome.name)」" : "分享未启动")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(RexTheme.textPrimary)
                        Text(service.isRunning ? "同一 Wi-Fi 下的设备可在「从附近设备导入」中发现本机。" : "启动后会通过 Bonjour 广播首页配置。")
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                    }
                }
                .padding(.vertical, 4)
                if let port = service.port, service.isRunning {
                    HStack {
                        Text("Bonjour 服务")
                        Spacer()
                        Text("_rex-home._tcp · 端口 \(port)")
                            .foregroundStyle(RexTheme.textSecondary)
                    }
                    .font(.caption)
                }
            }

            Section("分享内容") {
                Label("包含：首页布局与脚本模块配置", systemImage: "checkmark.circle")
                    .foregroundStyle(RexTheme.textPrimary)
                Label("不包含：资源库账号、密码与本地媒体文件", systemImage: "lock.shield")
                    .foregroundStyle(RexTheme.textPrimary)
            }

            if let errorMessage {
                Section {
                    RexBanner(text: errorMessage, style: .error)
                }
            }

            Section {
                Button {
                    startSharing()
                } label: {
                    Label("重新广播", systemImage: "arrow.clockwise")
                }
                Button(role: .destructive) {
                    service.stop()
                } label: {
                    Label("停止分享", systemImage: "stop.circle")
                }
                .disabled(!service.isRunning)
            }
        }
        .scrollContentBackground(.hidden)
        .background(RexTheme.background)
        .navigationTitle("分享当前首页")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            startSharing()
        }
        .onDisappear {
            service.stop()
        }
    }

    private func startSharing() {
        errorMessage = nil
        do {
            try service.start(serviceName: "Rex") { [weak store] in
                guard let store else { return nil }
                return HomeSharingService.shared.makePayload(store: store)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct HomeSharingImportView: View {
    @EnvironmentObject private var store: RexStore
    @StateObject private var browser = HomeShareBrowser()

    @State private var busy = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?

    var body: some View {
        List {
            if let errorMessage {
                Section {
                    RexBanner(text: errorMessage, style: .error)
                }
            }
            if let statusMessage {
                Section {
                    RexBanner(text: statusMessage, style: .success)
                }
            }

            Section {
                if browser.devices.isEmpty {
                    HStack(spacing: 10) {
                        if browser.isBrowsing { ProgressView() }
                        Text(browser.isBrowsing ? "正在搜索同一 Wi-Fi 下的 Rex 设备…" : "搜索已停止")
                            .font(.footnote)
                            .foregroundStyle(RexTheme.textSecondary)
                    }
                } else {
                    ForEach(browser.devices) { device in
                        Button {
                            importFrom(device)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "wifi")
                                    .foregroundStyle(RexTheme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(RexTheme.textPrimary)
                                    Text("点击导入该设备的首页配置")
                                        .font(.caption)
                                        .foregroundStyle(RexTheme.textSecondary)
                                }
                                Spacer()
                                if busy { ProgressView() }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text("附近设备")
            } footer: {
                Text("两台设备需要连接同一 Wi-Fi，并在对方设备上打开「首页编辑 → 分享当前首页」。")
            }

            Section("说明") {
                Text("导入只会新增一个首页配置并切换到它，不会覆盖现有资源库和账号。")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(RexTheme.background)
        .navigationTitle("从附近设备导入")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            browser.start()
        }
        .onDisappear {
            browser.stop()
        }
    }

    private func importFrom(_ device: HomeShareDevice) {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        statusMessage = nil
        Task {
            do {
                let payload = try await browser.fetchPayload(from: device)
                var installedModules: [String] = []
                for (_, script) in payload.moduleScripts {
                    if let module = try? await ModuleManager.shared.installDownloadedScript(Data(script.utf8)) {
                        installedModules.append(module.title)
                    }
                }
                await MainActor.run {
                    let config = HomeConfiguration(
                        name: payload.name + "（导入）",
                        widgets: payload.widgets,
                        sharedBy: payload.creator
                    )
                    store.updateHome(config)
                    if var env = store.activeEnvironment {
                        env.homeID = config.id
                        store.updateEnvironment(env)
                    }
                    busy = false
                    statusMessage = "已导入首页「\(config.name)」" + (installedModules.isEmpty ? "" : "，并安装 \(installedModules.count) 个模块")
                    store.toast("已导入首页「\(config.name)」")
                    RexHaptics.success()
                }
            } catch {
                await MainActor.run {
                    busy = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
