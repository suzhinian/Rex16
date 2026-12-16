import SwiftUI
import UIKit

struct LocalFeedbackEntry: Codable, Identifiable {
    var id: String = UUID().uuidString
    var kind: String
    var title: String
    var body: String
    var contact: String
    var createdAt: Date = Date()
    var submitted: Bool = false
}

struct FeedbackView: View {
    @EnvironmentObject private var store: RexStore

    @State private var kind = "问题反馈"
    @State private var title = ""
    @State private var content = ""
    @State private var contact = ""
    @State private var includeDiagnostics = true
    @State private var isSubmitting = false
    @State private var message: String?
    @State private var messageStyle: RexBanner.Style = .info
    @State private var entries: [LocalFeedbackEntry] = []

    private let kinds = ["问题反馈", "功能建议", "播放问题", "其他"]

    private var feedbackFile: URL {
        AppDatabase.rootDirectory.appendingPathComponent("feedback.json")
    }

    private var canSubmit: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section("反馈内容") {
                Picker("类型", selection: $kind) {
                    ForEach(kinds, id: \.self) { Text($0).tag($0) }
                }
                RexTextInput(title: "标题", text: $title, placeholder: "一句话描述问题或建议")
                VStack(alignment: .leading, spacing: 6) {
                    Text("详细描述")
                        .font(.caption)
                        .foregroundStyle(RexTheme.textSecondary)
                    TextEditor(text: $content)
                        .frame(minHeight: 120)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
                }
                RexTextInput(title: "联系方式（可选）", text: $contact, placeholder: "邮箱或其他联系方式")
                Toggle("附带诊断信息", isOn: $includeDiagnostics)
            }

            Section {
                Button {
                    submit()
                } label: {
                    HStack {
                        if isSubmitting { ProgressView().scaleEffect(0.8) }
                        Text(isSubmitting ? "正在提交…" : "提交反馈")
                    }
                }
                .disabled(!canSubmit || isSubmitting)
            } footer: {
                Text("未配置反馈服务地址时，反馈会保存在本机；可在设置中填写反馈服务地址接入自建服务。")
            }

            if let message {
                Section {
                    RexBanner(text: message, style: messageStyle)
                }
            }

            Section("诊断日志") {
                Toggle("写入系统日志", isOn: Binding(
                    get: { store.settings.diagLogging },
                    set: { newValue in
                        store.updateSettings { $0.diagLogging = newValue }
                        UserDefaults.standard.set(newValue, forKey: "rex.diag.logging")
                    }
                ))
                HStack {
                    Button {
                        UIPasteboard.general.string = RexDiagnostics.summary() + "\n" + RexLog.shared.recent().joined(separator: "\n")
                        store.toast("诊断信息已复制")
                    } label: {
                        Label("复制诊断信息", systemImage: "doc.on.doc")
                    }
                    Spacer()
                    Button("清空日志") {
                        RexLog.shared.clear()
                        store.toast("日志已清空")
                    }
                    .foregroundStyle(RexTheme.danger)
                }
                if !RexLog.shared.recent(limit: 12).isEmpty {
                    Text(RexLog.shared.recent(limit: 12).joined(separator: "\n"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(RexTheme.textSecondary)
                        .lineLimit(12)
                }
            }

            if !entries.isEmpty {
                Section("本机反馈记录") {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(entry.title)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(RexTheme.textPrimary)
                                Spacer()
                                RexChip(text: entry.submitted ? "已提交" : "仅保存")
                            }
                            Text("\(entry.kind) · \(entry.createdAt.rexRelativeText)")
                                .font(.caption)
                                .foregroundStyle(RexTheme.textSecondary)
                            Text(entry.body)
                                .font(.caption)
                                .foregroundStyle(RexTheme.textSecondary)
                                .lineLimit(2)
                        }
                    }
                }
            }

            Section {
                RexTextInput(title: "反馈服务地址（可选）", text: Binding(
                    get: { store.settings.feedbackEndpoint },
                    set: { newValue in store.updateSettings { $0.feedbackEndpoint = newValue } }
                ), placeholder: "https://example.com/feedback", keyboard: .URL)
            } header: {
                Text("自建反馈服务")
            } footer: {
                Text("配置后提交会 POST JSON（kind、title、body、contact、diagnostics、appVersion）。")
            }
        }
        .scrollContentBackground(.hidden)
        .background(RexTheme.background)
        .navigationTitle("反馈与支持")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            loadEntries()
        }
    }

    private func loadEntries() {
        guard let data = try? Data(contentsOf: feedbackFile) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        entries = (try? decoder.decode([LocalFeedbackEntry].self, from: data)) ?? []
    }

    private func saveEntries() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entries) {
            try? data.write(to: feedbackFile, options: [.atomic])
        }
    }

    private func submit() {
        guard canSubmit else { return }
        isSubmitting = true
        message = nil
        var entry = LocalFeedbackEntry(
            kind: kind,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            body: content.trimmingCharacters(in: .whitespacesAndNewlines),
            contact: contact.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let diagnostics = includeDiagnostics
            ? (RexDiagnostics.summary() + "\n" + RexLog.shared.recent().joined(separator: "\n"))
            : ""
        let endpoint = store.settings.feedbackEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)

        if endpoint.isEmpty {
            entries.insert(entry, at: 0)
            saveEntries()
            isSubmitting = false
            message = "未配置反馈服务地址，反馈已保存在本机。"
            messageStyle = .info
            title = ""
            content = ""
            return
        }

        guard let url = URL(string: endpoint) else {
            isSubmitting = false
            message = "反馈服务地址无效"
            messageStyle = .error
            return
        }
        let payload: [String: Any] = [
            "kind": entry.kind,
            "title": entry.title,
            "body": entry.body,
            "contact": entry.contact,
            "diagnostics": diagnostics,
            "appVersion": "\(RexStore.appVersion) (\(RexStore.buildNumber))",
            "device": UIDevice.current.model,
            "systemVersion": UIDevice.current.systemVersion
        ]
        Task {
            do {
                let response = try await HTTPClient.shared.send(
                    method: "POST",
                    url: url,
                    headers: ["Content-Type": "application/json"],
                    body: JSONBody.data(payload)
                )
                guard response.isSuccess else {
                    throw HTTPError.status(response.statusCode, response.text)
                }
                entry.submitted = true
                await MainActor.run {
                    entries.insert(entry, at: 0)
                    saveEntries()
                    isSubmitting = false
                    message = "反馈已提交，感谢你的反馈。"
                    messageStyle = .success
                    title = ""
                    content = ""
                    RexHaptics.success()
                }
            } catch {
                await MainActor.run {
                    entry.submitted = false
                    entries.insert(entry, at: 0)
                    saveEntries()
                    isSubmitting = false
                    message = "提交失败：\(error.localizedDescription)。已保存在本机。"
                    messageStyle = .error
                }
            }
        }
    }
}
