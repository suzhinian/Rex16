import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

struct AddLibraryView: View {
    @EnvironmentObject private var store: RexStore
    @Environment(\.dismiss) private var dismiss

    let editingLibrary: Library?

    @State private var name = ""
    @State private var kind: SourceKind = .emby
    @State private var serverURL = ""
    @State private var rootPath = ""
    @State private var shareName = ""
    @State private var username = ""
    @State private var password = ""
    @State private var clientID = ""

    @State private var didLoad = false
    @State private var isTesting = false
    @State private var isSaving = false
    @State private var testMessage: String?
    @State private var testStyle: RexBanner.Style = .info
    @State private var errorMessage: String?
    @State private var cloudLoginLibrary: Library?

    init(editingLibrary: Library? = nil) {
        self.editingLibrary = editingLibrary
    }

    private var isEditing: Bool { editingLibrary != nil }

    private var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if kind == .local { return true }
        return !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("来源类型") {
                    if isEditing {
                        HStack {
                            Image(systemName: kind.symbolName).foregroundStyle(RexTheme.accent)
                            Text(kind.displayName)
                            Spacer()
                            Text("不可更改").font(.caption).foregroundStyle(RexTheme.textTertiary)
                        }
                    } else {
                        Picker("类型", selection: $kind) {
                            ForEach(SourceKind.allCases) { item in
                                Text(item.displayName).tag(item)
                            }
                        }
                        .onChange(of: kind) { newValue in
                            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name == SourceKind.emby.displayName {
                                name = newValue.displayName
                            }
                        }
                    }
                    Text(kind.detail)
                        .font(.caption)
                        .foregroundStyle(RexTheme.textSecondary)
                }

                Section("基本信息") {
                    RexTextInput(title: "名称", text: $name, placeholder: "例如：客厅 Emby")
                }

                connectionSection

                Section {
                    Button {
                        runTest()
                    } label: {
                        HStack {
                            if isTesting { ProgressView().scaleEffect(0.8) }
                            Text(isTesting ? "正在测试…" : "测试连接")
                        }
                    }
                    .disabled(isTesting || !canSave)
                    if let testMessage {
                        RexBanner(text: testMessage, style: testStyle)
                    }
                } header: {
                    Text("连接检查")
                } footer: {
                    Text("凭据会保存到系统钥匙串，不写入 iCloud 备份文件。")
                }

                if let errorMessage {
                    Section {
                        RexBanner(text: errorMessage, style: .error)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(RexTheme.background)
            .navigationTitle(isEditing ? "编辑资源库" : "添加资源库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("保存") }
                    }
                    .disabled(!canSave || isSaving)
                }
            }
            .task {
                loadInitialValues()
            }
            .sheet(item: $cloudLoginLibrary) { library in
                CloudDriveLoginView(library: library) {
                    dismiss()
                    let target = store.library(id: library.id) ?? library
                    Task { @MainActor in
                        await LibraryActions.scan(library: target, store: store)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var connectionSection: some View {
        switch kind {
        case .local:
            Section {
                RexTextInput(title: "文件夹", text: $rootPath, placeholder: "Media")
            } header: {
                Text("本地文件夹")
            } footer: {
                Text("路径相对于「文件」App 中 Rex 的 Documents 目录；留空或填「/」表示整个 Documents。也可以先在「文件」App 里把视频放入 Rex/Media。")
            }

        case .webdav:
            Section("WebDAV") {
                RexTextInput(title: "服务器地址", text: $serverURL, placeholder: "https://nas.example.com:5006", keyboard: .URL)
                RexTextInput(title: "根路径", text: $rootPath, placeholder: "/dav 或 /Movies")
                RexTextInput(title: "用户名", text: $username)
                RexTextInput(title: "密码", text: $password, isSecure: true)
            }

        case .emby:
            Section("Emby") {
                RexTextInput(title: "服务器地址", text: $serverURL, placeholder: "http://192.168.1.10:8096", keyboard: .URL)
                RexTextInput(title: "用户名", text: $username)
                RexTextInput(title: "密码", text: $password, isSecure: true)
            }

        case .smb:
            Section("SMB") {
                RexTextInput(title: "服务器地址", text: $serverURL, placeholder: "smb://192.168.1.10", keyboard: .URL)
                RexTextInput(title: "共享名称", text: $shareName, placeholder: "Media")
                RexTextInput(title: "根路径", text: $rootPath, placeholder: "/")
                RexTextInput(title: "用户名", text: $username)
                RexTextInput(title: "密码", text: $password, isSecure: true)
            }

        case .pan115, .guangya:
            Section {
                RexTextInput(title: "网盘桥接服务地址", text: $serverURL, placeholder: "https://cloud-bridge.example.com", keyboard: .URL)
                RexTextInput(title: "Bridge Client ID（可选）", text: $clientID)
            } header: {
                Text(kind.displayName)
            } footer: {
                Text("保存后会显示二维码，请使用\(kind.displayName) App 扫码并确认授权。桥接服务接口约定见 docs/IPA_ANALYSIS.md。")
            }

        case .drivemby:
            Section {
                RexTextInput(title: "服务地址", text: $serverURL, placeholder: "https://drivemby.example.com", keyboard: .URL)
                RexTextInput(title: "登录邮箱", text: $username, keyboard: .emailAddress)
                RexTextInput(title: "连接密码", text: $password, isSecure: true)
            } header: {
                Text("Drivemby")
            } footer: {
                Text("登录邮箱使用 Drivemby 控制台账号；连接密码在「播放器连接」里创建。")
            }
        }
    }

    private func loadInitialValues() {
        guard !didLoad else { return }
        didLoad = true
        if let editingLibrary {
            name = editingLibrary.name
            kind = editingLibrary.kind
            serverURL = editingLibrary.serverURL
            rootPath = editingLibrary.rootPath
            shareName = editingLibrary.shareName
            username = editingLibrary.username
            let credentials = store.credentials(for: editingLibrary)
            username = credentials.username.isEmpty ? editingLibrary.username : credentials.username
            password = credentials.password
            clientID = credentials.clientID
        } else {
            name = kind.displayName
            rootPath = kind == .local ? "Media" : "/"
        }
    }

    private func runTest() {
        isTesting = true
        testMessage = nil
        let params = (kind: kind, serverURL: serverURL, rootPath: rootPath, shareName: shareName, username: username, password: password)
        Task {
            do {
                let message = try await LibraryManager.shared.testConnection(
                    kind: params.kind,
                    serverURL: params.serverURL,
                    rootPath: params.rootPath,
                    shareName: params.shareName,
                    username: params.username,
                    password: params.password
                )
                await MainActor.run {
                    isTesting = false
                    testMessage = message
                    testStyle = .success
                }
            } catch {
                await MainActor.run {
                    isTesting = false
                    testMessage = error.localizedDescription
                    testStyle = .error
                }
            }
        }
    }

    @MainActor
    private func save() async {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedServer = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRoot = rootPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedShare = shareName.trimmingCharacters(in: .whitespacesAndNewlines)

        var library = editingLibrary ?? Library(name: trimmedName, kind: kind)
        library.name = trimmedName
        library.kind = kind
        library.serverURL = trimmedServer
        library.rootPath = trimmedRoot.isEmpty ? (kind == .local ? "Media" : "/") : trimmedRoot
        library.shareName = trimmedShare
        library.username = username.trimmingCharacters(in: .whitespacesAndNewlines)

        var credentials = LibraryCredentials(username: username, password: password)
        credentials.clientID = clientID

        do {
            switch kind {
            case .emby:
                let client = try await EmbyClient.authenticate(serverURL: library.serverURL, username: username, password: password)
                credentials.token = client.token
                credentials.userID = client.userID
            case .webdav:
                _ = try await LibraryManager.shared.testConnection(
                    kind: .webdav,
                    serverURL: library.serverURL,
                    rootPath: library.rootPath,
                    shareName: "",
                    username: username,
                    password: password
                )
            default:
                break
            }

            if let existing = editingLibrary {
                library = existing
                library.name = trimmedName
                library.serverURL = trimmedServer
                library.rootPath = trimmedRoot.isEmpty ? (kind == .local ? "Media" : "/") : trimmedRoot
                library.shareName = trimmedShare
                library.username = username
                store.addLibrary(library, credentials: credentials)
            } else {
                store.addLibrary(library, credentials: credentials)
            }

            let saved = store.library(id: library.id) ?? library
            if kind == .pan115 || kind == .guangya {
                isSaving = false
                cloudLoginLibrary = saved
                return
            }

            isSaving = false
            dismiss()
            Task { @MainActor in
                await LibraryActions.scan(library: saved, store: store)
            }
        } catch {
            errorMessage = error.localizedDescription
            isSaving = false
        }
    }
}

struct CloudDriveLoginView: View {
    @EnvironmentObject private var store: RexStore
    @Environment(\.dismiss) private var dismiss

    let library: Library
    let onDone: () -> Void

    @State private var statusText = "正在获取授权二维码…"
    @State private var userCode: String?
    @State private var verificationURL: URL?
    @State private var qrImage: UIImage?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text("登录\(library.kind.displayName)")
                        .font(.title3.bold())
                        .foregroundStyle(RexTheme.textPrimary)

                    if let qrImage {
                        Image(uiImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 220, height: 220)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
                    } else if errorMessage == nil {
                        ProgressView().frame(width: 220, height: 220)
                    }

                    if let userCode {
                        Text("授权口令：\(userCode)")
                            .font(.system(.body, design: .monospaced).weight(.semibold))
                            .foregroundStyle(RexTheme.accent)
                    }

                    Text(statusText)
                        .font(.subheadline)
                        .foregroundStyle(RexTheme.textSecondary)
                        .multilineTextAlignment(.center)

                    if let verificationURL {
                        Link("在浏览器打开授权页", destination: verificationURL)
                            .buttonStyle(RexSecondaryButtonStyle())
                    }

                    if let errorMessage {
                        RexBanner(text: errorMessage, style: .error)
                    }
                }
                .padding(24)
            }
            .background(RexTheme.background.ignoresSafeArea())
            .navigationTitle("扫码授权")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                await startLogin()
            }
        }
        .preferredColorScheme(.dark)
    }

    private func startLogin() async {
        do {
            let credentials = store.credentials(for: library)
            let client = try CloudDriveClient(
                provider: library.kind,
                baseURL: library.serverURL,
                clientID: credentials.clientID
            )
            let code = try await client.requestDeviceCode()
            await MainActor.run {
                userCode = code.userCode
                verificationURL = URL(string: code.verificationURL)
                qrImage = Self.makeQRCode(from: code.verificationURL)
                statusText = "请使用\(library.kind.displayName) App 扫码并确认授权"
            }
            await poll(client: client, deviceCode: code.deviceCode, interval: code.interval ?? 3)
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                statusText = "获取授权信息失败"
            }
        }
    }

    private func poll(client: CloudDriveClient, deviceCode: String, interval: Double) async {
        let deadline = Date().addingTimeInterval(600)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: UInt64(max(2.0, interval) * 1_000_000_000))
            if Task.isCancelled { return }
            do {
                let token = try await client.pollToken(deviceCode: deviceCode)
                var credentials = store.credentials(for: library)
                credentials.token = token.accessToken
                if let refresh = token.refreshToken {
                    credentials.refreshToken = refresh
                }
                if let expiresIn = token.expiresIn {
                    credentials.expiresAt = Date().addingTimeInterval(expiresIn)
                }
                store.saveCredentials(credentials, for: library)
                await MainActor.run {
                    statusText = "授权成功，正在开始扫描…"
                    RexHaptics.success()
                    onDone()
                }
                return
            } catch CloudDriveError.pending {
                continue
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    statusText = "授权失败，请关闭后重试"
                }
                return
            }
        }
        await MainActor.run {
            errorMessage = "授权已超时，请关闭后重新获取二维码"
            statusText = "等待授权超时"
        }
    }

    private static func makeQRCode(from string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let context = CIContext()
        guard let cgImage = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
