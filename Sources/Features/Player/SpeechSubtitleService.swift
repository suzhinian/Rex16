import Foundation
import AVFoundation
import Combine
import Speech

enum SpeechSubtitleError: LocalizedError {
    case notAuthorized
    case recognizerUnavailable
    case exportFailed(String)
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized: return "未获得语音识别权限，请在系统设置中允许 Rex 使用语音识别"
        case .recognizerUnavailable: return "当前语言或设备的语音识别服务不可用"
        case .exportFailed(let message): return "音频导出失败：\(message)"
        case .recognitionFailed(let message): return "语音识别失败：\(message)"
        }
    }
}

/// iOS 16 兼容的本地语音转字幕：导出音轨后交给 Speech 框架识别，逐段生成 SRT 风格字幕。
final class SpeechSubtitleService: ObservableObject {
    @Published var isWorking = false
    @Published var statusText = ""
    @Published var errorMessage: String?
    @Published var cues: [SubtitleCue] = []

    private var activeTask: SFSpeechRecognitionTask?

    struct SpeechLocale: Identifiable, Hashable {
        let id: String
        let name: String
    }

    static let supportedLocales: [SpeechLocale] = [
        SpeechLocale(id: "zh-CN", name: "简体中文"),
        SpeechLocale(id: "zh-TW", name: "繁体中文"),
        SpeechLocale(id: "en-US", name: "English"),
        SpeechLocale(id: "ja-JP", name: "日本語"),
        SpeechLocale(id: "ko-KR", name: "한국어"),
        SpeechLocale(id: "es-ES", name: "Español"),
        SpeechLocale(id: "fr-FR", name: "Français")
    ]

    func transcribe(item: MediaItem, library: Library, localeIdentifier: String) async {
        await MainActor.run {
            self.isWorking = true
            self.errorMessage = nil
            self.cues = []
            self.statusText = "正在请求语音识别权限…"
        }
        do {
            let status = await requestAuthorization()
            guard status == .authorized else { throw SpeechSubtitleError.notAuthorized }

            let source = try await LibraryManager.shared.playbackSource(for: item, library: library)
            var audioURL = source.url
            if !source.isLocalFile {
                await MainActor.run { self.statusText = "正在缓存视频文件…" }
                audioURL = try await LibraryManager.shared.downloadToOffline(item: item, library: library)
            }

            await MainActor.run { self.statusText = "正在导出音频…" }
            let exportURL = try await exportAudio(from: audioURL)
            defer { try? FileManager.default.removeItem(at: exportURL) }

            await MainActor.run { self.statusText = "正在识别语音…" }
            guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)), recognizer.isAvailable else {
                throw SpeechSubtitleError.recognizerUnavailable
            }
            let request = SFSpeechURLRecognitionRequest(url: exportURL)
            request.shouldReportPartialResults = false
            request.taskHint = .dictation
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }
            let segments = try await recognize(request: request, recognizer: recognizer)
            guard !segments.isEmpty else { throw SpeechSubtitleError.recognitionFailed("没有识别到语音内容") }
            let built = Self.buildCues(from: segments)
            await MainActor.run {
                self.cues = built
                self.isWorking = false
                self.statusText = "识别完成，共 \(built.count) 条字幕"
            }
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
                self.isWorking = false
                self.statusText = ""
            }
        }
    }

    private func requestAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func exportAudio(from url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw SpeechSubtitleError.exportFailed("无法创建导出会话")
        }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("rex-speech-\(UUID().uuidString).m4a")
        export.outputURL = output
        export.outputFileType = .m4a
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            export.exportAsynchronously {
                continuation.resume(returning: ())
            }
        }
        guard export.status == .completed else {
            throw SpeechSubtitleError.exportFailed(export.error?.localizedDescription ?? "导出未完成")
        }
        return output
    }

    private struct RecognizedSegment {
        let text: String
        let start: TimeInterval
        let duration: TimeInterval
    }

    private func recognize(
        request: SFSpeechURLRecognitionRequest,
        recognizer: SFSpeechRecognizer
    ) async throws -> [RecognizedSegment] {
        try await withCheckedThrowingContinuation { continuation in
            var finished = false
            let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                if let error {
                    if !finished {
                        finished = true
                        continuation.resume(throwing: SpeechSubtitleError.recognitionFailed(error.localizedDescription))
                    }
                    return
                }
                guard let result, result.isFinal else { return }
                if !finished {
                    finished = true
                    let segments = result.bestTranscription.segments.map {
                        RecognizedSegment(text: $0.substring, start: TimeInterval($0.timestamp), duration: TimeInterval($0.duration))
                    }
                    self?.activeTask = nil
                    continuation.resume(returning: segments)
                }
            }
            self.activeTask = task
        }
    }

    private static func buildCues(from segments: [RecognizedSegment]) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        var currentText = ""
        var currentStart: TimeInterval = 0
        var currentEnd: TimeInterval = 0
        var lastEnd: TimeInterval = 0

        func flush() {
            let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                currentText = ""
                return
            }
            let start = max(0, currentStart)
            let end = max(start + 0.5, currentEnd)
            cues.append(SubtitleCue(id: "speech-\(cues.count)-\(Int(start * 1000))", start: start, end: end, text: text))
            currentText = ""
        }

        for segment in segments {
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            let start = segment.start
            let end = segment.start + max(0.15, segment.duration)
            if currentText.isEmpty {
                currentText = text
                currentStart = start
                currentEnd = end
            } else {
                let gap = start - lastEnd
                let needsBreak = gap > 0.8 || currentText.count >= 24 || start - currentStart > 7
                if needsBreak {
                    flush()
                    currentText = text
                    currentStart = start
                    currentEnd = end
                } else {
                    currentText += text
                    currentEnd = end
                }
            }
            lastEnd = end
        }
        flush()
        return cues
    }
}
