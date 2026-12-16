import SwiftUI

enum AITranslationError: LocalizedError {
    case missingKey
    case invalidURL
    case badStatus(Int, String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingKey: return "请先填写 AI 翻译 API Key"
        case .invalidURL: return "AI 服务地址无效"
        case .badStatus(let code, let body):
            return body.isEmpty ? "AI 服务返回 HTTP \(code)" : "AI 服务返回 HTTP \(code)：\(body.prefix(120))"
        case .invalidResponse: return "AI 服务返回的数据无法解析"
        }
    }
}

struct AITranslationResult {
    let content: String
    let totalTokens: Int
}

enum AITranslationService {
    static func translate(
        text: String,
        targetLanguage: String,
        baseURL: String,
        model: String,
        apiKey: String
    ) async throws -> AITranslationResult {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AITranslationError.missingKey }
        let base = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: base + "/chat/completions") else { throw AITranslationError.invalidURL }
        let body: [String: Any] = [
            "model": model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": "你是字幕翻译助手，把用户输入翻译成 \(targetLanguage)，只输出译文。"],
                ["role": "user", "content": text]
            ]
        ]
        guard let data = JSONBody.data(body) else { throw AITranslationError.invalidURL }
        let response = try await HTTPClient.shared.send(
            method: "POST",
            url: url,
            headers: [
                "Content-Type": "application/json",
                "Authorization": "Bearer \(key)"
            ],
            body: data
        )
        guard response.isSuccess else {
            throw AITranslationError.badStatus(response.statusCode, response.text)
        }
        guard let json = JSONBody.any(response.data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AITranslationError.invalidResponse
        }
        let tokens = ((json["usage"] as? [String: Any])?["total_tokens"] as? Int) ?? 0
        return AITranslationResult(content: content.trimmingCharacters(in: .whitespacesAndNewlines), totalTokens: tokens)
    }
}

struct SubtitleSettingsView: View {
    @EnvironmentObject private var store: RexStore

    private let colorChoices = ["#FFFFFF", "#FFE066", "#7FE7FF", "#9BF6A5", "#FFB3C7"]
    private struct MetadataLanguageOption: Identifiable {
        let id: String
        let name: String
    }

    private let metadataLanguages: [MetadataLanguageOption] = [
        MetadataLanguageOption(id: "zh-CN", name: "简体中文"),
        MetadataLanguageOption(id: "zh-TW", name: "繁體中文"),
        MetadataLanguageOption(id: "en-US", name: "English"),
        MetadataLanguageOption(id: "ja-JP", name: "日本語"),
        MetadataLanguageOption(id: "ko-KR", name: "한국어"),
        MetadataLanguageOption(id: "es-ES", name: "Español"),
        MetadataLanguageOption(id: "fr-FR", name: "Français")
    ]

    @State private var aiAPIKey = ""
    @State private var didLoadKey = false
    @State private var aiTestMessage: String?
    @State private var aiTestStyle: RexBanner.Style = .info
    @State private var isTestingAI = false
    @State private var tmdbTestMessage: String?
    @State private var tmdbTestStyle: RexBanner.Style = .info
    @State private var isTestingTMDB = false
    @State private var targetLanguage = "en"

    var body: some View {
        Form {
            subtitleAppearanceSection
            languageSection
            metadataSection
            aiSection
            speechSection
        }
        .scrollContentBackground(.hidden)
        .background(RexTheme.background)
        .navigationTitle("字幕与 AI 字幕")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !didLoadKey {
                didLoadKey = true
                aiAPIKey = KeychainStore.shared.string(account: "ai.apiKey") ?? ""
            }
        }
    }

    // MARK: - 字幕样式

    private var subtitleAppearanceSection: some View {
        Section {
            Toggle("启用字幕", isOn: boolBinding(\.subtitleEnabled))
            VStack(alignment: .leading, spacing: 6) {
                Text("字号：\(Int(store.settings.subtitleFontSize))")
                    .font(.caption)
                    .foregroundStyle(RexTheme.textSecondary)
                Slider(value: valueBinding(\.subtitleFontSize), in: 14...36, step: 1)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("字幕颜色")
                    .font(.caption)
                    .foregroundStyle(RexTheme.textSecondary)
                HStack(spacing: 12) {
                    ForEach(colorChoices, id: \.self) { hex in
                        Button {
                            store.updateSettings { $0.subtitleTextColorHex = hex }
                        } label: {
                            Circle()
                                .fill(RexTheme.color(hex: hex))
                                .frame(width: 28, height: 28)
                                .overlay(Circle().stroke(Color.white, lineWidth: store.settings.subtitleTextColorHex == hex ? 2 : 0))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("背景不透明度：\(Int(store.settings.subtitleBackgroundOpacity * 100))%")
                    .font(.caption)
                    .foregroundStyle(RexTheme.textSecondary)
                Slider(value: valueBinding(\.subtitleBackgroundOpacity), in: 0...0.9)
            }
            Toggle("字幕描边", isOn: boolBinding(\.subtitleOutline))
            Toggle("忽略 ASS 特效样式", isOn: boolBinding(\.ignoreASSOverride))
            Toggle("启用字幕 HDR 效果", isOn: boolBinding(\.subtitleHDR))

            VStack(alignment: .leading, spacing: 8) {
                Text("预览")
                    .font(.caption)
                    .foregroundStyle(RexTheme.textTertiary)
                Text("这是字幕样式预览 This is a subtitle preview")
                    .font(.system(size: CGFloat(store.settings.subtitleFontSize), weight: .semibold))
                    .foregroundStyle(RexTheme.color(hex: store.settings.subtitleTextColorHex))
                    .multilineTextAlignment(.center)
                    .shadow(color: store.settings.subtitleOutline ? .black.opacity(0.95) : .clear, radius: 2, x: 0, y: 1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.black.opacity(store.settings.subtitleBackgroundOpacity))
                    )
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.04)))
            }
        } header: {
            Text("字幕样式")
        } footer: {
            Text("普通字幕默认使用 App 样式；ASS 特效字幕默认保留原始效果，开启「忽略 ASS 特效样式」后统一使用 App 样式。")
        }
    }

    // MARK: - 语言偏好

    private var languageSection: some View {
        Section {
            LanguageOrderEditor(
                title: "字幕首选语言（按优先级排序）",
                languages: Binding(
                    get: { store.settings.preferredSubtitleLanguages },
                    set: { newValue in store.updateSettings { $0.preferredSubtitleLanguages = newValue } }
                )
            )
            LanguageOrderEditor(
                title: "音轨首选语言（按优先级排序）",
                languages: Binding(
                    get: { store.settings.preferredAudioLanguages },
                    set: { newValue in store.updateSettings { $0.preferredAudioLanguages = newValue } }
                )
            )
        } header: {
            Text("语言偏好")
        } footer: {
            Text("播放器会按此顺序自动选择外挂字幕与音轨语言（音轨选择能力取决于播放内核与片源）。")
        }
    }

    // MARK: - 元数据与 TMDB

    private var metadataSection: some View {
        Section {
            Picker("元数据语言", selection: valueBinding(\.metadataLanguage)) {
                ForEach(metadataLanguages) { option in
                    Text(option.name).tag(option.id)
                }
            }
            Picker("图片语言", selection: valueBinding(\.artworkLanguage)) {
                Text("跟随元数据语言").tag("auto")
                Text("影片原语言").tag("original")
            }
            Toggle("优先使用 TMDB 高清无字海报", isOn: boolBinding(\.preferTMDBTextlessPoster))
            Toggle("优先使用 TMDB 原始图片", isOn: boolBinding(\.preferTMDBOriginalArtwork))
            RexTextInput(title: "TMDB API Key", text: valueBinding(\.tmdbAPIKey), placeholder: "v3 API Key 或 v4 Bearer Token", isSecure: true)
            RexTextInput(title: "自定义 TMDB API 地址", text: valueBinding(\.tmdbBaseURL), placeholder: "https://api.themoviedb.org/3", keyboard: .URL)
            Button {
                testTMDB()
            } label: {
                HStack {
                    if isTestingTMDB { ProgressView().scaleEffect(0.8) }
                    Text(isTestingTMDB ? "正在测试…" : "测试 TMDB 连接")
                }
            }
            .disabled(isTestingTMDB || store.settings.tmdbAPIKey.trimmingCharacters(in: .whitespaces).isEmpty)
            if let tmdbTestMessage {
                RexBanner(text: tmdbTestMessage, style: tmdbTestStyle)
            }
        } header: {
            Text("元数据与 TMDB")
        } footer: {
            Text("原 App 的 TMDB 桥由服务端完成；重写版直接使用用户配置的 TMDB API Key，官方 rex.tmdb 模块也复用这里的密钥与地址。")
        }
    }

    // MARK: - AI 字幕翻译

    private var aiSection: some View {
        Section {
            Toggle("使用 AI 翻译", isOn: boolBinding(\.aiTranslationEnabled))
            RexTextInput(title: "OpenAI 兼容服务地址", text: valueBinding(\.aiBaseURL), placeholder: "https://api.openai.com/v1", keyboard: .URL)
            RexTextInput(title: "模型", text: valueBinding(\.aiModel), placeholder: "gpt-4o-mini")
            RexTextInput(title: "API Key（保存到钥匙串）", text: $aiAPIKey, placeholder: "sk-…", isSecure: true)
            Button("保存 API Key") {
                KeychainStore.shared.set(aiAPIKey, account: "ai.apiKey")
                store.toast("AI API Key 已保存到钥匙串")
            }
            Picker("测试翻译目标语言", selection: $targetLanguage) {
                ForEach(LanguageOrderEditor.allLanguages) { option in
                    Text(option.name).tag(option.id)
                }
            }
            Button {
                testTranslation()
            } label: {
                HStack {
                    if isTestingAI { ProgressView().scaleEffect(0.8) }
                    Text(isTestingAI ? "正在翻译…" : "发送测试字幕")
                }
            }
            .disabled(isTestingAI)
            if let aiTestMessage {
                RexBanner(text: aiTestMessage, style: aiTestStyle)
            }
            HStack {
                Text("累计 token 用量：\(store.settings.aiTokenUsage)")
                    .font(.caption)
                    .foregroundStyle(RexTheme.textSecondary)
                Spacer()
                Button("重置用量") {
                    store.updateSettings { $0.aiTokenUsage = 0 }
                }
                .font(.caption)
            }
        } header: {
            Text("AI 字幕翻译")
        } footer: {
            Text("iOS 16 没有系统 Translation 框架，重写版通过 OpenAI 兼容接口完成字幕翻译；密钥仅保存在本机钥匙串。用量为本地估算，实际费用以服务商账单为准。")
        }
    }

    // MARK: - 语音转字幕

    private var speechSection: some View {
        Section {
            Toggle("语音转字幕", isOn: boolBinding(\.speechSubtitleEnabled))
            Picker("识别语言", selection: valueBinding(\.speechLanguage)) {
                ForEach(SpeechSubtitleService.supportedLocales) { option in
                    Text(option.name).tag(option.id)
                }
            }
        } header: {
            Text("语音转字幕")
        } footer: {
            Text("重写版在 iOS 16 上直接使用系统 Speech 框架，在本机把音轨识别成字幕（设备支持时要求离线识别），无需下载模型；在播放器的「字幕」面板可对当前视频启动识别。")
        }
    }

    // MARK: - 操作

    private func testTMDB() {
        isTestingTMDB = true
        tmdbTestMessage = nil
        let client = TMDBClient(apiKey: store.settings.tmdbAPIKey, baseURL: store.settings.tmdbBaseURL)
        Task {
            do {
                let results = try await client.trending(mediaType: "all", window: "day", language: store.settings.metadataLanguage)
                await MainActor.run {
                    isTestingTMDB = false
                    tmdbTestMessage = "连接成功，返回 \(results.count) 条趋势内容"
                    tmdbTestStyle = .success
                }
            } catch {
                await MainActor.run {
                    isTestingTMDB = false
                    tmdbTestMessage = error.localizedDescription
                    tmdbTestStyle = .error
                }
            }
        }
    }

    private func testTranslation() {
        isTestingAI = true
        aiTestMessage = nil
        let key = aiAPIKey
        let settings = store.settings
        Task {
            do {
                let result = try await AITranslationService.translate(
                    text: "你好，字幕翻译测试。",
                    targetLanguage: targetLanguage,
                    baseURL: settings.aiBaseURL,
                    model: settings.aiModel,
                    apiKey: key
                )
                await MainActor.run {
                    isTestingAI = false
                    aiTestMessage = "测试成功：\(result.content)（本次 \(result.totalTokens) tokens）"
                    aiTestStyle = .success
                    store.updateSettings { $0.aiTokenUsage += result.totalTokens }
                }
            } catch {
                await MainActor.run {
                    isTestingAI = false
                    aiTestMessage = error.localizedDescription
                    aiTestStyle = .error
                }
            }
        }
    }

    private func boolBinding(_ keyPath: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in store.updateSettings { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func valueBinding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in store.updateSettings { $0[keyPath: keyPath] = newValue } }
        )
    }
}

struct LanguageOrderEditor: View {
    let title: String
    @Binding var languages: [String]

    struct LanguageOption: Identifiable, Hashable {
        let id: String
        let name: String
    }

    static let allLanguages: [LanguageOption] = [
        LanguageOption(id: "zh-Hans", name: "简体中文"),
        LanguageOption(id: "zh-Hant", name: "繁體中文"),
        LanguageOption(id: "en", name: "English"),
        LanguageOption(id: "ja", name: "日本語"),
        LanguageOption(id: "ko", name: "한국어"),
        LanguageOption(id: "es", name: "Español"),
        LanguageOption(id: "fr", name: "Français"),
        LanguageOption(id: "de", name: "Deutsch"),
        LanguageOption(id: "ru", name: "Русский")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(RexTheme.textSecondary)
            ForEach(languages.indices, id: \.self) { index in
                let code = languages[index]
                HStack(spacing: 8) {
                    Text(displayName(code))
                        .font(.system(size: 14))
                        .foregroundStyle(RexTheme.textPrimary)
                    Text(code)
                        .font(.caption2)
                        .foregroundStyle(RexTheme.textTertiary)
                    Spacer()
                    Button {
                        move(index, by: -1)
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .buttonStyle(.plain)
                    .disabled(index == 0)
                    Button {
                        move(index, by: 1)
                    } label: {
                        Image(systemName: "arrow.down")
                    }
                    .buttonStyle(.plain)
                    .disabled(index >= languages.count - 1)
                    Button {
                        languages.remove(at: index)
                    } label: {
                        Image(systemName: "minus.circle")
                            .foregroundStyle(RexTheme.danger)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }
            Menu {
                ForEach(Self.allLanguages.filter { !languages.contains($0.id) }) { option in
                    Button(option.name) {
                        languages.append(option.id)
                    }
                }
            } label: {
                Label("添加语言", systemImage: "plus.circle")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.accent)
            }
        }
        .padding(.vertical, 4)
    }

    private func displayName(_ code: String) -> String {
        Self.allLanguages.first(where: { $0.id == code })?.name ?? code
    }

    private func move(_ index: Int, by offset: Int) {
        let target = index + offset
        guard languages.indices.contains(index), languages.indices.contains(target) else { return }
        languages.swapAt(index, target)
    }
}
