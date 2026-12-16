import SwiftUI
import LocalAuthentication

enum LocalAuthHelper {
    static func biometricsAvailable() -> Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    static func authenticate(reason: String, completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        context.localizedCancelTitle = "取消"
        context.localizedFallbackTitle = "使用设备密码"
        var error: NSError?
        let policy: LAPolicy
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
            policy = .deviceOwnerAuthenticationWithBiometrics
        } else {
            policy = .deviceOwnerAuthentication
        }
        context.evaluatePolicy(policy, localizedReason: reason) { success, _ in
            DispatchQueue.main.async {
                completion(success)
            }
        }
    }
}

struct EnvironmentsView: View {
    @EnvironmentObject private var store: RexStore
    @State private var showCreate = false
    @State private var editingEnvironment: EnvironmentProfile?
    @State private var pinPromptEnvironment: EnvironmentProfile?
    @State private var pin = ""
    @State private var pinError: String?
    @State private var unlockSheetEnvironment: EnvironmentProfile?

    private var visibleEnvironments: [EnvironmentProfile] {
        store.environments.filter { !$0.isHidden || $0.id == store.activeEnvironmentID }
    }

    var body: some View {
        List {
            Section {
                ForEach(visibleEnvironments) { environment in
                    Button {
                        select(environment)
                    } label: {
                        environmentRow(environment)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if store.environments.count > 1 {
                            Button(role: .destructive) {
                                store.deleteEnvironment(id: environment.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                        Button {
                            editingEnvironment = environment
                        } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        .tint(.orange)
                    }
                }

                Button {
                    showCreate = true
                } label: {
                    Label("新建环境", systemImage: "plus.circle")
                        .foregroundStyle(RexTheme.accent)
                }
            } header: {
                Text("观影环境")
            } footer: {
                Text("每个环境拥有独立的资源库、首页与观影记录。开启锁定后，切换到该环境或从后台回到 App 时需要验证。")
            }
        }
        .scrollContentBackground(.hidden)
        .background(RexTheme.background)
        .navigationTitle("环境管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showCreate = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showCreate) {
            EnvironmentEditorView(environment: nil)
        }
        .sheet(item: $editingEnvironment) { environment in
            EnvironmentEditorView(environment: environment)
        }
        .sheet(item: $pinPromptEnvironment) { environment in
            PINPromptSheet(
                title: "解锁「\(environment.name)」",
                subtitle: "输入 4 位 PIN 码切换到该环境",
                onSubmit: { entered in
                    if store.verifyPIN(entered, for: environment.id) {
                        pinPromptEnvironment = nil
                        store.setActiveEnvironment(id: environment.id)
                        store.toast("已切换到「\(environment.name)」")
                        RexHaptics.success()
                    } else {
                        pinError = "PIN 不正确，请重试"
                        pin = ""
                        RexHaptics.error()
                    }
                },
                errorMessage: $pinError
            )
        }
    }

    private func environmentRow(_ environment: EnvironmentProfile) -> some View {
        let isActive = environment.id == store.activeEnvironmentID
        return HStack(spacing: 12) {
            Circle()
                .fill(RexTheme.color(hex: environment.accentHex))
                .frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(environment.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RexTheme.textPrimary)
                    if isActive { RexChip(text: "当前") }
                    if environment.isHidden { RexChip(text: "已隐藏", tint: RexTheme.textSecondary) }
                }
                Text("\(environment.libraryIDs.isEmpty ? "全部资源库" : "\(environment.libraryIDs.count) 个资源库") · \(store.homeConfig(id: environment.homeID)?.name ?? "默认首页")")
                    .font(.caption)
                    .foregroundStyle(RexTheme.textSecondary)
            }
            Spacer(minLength: 8)
            if environment.isLocked {
                Image(systemName: environment.lockType == .faceID ? "faceid" : "lock.fill")
                    .foregroundStyle(RexTheme.accent)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(RexTheme.textTertiary)
        }
        .padding(.vertical, 4)
    }

    private func select(_ environment: EnvironmentProfile) {
        guard environment.id != store.activeEnvironmentID else {
            editingEnvironment = environment
            return
        }
        switch environment.lockType {
        case .none:
            store.setActiveEnvironment(id: environment.id)
            store.toast("已切换到「\(environment.name)」")
            RexHaptics.selection()
        case .pin:
            pin = ""
            pinError = nil
            pinPromptEnvironment = environment
        case .faceID:
            LocalAuthHelper.authenticate(reason: "切换到「\(environment.name)」") { success in
                if success {
                    store.setActiveEnvironment(id: environment.id)
                    store.toast("已切换到「\(environment.name)」")
                    RexHaptics.success()
                } else if store.hasPIN(for: environment.id) {
                    pin = ""
                    pinError = nil
                    pinPromptEnvironment = environment
                } else {
                    store.toast("验证失败，未切换环境")
                }
            }
        }
    }
}

struct EnvironmentEditorView: View {
    @EnvironmentObject private var store: RexStore
    @Environment(\.dismiss) private var dismiss

    let environment: EnvironmentProfile?

    @State private var name = ""
    @State private var accentHex = "#F2C14E"
    @State private var libraryIDs: Set<String> = []
    @State private var homeID: String?
    @State private var lockType: LockType = .none
    @State private var pin = ""
    @State private var confirmPin = ""
    @State private var isHidden = false
    @State private var errorMessage: String?

    private let accentChoices = ["#F2C14E", "#FF6B6B", "#63C5DA", "#7BD88F", "#C792EA", "#FFA94D"]

    private var isEditing: Bool { environment != nil }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("名称与外观") {
                    RexTextInput(title: "环境名称", text: $name, placeholder: "例如：家庭影院")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("强调色")
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                        HStack(spacing: 12) {
                            ForEach(accentChoices, id: \.self) { hex in
                                Button {
                                    accentHex = hex
                                } label: {
                                    Circle()
                                        .fill(RexTheme.color(hex: hex))
                                        .frame(width: 30, height: 30)
                                        .overlay(
                                            Circle().stroke(Color.white, lineWidth: accentHex == hex ? 2 : 0)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Section("内容") {
                    Picker("首页配置", selection: $homeID) {
                        Text("默认首页").tag(String?.none)
                        ForEach(store.homeConfigurations) { config in
                            Text(config.name).tag(Optional(config.id))
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("资源库（不选则显示全部）")
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                        if store.libraries.isEmpty {
                            Text("还没有资源库").font(.footnote).foregroundStyle(RexTheme.textTertiary)
                        } else {
                            ForEach(store.libraries) { library in
                                Button {
                                    if libraryIDs.contains(library.id) {
                                        libraryIDs.remove(library.id)
                                    } else {
                                        libraryIDs.insert(library.id)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: libraryIDs.contains(library.id) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(libraryIDs.contains(library.id) ? RexTheme.accent : RexTheme.textTertiary)
                                        Text(library.name).foregroundStyle(RexTheme.textPrimary)
                                        Spacer()
                                        Text(library.kind.displayName)
                                            .font(.caption)
                                            .foregroundStyle(RexTheme.textTertiary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Section("锁定") {
                    Picker("锁定方式", selection: $lockType) {
                        ForEach(LockType.allCases) { type in
                            Text(type.label).tag(type)
                        }
                    }
                    if lockType == .pin {
                        RexTextInput(title: isEditing ? "新 PIN（留空则保持原 PIN）" : "设置 4 位 PIN", text: $pin, isSecure: true, keyboard: .numberPad)
                            .onChange(of: pin) { newValue in
                                let digits = newValue.filter(\.isNumber)
                                if digits.count > 4 { pin = String(digits.prefix(4)) } else if digits != newValue { pin = digits }
                            }
                        RexTextInput(title: "确认 PIN", text: $confirmPin, isSecure: true, keyboard: .numberPad)
                            .onChange(of: confirmPin) { newValue in
                                let digits = newValue.filter(\.isNumber)
                                if digits.count > 4 { confirmPin = String(digits.prefix(4)) } else if digits != newValue { confirmPin = digits }
                            }
                    }
                    if lockType == .faceID && !LocalAuthHelper.biometricsAvailable() {
                        Text("当前设备没有可用的 Face ID / 触控 ID，保存后可在锁屏界面回退到设备密码。")
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                    }
                    if lockType != .none {
                        Toggle("在环境列表中隐藏", isOn: $isHidden)
                    }
                }

                if let errorMessage {
                    Section {
                        RexBanner(text: errorMessage, style: .error)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(RexTheme.background)
            .navigationTitle(isEditing ? "编辑环境" : "新建环境")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(!canSave)
                }
            }
            .task {
                loadValues()
            }
        }
        .preferredColorScheme(.dark)
    }

    private func loadValues() {
        guard let environment else {
            accentHex = "#F2C14E"
            homeID = store.homeConfigurations.first?.id
            libraryIDs = []
            return
        }
        name = environment.name
        accentHex = environment.accentHex
        libraryIDs = Set(environment.libraryIDs)
        homeID = environment.homeID
        lockType = environment.lockType
        isHidden = environment.isHidden
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "环境名称不能为空"
            return
        }
        if lockType == .pin {
            if pin.isEmpty {
                if environment == nil || !store.hasPIN(for: environment?.id ?? "") {
                    errorMessage = "请设置 4 位 PIN 码"
                    return
                }
            } else {
                guard pin.count == 4 else {
                    errorMessage = "PIN 码必须为 4 位数字"
                    return
                }
                guard pin == confirmPin else {
                    errorMessage = "两次输入的 PIN 不一致"
                    return
                }
            }
        }

        var target: EnvironmentProfile
        if let environment {
            target = environment
        } else {
            target = store.addEnvironment(name: trimmedName, libraryIDs: Array(libraryIDs), homeID: homeID)
        }
        target.name = trimmedName
        target.accentHex = accentHex
        target.libraryIDs = Array(libraryIDs)
        target.homeID = homeID
        target.lockType = lockType
        target.isHidden = isHidden
        store.updateEnvironment(target)
        switch lockType {
        case .pin:
            if pin.count == 4 { store.setPIN(pin, for: target.id) }
        case .none, .faceID:
            if !store.hasPIN(for: target.id) || pin.count == 4 {
                store.removePIN(for: target.id)
                if pin.count == 4 { store.setPIN(pin, for: target.id) }
            }
        }

        RexHaptics.success()
        dismiss()
    }
}

struct PINPromptSheet: View {
    let title: String
    let subtitle: String
    let onSubmit: (String) -> Void
    @Binding var errorMessage: String?
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
                PINPadView(pin: $pin) { entered in
                    onSubmit(entered)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(RexTheme.danger)
                }
                Spacer()
            }
            .padding(.top, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RexTheme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct PINPadView: View {
    @Binding var pin: String
    let onComplete: (String) -> Void

    private let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["", "0", "delete"]]

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(index < pin.count ? RexTheme.accent : Color.white.opacity(0.18))
                        .frame(width: 13, height: 13)
                }
            }
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 18) {
                    ForEach(row, id: \.self) { key in
                        Button {
                            tap(key)
                        } label: {
                            Group {
                                if key == "delete" {
                                    Image(systemName: "delete.left")
                                        .font(.system(size: 22, weight: .medium))
                                } else {
                                    Text(key)
                                        .font(.system(size: 24, weight: .semibold))
                                }
                            }
                            .foregroundStyle(RexTheme.textPrimary)
                            .frame(width: 72, height: 72)
                            .background(
                                Circle().fill(key.isEmpty ? Color.clear : Color.white.opacity(0.08))
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(key.isEmpty)
                    }
                }
            }
        }
    }

    private func tap(_ key: String) {
        RexHaptics.light()
        if key == "delete" {
            if !pin.isEmpty { pin.removeLast() }
            return
        }
        guard !key.isEmpty, pin.count < 4 else { return }
        pin.append(key)
        if pin.count == 4 {
            onComplete(pin)
        }
    }
}

struct EnvironmentLockView: View {
    @EnvironmentObject private var store: RexStore
    let environment: EnvironmentProfile
    let onUnlock: () -> Void

    @State private var pin = ""
    @State private var usePIN = false
    @State private var errorMessage: String?
    @State private var isAuthenticating = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [RexTheme.background, Color(red: 0.09, green: 0.08, blue: 0.07), RexTheme.background],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 20) {
                Spacer()
                ZStack {
                    Circle()
                        .fill(RexTheme.accent.opacity(0.16))
                        .frame(width: 88, height: 88)
                    Image(systemName: environment.lockType == .faceID ? "faceid" : "lock.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(RexTheme.accent)
                }
                Text(environment.name)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(RexTheme.textPrimary)
                Text(environment.lockType == .pin ? "输入 PIN 码解锁环境" : "验证身份以解锁环境")
                    .font(.subheadline)
                    .foregroundStyle(RexTheme.textSecondary)

                if environment.lockType == .pin || usePIN {
                    PINPadView(pin: $pin) { entered in
                        submit(entered)
                    }
                    .padding(.top, 6)
                } else {
                    Button {
                        authenticateBiometric()
                    } label: {
                        HStack(spacing: 8) {
                            if isAuthenticating { ProgressView().tint(.black) }
                            Label("使用 Face ID 解锁", systemImage: "faceid")
                        }
                        .frame(maxWidth: 240)
                    }
                    .buttonStyle(RexPrimaryButtonStyle())
                    .disabled(isAuthenticating)
                    if store.hasPIN(for: environment.id) {
                        Button("输入 PIN 码") {
                            usePIN = true
                            pin = ""
                            errorMessage = nil
                        }
                        .buttonStyle(RexSecondaryButtonStyle())
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(RexTheme.danger)
                }
                Spacer()
            }
            .padding(24)
        }
    }

    private func submit(_ entered: String) {
        if store.verifyPIN(entered, for: environment.id) {
            RexHaptics.success()
            onUnlock()
        } else {
            errorMessage = "PIN 不正确，请重试"
            pin = ""
            RexHaptics.error()
        }
    }

    private func authenticateBiometric() {
        isAuthenticating = true
        LocalAuthHelper.authenticate(reason: "解锁「\(environment.name)」环境") { success in
            isAuthenticating = false
            if success {
                RexHaptics.success()
                onUnlock()
            } else {
                errorMessage = "验证失败，请重试"
                if store.hasPIN(for: environment.id) {
                    usePIN = true
                }
            }
        }
    }
}
