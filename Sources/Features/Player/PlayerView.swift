import SwiftUI
import AVFoundation
import AVKit
import UIKit
import UniformTypeIdentifiers

struct PlayerView: View {
    @EnvironmentObject private var store: RexStore
    @Environment(\.dismiss) private var dismiss

    @StateObject private var coordinator: PlayerCoordinator
    @StateObject private var speechService = SpeechSubtitleService()

    @State private var showControls = true
    @State private var hideToken = UUID()
    @State private var isSeeking = false
    @State private var seekPreview: TimeInterval = 0
    @State private var dragAxis: DragAxis?
    @State private var dragStartTime: TimeInterval = 0
    @State private var dragStartBrightness: CGFloat = 0
    @State private var hudText: String?
    @State private var hudToken = UUID()
    @State private var originalBrightness: CGFloat?

    @State private var showSubtitlePicker = false
    @State private var showRatePicker = false
    @State private var showSubtitleURLAlert = false
    @State private var subtitleURLText = ""
    @State private var showFileImporter = false
    @State private var showSpeechSheet = false
    @State private var isDownloading = false

    private enum DragAxis: Equatable {
        case horizontal
        case vertical
    }

    init(item: MediaItem, library: Library, queue: [MediaItem]) {
        _coordinator = StateObject(wrappedValue: PlayerCoordinator(item: item, library: library, queue: queue))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerLayerView(player: coordinator.player, gravity: coordinator.videoGravity) { layer in
                coordinator.attach(playerLayer: layer)
            }
            .ignoresSafeArea()

            if store.settings.subtitleEnabled, !coordinator.activeSubtitleText.isEmpty {
                VStack {
                    Spacer()
                    SubtitleTextOverlay(
                        text: coordinator.activeSubtitleText,
                        fontSize: store.settings.subtitleFontSize,
                        colorHex: store.settings.subtitleTextColorHex,
                        outline: store.settings.subtitleOutline,
                        backgroundOpacity: store.settings.subtitleBackgroundOpacity
                    )
                    .padding(.bottom, showControls ? 132 : 46)
                }
                .allowsHitTesting(false)
            }

            if store.settings.danmuEnabled, !coordinator.danmuComments.isEmpty {
                DanmuOverlayView(
                    comments: coordinator.danmuComments,
                    currentTime: coordinator.currentTime,
                    opacity: store.settings.danmuOpacity,
                    fontSize: store.settings.danmuFontSize
                )
                .ignoresSafeArea()
            }

            gestureLayer

            if coordinator.isBuffering {
                VStack(spacing: 12) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .scaleEffect(1.4)
                    if let message = coordinator.statusMessage, !message.isEmpty {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.75))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
            }

            if let hudText {
                hudView(hudText)
            }

            if let error = coordinator.errorMessage {
                errorOverlay(error)
            }

            if showControls && coordinator.errorMessage == nil {
                controlsOverlay
                    .transition(.opacity)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task {
            coordinator.store = store
            coordinator.autoPlayNext = store.settings.autoPlayNext
            coordinator.prefersAutoPiP = store.settings.autoPiP
            coordinator.setInitialRate(store.settings.defaultSpeed)
            await MainActor.run {
                if originalBrightness == nil { originalBrightness = UIScreen.main.brightness }
            }
            await coordinator.start()
            scheduleHideControls()
        }
        .onDisappear {
            coordinator.reportFinal()
            coordinator.cleanup()
            if let originalBrightness {
                UIScreen.main.brightness = originalBrightness
            }
        }
        .sheet(isPresented: $showSubtitlePicker) {
            SubtitlePickerSheet(
                coordinator: coordinator,
                onAddURL: {
                    showSubtitlePicker = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showSubtitleURLAlert = true }
                },
                onPickFile: {
                    showSubtitlePicker = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showFileImporter = true }
                },
                onSpeech: {
                    showSubtitlePicker = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showSpeechSheet = true }
                }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSpeechSheet) {
            SpeechSubtitleSheet(
                service: speechService,
                item: coordinator.currentItem,
                library: coordinator.library
            ) { cues, locale in
                coordinator.addGeneratedSubtitle(cues: cues, name: "AI 字幕 · \(locale)", language: locale)
                showSpeechSheet = false
            }
        }
        .confirmationDialog("播放速度", isPresented: $showRatePicker, titleVisibility: .visible) {
            ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0], id: \.self) { rate in
                Button(rateLabel(rate) + (abs(rate - coordinator.playbackRate) < 0.001 ? " ✓" : "")) {
                    coordinator.setRate(rate)
                    scheduleHideControls()
                }
            }
            Button("取消", role: .cancel) { }
        }
        .alert("从 URL 加载字幕", isPresented: $showSubtitleURLAlert) {
            TextField("https://example.com/subtitle.srt", text: $subtitleURLText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
            Button("加载") {
                let value = subtitleURLText
                Task { await coordinator.loadSubtitleFromURL(value) }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("支持 SRT、WebVTT、ASS/SSA 字幕。")
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url):
                Task { await coordinator.loadSubtitleFromFileURL(url) }
            case .failure(let error):
                store.toast("选择文件失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - 控制层

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Color.black.opacity(0.72), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 130)
                .overlay(alignment: .top) { topBar }
            Spacer()
            LinearGradient(colors: [.clear, Color.black.opacity(0.88)], startPoint: .top, endPoint: .bottom)
                .frame(height: 200)
                .overlay(alignment: .bottom) { bottomBar }
        }
        .ignoresSafeArea()
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.black.opacity(0.35)))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text(coordinator.currentItem.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let seriesTitle {
                    Text(seriesTitle)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            Button {
                showSubtitlePicker = true
            } label: {
                iconButtonImage(
                    "captions.bubble",
                    tint: coordinator.selectedSubtitleID != nil ? RexTheme.accent : .white
                )
            }
            .buttonStyle(.plain)

            Button {
                showRatePicker = true
            } label: {
                Text(rateLabel(coordinator.playbackRate))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(height: 38)
                    .padding(.horizontal, 10)
                    .background(Circle().fill(Color.black.opacity(0.35)).frame(width: 38, height: 38))
            }
            .buttonStyle(.plain)

            Menu {
                moreMenuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.black.opacity(0.35)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var moreMenuItems: some View {
        Button {
            coordinator.togglePiP()
        } label: {
            Label("画中画", systemImage: "pip")
        }

        Button {
            coordinator.toggleVideoGravity()
        } label: {
            Label(coordinator.videoGravity == .resizeAspect ? "填充屏幕" : "适应屏幕", systemImage: "rectangle.arrowtriangle.2.outward")
        }

        Button {
            showFileImporter = true
        } label: {
            Label("选择字幕文件", systemImage: "doc.text")
        }

        Button {
            showSubtitleURLAlert = true
        } label: {
            Label("从 URL 加载字幕", systemImage: "link")
        }

        Button {
            showSpeechSheet = true
        } label: {
            Label("AI 语音转字幕", systemImage: "waveform")
        }

        Button {
            let enabled = !store.settings.danmuEnabled
            store.updateSettings { $0.danmuEnabled = enabled }
            if enabled { Task { await coordinator.refreshDanmu() } }
        } label: {
            Label(store.settings.danmuEnabled ? "关闭弹幕" : "开启弹幕", systemImage: "text.bubble")
        }

        Button {
            startDownload()
        } label: {
            Label(isDownloading ? "正在下载…" : "下载到离线", systemImage: "arrow.down.circle")
        }
        .disabled(isDownloading)
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(timeString(isSeeking ? seekPreview : coordinator.currentTime))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 48, alignment: .leading)
                Slider(
                    value: seekBinding,
                    in: 0...max(coordinator.duration, 1),
                    onEditingChanged: { editing in
                        if editing {
                            isSeeking = true
                            seekPreview = coordinator.currentTime
                        } else {
                            isSeeking = false
                            coordinator.seek(to: seekPreview)
                            scheduleHideControls()
                        }
                    }
                )
                .tint(.white)
                Text(timeString(coordinator.duration))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 48, alignment: .trailing)
            }

            HStack(spacing: 24) {
                Button {
                    coordinator.skip(by: -10)
                    scheduleHideControls()
                } label: {
                    Image(systemName: "gobackward.10")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    coordinator.togglePlayPause()
                    scheduleHideControls()
                } label: {
                    Image(systemName: coordinator.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.plain)

                Button {
                    coordinator.skip(by: 10)
                    scheduleHideControls()
                } label: {
                    Image(systemName: "goforward.10")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Spacer()

                if coordinator.hasNext {
                    Button {
                        coordinator.advanceToNext()
                    } label: {
                        Label("下一集", systemImage: "forward.end.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 18)
    }

    private func iconButtonImage(_ name: String, tint: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 38, height: 38)
            .background(Circle().fill(Color.black.opacity(0.35)))
    }

    private var seekBinding: Binding<Double> {
        Binding(
            get: { isSeeking ? seekPreview : coordinator.currentTime },
            set: { newValue in
                if isSeeking {
                    seekPreview = newValue
                } else {
                    seekPreview = newValue
                    coordinator.seek(to: newValue)
                }
            }
        )
    }

    private var seriesTitle: String? {
        guard coordinator.currentItem.kind == .episode,
              let seriesID = coordinator.currentItem.seriesID,
              let series = store.item(id: seriesID) else { return nil }
        return series.title
    }

    // MARK: - 手势

    private var gestureLayer: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2, coordinateSpace: .local) { location in
                    if location.x < geo.size.width * 0.35 {
                        coordinator.skip(by: -10)
                        showHUD("-10 秒")
                    } else if location.x > geo.size.width * 0.65 {
                        coordinator.skip(by: 10)
                        showHUD("+10 秒")
                    } else {
                        coordinator.togglePlayPause()
                        scheduleHideControls()
                    }
                }
                .onTapGesture(count: 1, coordinateSpace: .local) { _ in
                    toggleControls()
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 14, coordinateSpace: .local)
                        .onChanged { value in
                            handleDragChanged(value, size: geo.size)
                        }
                        .onEnded { _ in
                            handleDragEnded()
                        }
                )
        }
        .ignoresSafeArea()
    }

    private func handleDragChanged(_ value: DragGesture.Value, size: CGSize) {
        if dragAxis == nil {
            dragAxis = abs(value.translation.width) > abs(value.translation.height) ? .horizontal : .vertical
            if dragAxis == .horizontal {
                dragStartTime = coordinator.currentTime
            } else {
                dragStartBrightness = UIScreen.main.brightness
                if originalBrightness == nil { originalBrightness = UIScreen.main.brightness }
            }
            withAnimation(.easeInOut(duration: 0.15)) { showControls = true }
        }

        switch dragAxis {
        case .horizontal:
            let duration = max(coordinator.duration, 1)
            let delta = Double(value.translation.width / max(size.width, 1)) * duration * 0.5
            let target = max(0, min(duration, dragStartTime + delta))
            seekPreview = target
            isSeeking = true
            showHUD(timeString(target))
        case .vertical:
            let delta = -value.translation.height / max(size.height, 1)
            let brightness = max(0, min(1, dragStartBrightness + delta))
            UIScreen.main.brightness = brightness
            showHUD("亮度 \(Int(brightness * 100))%")
        case .none:
            break
        }
    }

    private func handleDragEnded() {
        if dragAxis == .horizontal, isSeeking {
            coordinator.seek(to: seekPreview)
        }
        dragAxis = nil
        isSeeking = false
        scheduleHideControls()
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.18)) {
            showControls.toggle()
        }
        if showControls { scheduleHideControls() }
    }

    private func scheduleHideControls() {
        let token = UUID()
        hideToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            guard hideToken == token,
                  coordinator.isPlaying,
                  !isSeeking,
                  dragAxis == nil,
                  !showSubtitlePicker,
                  !showRatePicker,
                  !showSpeechSheet else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                showControls = false
            }
        }
    }

    private func showHUD(_ text: String) {
        hudText = text
        let token = UUID()
        hudToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            if hudToken == token {
                withAnimation(.easeOut(duration: 0.2)) { hudText = nil }
            }
        }
    }

    private func hudView(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 17, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.72)))
    }

    private func errorOverlay(_ error: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 34))
                .foregroundStyle(RexTheme.accent)
            Text("播放失败")
                .font(.headline)
                .foregroundStyle(.white)
            Text(error)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            if let source = coordinator.sourceDescription, !source.isEmpty {
                Text(source)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            if let diagnostic = coordinator.sourceDiagnostic, !diagnostic.isEmpty {
                ScrollView {
                    Text(diagnostic)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(maxHeight: 150)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
                .padding(.horizontal, 18)
                Button {
                    let text = "\(coordinator.errorMessage ?? "")\n\(coordinator.sourceDescription ?? "")\n\(diagnostic)"
                    UIPasteboard.general.string = text
                    store.toast("诊断信息已复制")
                } label: {
                    Label("复制诊断", systemImage: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(RexTheme.accent)
            }
            HStack(spacing: 12) {
                Button("关闭") { dismiss() }
                    .buttonStyle(RexSecondaryButtonStyle())
                Button("重试") {
                    Task { await coordinator.load(item: coordinator.currentItem, library: coordinator.library, autoplay: true) }
                }
                .buttonStyle(RexPrimaryButtonStyle())
            }
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.82)))
        .padding(.horizontal, 24)
    }

    // MARK: - 辅助

    private func timeString(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0 else { return "0:00" }
        let total = Int(value)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%d:%02d", minutes, seconds)
    }

    private func rateLabel(_ rate: Double) -> String {
        if abs(rate - rate.rounded()) < 0.001 { return "\(Int(rate))x" }
        return String(format: "%.2gx", rate)
    }

    private func startDownload() {
        guard !isDownloading else { return }
        isDownloading = true
        let item = coordinator.currentItem
        let library = coordinator.library
        Task {
            do {
                _ = try await LibraryManager.shared.downloadToOffline(item: item, library: library)
                await MainActor.run {
                    isDownloading = false
                    store.toast("已下载到离线")
                }
            } catch {
                await MainActor.run {
                    isDownloading = false
                    store.toast("下载失败：\(error.localizedDescription)")
                }
            }
        }
    }
}

// MARK: - 播放画面

final class PlayerContainerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    let gravity: AVLayerVideoGravity
    let onLayerReady: (AVPlayerLayer) -> Void

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = gravity
        onLayerReady(view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        uiView.playerLayer.videoGravity = gravity
    }
}

// MARK: - 字幕选择

struct SubtitlePickerSheet: View {
    @ObservedObject var coordinator: PlayerCoordinator
    let onAddURL: () -> Void
    let onPickFile: () -> Void
    let onSpeech: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        coordinator.selectSubtitle(id: nil)
                        dismiss()
                    } label: {
                        HStack {
                            Text("关闭字幕").foregroundStyle(RexTheme.textPrimary)
                            Spacer()
                            if coordinator.selectedSubtitleID == nil {
                                Image(systemName: "checkmark").foregroundStyle(RexTheme.accent)
                            }
                        }
                    }

                    ForEach(coordinator.subtitles) { subtitle in
                        Button {
                            coordinator.selectSubtitle(id: subtitle.id)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(subtitle.name)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(RexTheme.textPrimary)
                                        .lineLimit(1)
                                    if let language = subtitle.language {
                                        Text(language)
                                            .font(.caption)
                                            .foregroundStyle(RexTheme.textSecondary)
                                    }
                                }
                                Spacer()
                                if coordinator.selectedSubtitleID == subtitle.id {
                                    Image(systemName: "checkmark").foregroundStyle(RexTheme.accent)
                                }
                            }
                        }
                    }
                } header: {
                    Text("同目录字幕")
                } footer: {
                    if coordinator.subtitles.isEmpty {
                        Text("当前目录没有找到外挂字幕，可从 URL、文件或语音识别添加。")
                    }
                }

                Section("添加字幕") {
                    Button {
                        onAddURL()
                    } label: {
                        Label("从 URL 加载字幕", systemImage: "link")
                    }
                    Button {
                        onPickFile()
                    } label: {
                        Label("选择字幕文件", systemImage: "doc.text")
                    }
                    Button {
                        onSpeech()
                    } label: {
                        Label("AI 语音转字幕", systemImage: "waveform")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(RexTheme.background)
            .navigationTitle("字幕")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - AI 语音字幕

struct SpeechSubtitleSheet: View {
    @ObservedObject var service: SpeechSubtitleService
    let item: MediaItem
    let library: Library
    let onApply: ([SubtitleCue], String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var locale = "zh-CN"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.headline)
                            .foregroundStyle(RexTheme.textPrimary)
                        Text("使用 iOS 语音识别从音轨生成字幕；设备支持时在本机完成识别。")
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                    }
                }

                Section("识别语言") {
                    Picker("语言", selection: $locale) {
                        ForEach(SpeechSubtitleService.supportedLocales) { option in
                            Text(option.name).tag(option.id)
                        }
                    }
                    .disabled(service.isWorking)
                }

                Section {
                    if service.isWorking {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(service.statusText.isEmpty ? "处理中…" : service.statusText)
                                .font(.footnote)
                                .foregroundStyle(RexTheme.textSecondary)
                        }
                    } else if let error = service.errorMessage {
                        RexBanner(text: error, style: .error)
                    } else if !service.cues.isEmpty {
                        Text("已生成 \(service.cues.count) 条字幕")
                            .font(.footnote)
                            .foregroundStyle(RexTheme.success)
                        Button("应用到播放器") {
                            onApply(service.cues, locale)
                        }
                        .buttonStyle(RexPrimaryButtonStyle())
                    }
                    Button("开始识别") {
                        Task {
                            await service.transcribe(item: item, library: library, localeIdentifier: locale)
                        }
                    }
                    .disabled(service.isWorking)
                } header: {
                    Text("语音转字幕")
                } footer: {
                    Text("长片识别耗时较长；未下载离线文件时会先缓存视频文件。")
                }
            }
            .scrollContentBackground(.hidden)
            .background(RexTheme.background)
            .navigationTitle("AI 字幕")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
