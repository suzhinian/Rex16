import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ModulesSettingsView: View {
    @EnvironmentObject private var store: RexStore

    @State private var showURLAlert = false
    @State private var importURL = ""
    @State private var showModuleFilePicker = false
    @State private var isImporting = false
    @State private var errorMessage: String?
    @State private var isUpdatingOfficial = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let errorMessage {
                    RexBanner(text: errorMessage, style: .error)
                }

                if store.modules.isEmpty {
                    RexEmptyStateView(
                        systemImage: "puzzlepiece.extension",
                        title: "还没有脚本模块",
                        message: "可导入官方模块或第三方 JavaScript 模块（WidgetMetadata 约定）。",
                        actionTitle: "更新官方模块"
                    ) {
                        updateOfficial()
                    }
                    .padding(.top, 40)
                } else {
                    ForEach(store.modules) { module in
                        HStack(alignment: .top, spacing: 8) {
                            NavigationLink {
                                ModuleDetailView(module: module)
                            } label: {
                                ModuleRowContent(module: module)
                            }
                            .buttonStyle(.plain)
                            Button {
                                ModuleManager.shared.setEnabled(!module.enabled, for: module)
                            } label: {
                                Image(systemName: module.enabled ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(module.enabled ? RexTheme.accent : RexTheme.textTertiary)
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .rexCardBackground(cornerRadius: 16)
                        .opacity(module.enabled ? 1 : 0.68)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationTitle("脚本模块")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        importURL = ""
                        showURLAlert = true
                    } label: {
                        Label("从 URL 导入模块", systemImage: "link")
                    }
                    Button {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                            showModuleFilePicker = true
                        }
                    } label: {
                        Label("从文件导入模块", systemImage: "doc")
                    }
                    Button {
                        updateOfficial()
                    } label: {
                        Label("更新官方模块", systemImage: "arrow.clockwise")
                    }
                } label: {
                    if isImporting || isUpdatingOfficial {
                        ProgressView()
                    } else {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .alert("从 URL 导入模块", isPresented: $showURLAlert) {
            TextField("https://example.com/module.js", text: $importURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
            Button("导入") {
                importFromURL(importURL)
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("脚本需包含全局 WidgetMetadata，并实现所需函数。")
        }
        .sheet(isPresented: $showModuleFilePicker) {
            ModuleFilePicker(
                contentTypes: Self.importContentTypes,
                onPick: { url in
                    showModuleFilePicker = false
                    importFromFile(url)
                },
                onCancel: {
                    showModuleFilePicker = false
                }
            )
            .ignoresSafeArea()
        }
    }

    /// iOS 16 文件选择器使用具体类型，避免部分文件被置灰。
    private static var importContentTypes: [UTType] {
        var types: [UTType] = [.data, .text, .sourceCode, .plainText, .item]
        for ext in ["js", "mjs", "json", "txt", "rexmod"] {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }

    private func importFromURL(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "请输入模块地址"
            return
        }
        isImporting = true
        errorMessage = nil
        Task {
            do {
                let module = try await ModuleManager.shared.importModule(fromRemoteURL: trimmed)
                await MainActor.run {
                    isImporting = false
                    store.toast("已导入模块「\(module.title)」")
                }
            } catch {
                await MainActor.run {
                    isImporting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func importFromFile(_ url: URL) {
        isImporting = true
        errorMessage = nil
        Task {
            do {
                let module = try await ModuleManager.shared.importModule(fromFileURL: url)
                await MainActor.run {
                    isImporting = false
                    store.toast("已导入模块「\(module.title)」")
                }
            } catch {
                await MainActor.run {
                    isImporting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func updateOfficial() {
        guard !isUpdatingOfficial else { return }
        isUpdatingOfficial = true
        errorMessage = nil
        Task {
            await ModuleManager.shared.bootstrapOfficialModules(force: true)
            await MainActor.run {
                isUpdatingOfficial = false
                store.toast("官方模块已更新")
            }
        }
    }
}

private struct ModuleRowContent: View {
    let module: InstalledModule

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(RexTheme.accent.opacity(0.14))
                    .frame(width: 44, height: 44)
                Image(systemName: module.isDanmuModule ? "text.bubble" : "puzzlepiece.extension")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(RexTheme.accent)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(module.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(RexTheme.textPrimary)
                    if module.isOfficial { RexChip(text: "官方") }
                    if module.isDanmuModule { RexChip(text: "弹幕", tint: RexTheme.success) }
                }
                if let description = module.metadata?.description, !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(RexTheme.textSecondary)
                        .lineLimit(2)
                }
                Text("\(module.id) · v\(module.version ?? "-")\(module.metadata?.author.map { " · \($0)" } ?? "")")
                    .font(.caption2)
                    .foregroundStyle(RexTheme.textTertiary)
                    .lineLimit(1)
                if let error = module.lastError, !error.isEmpty {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(RexTheme.danger)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
        }
    }
}

struct ModuleDetailView: View {
    @EnvironmentObject private var store: RexStore
    let moduleID: String
    @State private var selectedFunctionID: String = ""
    @State private var paramsText: [String: String] = [:]
    @State private var resultText: String = ""
    @State private var logLines: [String] = []
    @State private var isRunning = false
    @State private var errorMessage: String?

    init(module: InstalledModule) {
        self.moduleID = module.id
    }

    private var module: InstalledModule? {
        store.module(id: moduleID)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let module {
                    header(module)
                    functions(module)
                    runner(module)
                } else {
                    RexEmptyStateView(systemImage: "puzzlepiece", title: "模块已删除")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.bottom, 32)
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationTitle(module?.title ?? "模块")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if selectedFunctionID.isEmpty {
                selectedFunctionID = module?.functions.first?.id ?? ""
                populateDefaults()
            }
        }
    }

    private func header(_ module: InstalledModule) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(module.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(RexTheme.textPrimary)
                if module.isOfficial { RexChip(text: "官方") }
                if module.isDanmuModule { RexChip(text: "弹幕", tint: RexTheme.success) }
                Spacer()
            }
            if let description = module.metadata?.description, !description.isEmpty {
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(RexTheme.textSecondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                metaRow("标识", module.id)
                metaRow("版本", module.version ?? "-")
                metaRow("要求版本", module.metadata?.requiredVersion ?? "-")
                metaRow("作者", module.metadata?.author ?? "-")
                if let site = module.metadata?.site { metaRow("主页", site) }
                if let source = module.sourceURL { metaRow("来源", source) }
            }
            .padding(12)
            .rexCardBackground(cornerRadius: 14)

            HStack(spacing: 10) {
                Button {
                    ModuleManager.shared.setEnabled(!module.enabled, for: module)
                } label: {
                    Label(module.enabled ? "禁用模块" : "启用模块", systemImage: module.enabled ? "pause.circle" : "play.circle")
                }
                .buttonStyle(RexSecondaryButtonStyle())

                if !module.isOfficial {
                    Button(role: .destructive) {
                        ModuleManager.shared.remove(module)
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    .buttonStyle(RexSecondaryButtonStyle())
                }
            }
        }
    }

    private func metaRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(RexTheme.textTertiary)
                .frame(width: 60, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundStyle(RexTheme.textSecondary)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func functions(_ module: InstalledModule) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("模块内容")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(RexTheme.textPrimary)
            if module.functions.isEmpty {
                Text("该模块没有声明 modules 内容列表。")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
            } else {
                ForEach(module.functions, id: \.id) { fn in
                    Button {
                        selectedFunctionID = fn.id
                        populateDefaults()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fn.title ?? fn.functionName)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(RexTheme.textPrimary)
                                Text("函数：\(fn.functionName)" + (fn.type.map { " · 类型：\($0)" } ?? ""))
                                    .font(.caption)
                                    .foregroundStyle(RexTheme.textSecondary)
                            }
                            Spacer()
                            if selectedFunctionID == fn.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(RexTheme.accent)
                            }
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(selectedFunctionID == fn.id ? RexTheme.accent.opacity(0.12) : Color.white.opacity(0.05))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func runner(_ module: InstalledModule) -> some View {
        let fn = module.functions.first(where: { $0.id == selectedFunctionID })
        VStack(alignment: .leading, spacing: 10) {
            Text("调试运行")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(RexTheme.textPrimary)
            if let fn {
                Text("\(fn.title ?? fn.functionName) · \(fn.functionName)")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
                ForEach(fn.params ?? [], id: \.name) { param in
                    RexTextInput(
                        title: param.title ?? param.name,
                        text: Binding(
                            get: { paramsText[param.name] ?? param.value ?? "" },
                            set: { paramsText[param.name] = $0 }
                        ),
                        placeholder: param.value ?? ""
                    )
                }
                Button {
                    run(function: fn, moduleID: module.id)
                } label: {
                    HStack {
                        if isRunning { ProgressView().tint(.black) }
                        Text(isRunning ? "运行中…" : "运行函数")
                    }
                }
                .buttonStyle(RexPrimaryButtonStyle())
                .disabled(isRunning)
            }
            if let errorMessage {
                RexBanner(text: errorMessage, style: .error)
            }
            if !resultText.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("返回结果")
                        .font(.caption)
                        .foregroundStyle(RexTheme.textTertiary)
                    Text(resultText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(RexTheme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.35)))
                }
            }
            if !logLines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("日志")
                        .font(.caption)
                        .foregroundStyle(RexTheme.textTertiary)
                    Text(logLines.joined(separator: "\n"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(RexTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.35)))
                }
            }
        }
    }

    private func populateDefaults() {
        guard let module, let fn = module.functions.first(where: { $0.id == selectedFunctionID }) else { return }
        var values: [String: String] = paramsText
        for param in fn.params ?? [] {
            if values[param.name] == nil {
                if param.name == "language" {
                    values[param.name] = store.settings.metadataLanguage
                } else if let value = param.value {
                    values[param.name] = value
                } else if let first = param.enumOptions?.first?.value {
                    values[param.name] = first
                } else if (param.type ?? "").lowercased() == "page" {
                    values[param.name] = "1"
                } else {
                    values[param.name] = ""
                }
            }
        }
        paramsText = values
    }

    private func run(function: ModuleFunction, moduleID: String) {
        isRunning = true
        errorMessage = nil
        resultText = ""
        logLines = []
        var params: [String: Any] = [:]
        for param in function.params ?? [] {
            if let value = paramsText[param.name], !value.isEmpty { params[param.name] = value }
        }
        Task {
            do {
                let result = try await ModuleManager.shared.call(
                    moduleID: moduleID,
                    functionName: function.functionName,
                    params: params
                )
                await MainActor.run {
                    isRunning = false
                    logLines = result.logs
                    if let value = result.value,
                       let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
                       let text = String(data: data, encoding: .utf8) {
                        resultText = String(text.prefix(8000))
                    } else {
                        resultText = String(describing: result.value ?? "null")
                    }
                }
            } catch {
                await MainActor.run {
                    isRunning = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

/// iOS 16 稳定的文件选择器：UIDocumentPicker + asCopy，避免 SwiftUI fileImporter 返回不可读 URL。
struct ModuleFilePicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) { }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: ModuleFilePicker

        init(_ parent: ModuleFilePicker) {
            self.parent = parent
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                parent.onPick(url)
            } else {
                parent.onCancel()
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
