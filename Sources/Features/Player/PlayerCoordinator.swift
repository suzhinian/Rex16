import Foundation
import AVFoundation
import Combine
import AVKit
import MediaPlayer
import UIKit

struct LoadedSubtitle: Identifiable, Equatable {
    let id: UUID
    let name: String
    let language: String?
    let cues: [SubtitleCue]
}

struct DanmuComment: Identifiable, Equatable {
    let id: String
    let time: TimeInterval
    let text: String
    let colorHex: String
    let mode: Int
}

final class PlayerCoordinator: NSObject, ObservableObject {
    @Published var currentItem: MediaItem
    @Published var isPlaying = false
    @Published var isBuffering = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var playbackRate: Double = 1.0
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published var subtitles: [LoadedSubtitle] = []
    @Published var selectedSubtitleID: UUID?
    @Published var danmuComments: [DanmuComment] = []
    @Published var danmuLoading = false
    @Published var isPiPActive = false
    @Published var didFinish = false
    @Published var videoGravity: AVLayerVideoGravity = .resizeAspect
    @Published var sourceDescription: String?
    @Published var sourceDiagnostic: String?

    private var attempts: [(url: URL, headers: [String: String])] = []
    private var attemptIndex = 0
    private var currentHeaders: [String: String] = [:]
    private var stallToken = UUID()
    private var bufferingWatchToken = UUID()

    let player = AVPlayer()
    private(set) var library: Library
    private var queue: [MediaItem]

    weak var store: RexStore?
    var autoPlayNext = true
    var prefersAutoPiP = false

    private var currentAVItem: AVPlayerItem?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var pipController: AVPictureInPictureController?
    private weak var playerLayer: AVPlayerLayer?

    private var lastReportedTime: TimeInterval = -100
    private var lastEmbyReport: Date = .distantPast
    private var didStart = false
    private var isCleanedUp = false

    init(item: MediaItem, library: Library, queue: [MediaItem], store: RexStore? = nil) {
        self.currentItem = item
        self.library = library
        self.queue = queue
        self.store = store
        super.init()
        configureAudioSession()
        setupTimeObserver()
        setupTimeControlObserver()
        setupRemoteCommands()
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let failObserver { NotificationCenter.default.removeObserver(failObserver) }
        statusObservation?.invalidate()
        timeControlObservation?.invalidate()
        player.pause()
    }

    // MARK: - 配置

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetooth])
            try session.setActive(true)
        } catch {
            RexLog.shared.info("player audio session error: \(error.localizedDescription)")
        }
    }

    func setInitialRate(_ rate: Double) {
        playbackRate = max(0.25, min(4.0, rate))
    }

    private func setupTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self else { return }
            let seconds = time.seconds
            if seconds.isFinite { self.currentTime = seconds }
            if self.duration == 0, let itemDuration = self.currentAVItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
                self.duration = itemDuration
            }
            self.reportProgressIfNeeded(force: false)
        }
    }

    private func setupTimeControlObserver() {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isPlaying = player.timeControlStatus == .playing
                if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                    self.isBuffering = true
                    self.scheduleBufferingWatchdog()
                } else if player.timeControlStatus == .playing {
                    self.bufferingWatchToken = UUID()
                    self.isBuffering = false
                }
            }
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            self?.play()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            guard let self, self.hasNext else { return .noSuchContent }
            self.advanceToNext()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self, let positionEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.seek(to: positionEvent.positionTime)
            return .success
        }
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentItem.title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0,
            MPNowPlayingInfoPropertyMediaType: NSNumber(value: MPNowPlayingInfoMediaType.video.rawValue)
        ]
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = playbackRate
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - 加载

    func start() async {
        await load(item: currentItem, library: library, autoplay: true)
        didStart = true
    }

    func load(item: MediaItem, library: Library, autoplay: Bool) async {
        await MainActor.run {
            self.currentItem = item
            self.library = library
            self.errorMessage = nil
            self.statusMessage = "正在准备播放…"
            self.didFinish = false
            self.currentTime = 0
            self.duration = 0
            self.subtitles = []
            self.selectedSubtitleID = nil
            self.danmuComments = []
            self.lastReportedTime = -100
            self.isCleanedUp = false
            self.sourceDiagnostic = nil
            self.attemptIndex = 0
            self.attempts = []
            self.wantsToPlay = autoplay
        }

        do {
            let source = try await LibraryManager.shared.playbackSource(for: item, library: library)
            await MainActor.run {
                self.statusMessage = nil
                var list: [(url: URL, headers: [String: String])] = [(source.url, source.headers)]
                for url in source.alternateURLs { list.append((url, source.headers)) }
                if !source.headers.isEmpty {
                    for url in [source.url] + source.alternateURLs { list.append((url, [:])) }
                }
                self.attempts = list
                self.attemptIndex = 1
                self.currentHeaders = source.headers
                self.sourceDiagnostic = source.diagnostic
                self.player.automaticallyWaitsToMinimizeStalling = true
                self.configureCurrentItem(url: source.url, headers: source.headers, autoplayAfterReady: autoplay)
                self.isBuffering = !source.isLocalFile
            }

            Task { await self.loadSubtitles(for: item, library: library) }
            if store?.settings.danmuEnabled == true {
                Task { await self.loadDanmu(for: item) }
            }
            Task { await self.loadAssetDurationFallback() }
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
                self.statusMessage = nil
                self.isBuffering = false
            }
        }
    }

    private var pendingAutoplay = false
    private var wantsToPlay = false

    private func configureCurrentItem(url: URL, headers: [String: String], autoplayAfterReady: Bool) {
        let options: [String: Any]? = headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: url, options: options)
        let avItem = AVPlayerItem(asset: asset)
        // 网络缓冲与画质优化
        avItem.preferredForwardBufferDuration = 3
        avItem.preferredPeakBitRate = 0
        avItem.canUseNetworkResourcesForLiveStreamingWhilePaused = true
        player.replaceCurrentItem(with: avItem)
        currentAVItem = avItem
        sourceDescription = url.host.map { "\($0)\(url.path)" } ?? url.absoluteString
        observeCurrentItem(avItem)
        pendingAutoplay = autoplayAfterReady
        updateNowPlaying()
        scheduleStallCheck()
        scheduleBufferingWatchdog()
    }

    private func scheduleBufferingWatchdog() {
        let token = UUID()
        bufferingWatchToken = token
        let baseline = currentTime
        DispatchQueue.main.asyncAfter(deadline: .now() + 14) { [weak self] in
            guard let self, self.bufferingWatchToken == token, self.isBuffering else { return }
            if abs(self.currentTime - baseline) < 0.3 {
                if self.tryNextAlternate() { return }
                if self.errorMessage == nil {
                    self.errorMessage = "缓冲超时：14 秒内没有收到视频数据（\(self.sourceDescription ?? "未知地址")）"
                    self.isBuffering = false
                    self.statusMessage = nil
                }
            }
        }
    }

    private func scheduleStallCheck() {
        let token = UUID()
        stallToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) { [weak self] in
            guard let self, self.stallToken == token else { return }
            let status = self.currentAVItem?.status
            let notPlaying = self.player.timeControlStatus != .playing && self.currentTime < 0.3
            if status != .readyToPlay || notPlaying {
                if self.tryNextAlternate() { return }
                if self.errorMessage == nil {
                    self.errorMessage = "加载超时：服务器 16 秒内没有返回可用画面（\(self.sourceDescription ?? "未知地址")）"
                    self.isBuffering = false
                    self.statusMessage = nil
                }
            }
        }
    }

    private func tryNextAlternate() -> Bool {
        guard attemptIndex < attempts.count else { return false }
        let next = attempts[attemptIndex]
        attemptIndex += 1
        statusMessage = "主线路不可用，切换备用线路 \(attemptIndex)/\(attempts.count)…"
        errorMessage = nil
        currentHeaders = next.headers
        let shouldPlay = wantsToPlay || pendingAutoplay || isPlaying
        configureCurrentItem(url: next.url, headers: next.headers, autoplayAfterReady: shouldPlay)
        isBuffering = true
        return true
    }

    private func loadAssetDurationFallback() async {
        guard let avItem = currentAVItem else { return }
        let asset = avItem.asset
        if let loaded = try? await asset.load(.duration) {
            let seconds = loaded.seconds
            if seconds.isFinite && seconds > 0 {
                await MainActor.run {
                    if self.duration == 0 { self.duration = seconds }
                }
            }
        }
    }

    private func observeCurrentItem(_ item: AVPlayerItem) {
        statusObservation?.invalidate()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let failObserver { NotificationCenter.default.removeObserver(failObserver) }

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] avItem, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                switch avItem.status {
                case .readyToPlay:
                    let seconds = avItem.duration.seconds
                    if seconds.isFinite && seconds > 0 { self.duration = seconds }
                    self.stallToken = UUID()
                    self.isBuffering = false
                    self.errorMessage = nil
                    self.statusMessage = nil
                    if self.pendingAutoplay || self.wantsToPlay {
                        self.pendingAutoplay = false
                        self.play()
                    }
                case .failed:
                    guard self.currentAVItem === avItem else { return }
                    if self.tryNextAlternate() { return }
                    let nsError = avItem.error as NSError?
                    let base = nsError?.localizedDescription ?? "播放失败"
                    if let nsError {
                        self.errorMessage = "\(base)（\(nsError.domain) \(nsError.code)）"
                    } else {
                        self.errorMessage = base
                    }
                    self.isBuffering = false
                    self.statusMessage = nil
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.handlePlaybackEnded()
        }

        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] note in
            DispatchQueue.main.async {
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                self?.errorMessage = error?.localizedDescription ?? "播放中断"
            }
        }
    }

    // MARK: - 播放控制

    func play() {
        wantsToPlay = true
        configureAudioSession()
        if let item = currentAVItem, item.status == .failed { return }
        player.playImmediately(atRate: Float(playbackRate))
        isPlaying = true
        updateNowPlaying()
        reportProgressIfNeeded(force: true)
        if store?.settings.traktEnabled == true {
            let progress = duration > 0 ? currentTime / duration : 0
            let media = currentItem
            Task { await TraktClient.shared.scrobble(action: "start", media: media, progress: progress) }
        }
    }

    func pause() {
        wantsToPlay = false
        player.pause()
        isPlaying = false
        updateNowPlaying()
        reportProgressIfNeeded(force: true)
        if store?.settings.traktEnabled == true {
            let progress = duration > 0 ? currentTime / duration : 0
            let media = currentItem
            Task { await TraktClient.shared.scrobble(action: "pause", media: media, progress: progress) }
        }
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to time: TimeInterval) {
        let clamped = max(0, min(duration > 0 ? duration : time, time))
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
        lastReportedTime = -100
        updateNowPlaying()
    }

    func skip(by delta: TimeInterval) {
        seek(to: currentTime + delta)
    }

    func setRate(_ rate: Double) {
        playbackRate = max(0.25, min(4.0, rate))
        if isPlaying {
            player.rate = Float(playbackRate)
        }
        updateNowPlaying()
    }

    func toggleVideoGravity() {
        videoGravity = videoGravity == .resizeAspect ? .resizeAspectFill : .resizeAspect
        applyGravity()
        if videoGravity == .resizeAspectFill {
            store?.toast("画面已填充屏幕")
        } else {
            store?.toast("画面已适应屏幕")
        }
    }

    private func applyGravity() {
        if let playerLayer {
            playerLayer.videoGravity = videoGravity
        }
    }

    var hasNext: Bool {
        guard let idx = queue.firstIndex(where: { $0.id == currentItem.id }) else { return false }
        return idx + 1 < queue.count
    }

    func advanceToNext() {
        guard let idx = queue.firstIndex(where: { $0.id == currentItem.id }), idx + 1 < queue.count else { return }
        let next = queue[idx + 1]
        let currentLibrary = library
        Task {
            await self.load(item: next, library: currentLibrary, autoplay: true)
        }
    }

    private func handlePlaybackEnded() {
        didFinish = true
        isPlaying = false
        wantsToPlay = false
        store?.markWatched(itemID: currentItem.id)
        reportProgressIfNeeded(force: true)
        if store?.settings.traktEnabled == true {
            let media = currentItem
            Task { await TraktClient.shared.scrobble(action: "stop", media: media, progress: 1.0) }
        }
        if autoPlayNext && hasNext {
            advanceToNext()
        }
    }

    // MARK: - 进度上报

    private func reportProgressIfNeeded(force: Bool) {
        guard let store, duration > 0 else { return }
        guard force || abs(currentTime - lastReportedTime) >= 5 else { return }
        lastReportedTime = currentTime
        store.updateProgress(itemID: currentItem.id, position: currentTime, duration: duration)
        reportEmbyProgressIfNeeded(force: force)
    }

    private func reportEmbyProgressIfNeeded(force: Bool) {
        guard library.kind == .emby, let remoteID = currentItem.remoteID else { return }
        if !force, Date().timeIntervalSince(lastEmbyReport) < 15 { return }
        guard let credentials = KeychainStore.shared.load(LibraryCredentials.self, account: "library.\(library.credentialRef)"),
              let client = try? LibraryManager.shared.embyClient(library: library, credentials: credentials) else {
            return
        }
        lastEmbyReport = Date()
        let ticks = Int64(max(0, currentTime) * 10_000_000)
        client.reportProgress(itemID: remoteID, positionTicks: ticks, isPaused: !isPlaying)
    }

    func reportFinal() {
        reportProgressIfNeeded(force: true)
    }

    // MARK: - 字幕

    var selectedSubtitle: LoadedSubtitle? {
        guard let id = selectedSubtitleID else { return nil }
        return subtitles.first { $0.id == id }
    }

    var activeSubtitleText: String {
        guard let subtitle = selectedSubtitle else { return "" }
        return SubtitleParser.activeCue(in: subtitle.cues, at: currentTime)?.text ?? ""
    }

    func selectSubtitle(id: UUID?) {
        selectedSubtitleID = id
    }

    private func bestSubtitle(from loaded: [LoadedSubtitle]) -> LoadedSubtitle? {
        guard !loaded.isEmpty else { return nil }
        let preferred = store?.settings.preferredSubtitleLanguages ?? ["zh-Hans", "zh-Hant", "en"]
        for language in preferred {
            if let match = loaded.first(where: { $0.language == language }) {
                return match
            }
        }
        return loaded.first
    }

    private func loadSubtitles(for item: MediaItem, library: Library) async {
        guard store?.settings.subtitleEnabled != false else { return }
        let credentials = KeychainStore.shared.load(LibraryCredentials.self, account: "library.\(library.credentialRef)") ?? LibraryCredentials()
        let candidates = await LibraryManager.shared.subtitleCandidates(for: item, library: library, credentials: credentials)
        guard !candidates.isEmpty else { return }

        var loaded: [LoadedSubtitle] = []
        for candidate in candidates.prefix(8) {
            guard let data = try? await LibraryManager.shared.subtitleData(for: candidate) else { continue }
            let ext = candidate.url.pathExtension.isEmpty ? "srt" : candidate.url.pathExtension
            let cues = SubtitleParser.parse(data: data, fileExtension: ext)
            guard !cues.isEmpty else { continue }
            loaded.append(LoadedSubtitle(id: UUID(), name: candidate.name, language: candidate.languageHint, cues: cues))
        }
        await MainActor.run {
            guard self.currentItem.id == item.id else { return }
            self.subtitles.append(contentsOf: loaded)
            if self.selectedSubtitleID == nil, let best = self.bestSubtitle(from: self.subtitles) {
                self.selectedSubtitleID = best.id
            }
        }
    }

    func loadSubtitleFromURL(_ urlString: String) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            await MainActor.run { self.errorMessage = "字幕地址无效" }
            return
        }
        do {
            let data: Data
            if url.isFileURL {
                data = try Data(contentsOf: url)
            } else {
                let response = try await HTTPClient.shared.send(url: url)
                guard response.isSuccess else {
                    throw HTTPError.status(response.statusCode, response.text)
                }
                data = response.data
            }
            let ext = url.pathExtension.isEmpty ? "srt" : url.pathExtension
            let cues = SubtitleParser.parse(data: data, fileExtension: ext)
            guard !cues.isEmpty else {
                await MainActor.run { self.errorMessage = "所选字幕文件无效" }
                return
            }
            let subtitle = LoadedSubtitle(
                id: UUID(),
                name: url.lastPathComponent,
                language: LibraryManager.languageHint(for: url.lastPathComponent),
                cues: cues
            )
            await MainActor.run {
                self.subtitles.append(subtitle)
                self.selectedSubtitleID = subtitle.id
                self.errorMessage = nil
                self.store?.toast("已加载字幕：\(subtitle.name)")
            }
        } catch {
            await MainActor.run { self.errorMessage = "字幕加载失败：\(error.localizedDescription)" }
        }
    }

    func loadSubtitleFromFileURL(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let ext = url.pathExtension.isEmpty ? "srt" : url.pathExtension
            let cues = SubtitleParser.parse(data: data, fileExtension: ext)
            guard !cues.isEmpty else {
                await MainActor.run { self.errorMessage = "所选字幕文件无效" }
                return
            }
            let subtitle = LoadedSubtitle(
                id: UUID(),
                name: url.lastPathComponent,
                language: LibraryManager.languageHint(for: url.lastPathComponent),
                cues: cues
            )
            await MainActor.run {
                self.subtitles.append(subtitle)
                self.selectedSubtitleID = subtitle.id
                self.errorMessage = nil
                self.store?.toast("已加载字幕：\(subtitle.name)")
            }
        } catch {
            await MainActor.run { self.errorMessage = "字幕加载失败：\(error.localizedDescription)" }
        }
    }

    func refreshDanmu() async {
        await loadDanmu(for: currentItem)
    }

    func addGeneratedSubtitle(cues: [SubtitleCue], name: String, language: String?) {
        guard !cues.isEmpty else { return }
        let subtitle = LoadedSubtitle(id: UUID(), name: name, language: language, cues: cues)
        subtitles.append(subtitle)
        selectedSubtitleID = subtitle.id
        store?.toast("已生成 \(cues.count) 条字幕")
    }

    // MARK: - 弹幕

    private func stringValue(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let i = value as? Int { return String(i) }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    private func loadDanmu(for item: MediaItem) async {
        guard let store, let module = store.modules.first(where: { $0.enabled && $0.isDanmuModule }) else { return }
        await MainActor.run {
            self.danmuLoading = true
            self.danmuComments = []
        }
        let seriesTitle: String
        if item.kind == .episode, let seriesID = item.seriesID, let series = store.item(id: seriesID) {
            seriesTitle = series.title
        } else {
            seriesTitle = item.title
        }
        let season = item.seasonNumber ?? 1
        let episode = item.episodeNumber ?? 1
        let params: [String: Any] = [
            "server": store.settings.danmuServer,
            "title": seriesTitle,
            "seriesName": seriesTitle,
            "season": season,
            "episode": episode,
            "type": item.kind == .episode ? "tv" : "movie",
            "tmdbId": item.tmdbID ?? 0,
            "animeId": ""
        ]
        do {
            let detail = try await ModuleManager.shared.callFunction(moduleID: module.id, functionID: "getDetail", params: params)
            let episodes = (detail.value as? [[String: Any]]) ?? []
            let target = episodes.first(where: { self.stringValue($0["episodeNumber"]) == String(episode) }) ?? episodes.first
            guard let target, let commentID = stringValue(target["episodeId"]), !commentID.isEmpty else {
                await MainActor.run { self.danmuLoading = false }
                return
            }
            var commentParams = params
            commentParams["commentId"] = commentID
            let comments = try await ModuleManager.shared.callFunction(moduleID: module.id, functionID: "getComments", params: commentParams)
            let parsed = parseDanmu(comments.value)
            await MainActor.run {
                guard self.currentItem.id == item.id else { return }
                self.danmuComments = parsed
                self.danmuLoading = false
            }
        } catch {
            RexLog.shared.info("弹幕加载失败：\(error.localizedDescription)")
            await MainActor.run { self.danmuLoading = false }
        }
    }

    private func parseDanmu(_ raw: Any?) -> [DanmuComment] {
        var dictionaries: [[String: Any]] = []
        if let array = raw as? [[String: Any]] {
            dictionaries = array
        } else if let dict = raw as? [String: Any], let comments = dict["comments"] as? [[String: Any]] {
            dictionaries = comments
        }
        var result: [DanmuComment] = []
        for (index, entry) in dictionaries.prefix(1500).enumerated() {
            let text = (entry["m"] as? String) ?? (entry["text"] as? String) ?? ""
            guard !text.isEmpty else { continue }
            var time: Double = 0
            var mode = 1
            var colorHex = "#FFFFFF"
            if let p = entry["p"] as? String {
                let parts = p.split(separator: ",").map(String.init)
                if parts.count > 0, let t = Double(parts[0]) { time = t }
                if parts.count > 1, let m = Int(parts[1]) { mode = m }
                if parts.count > 2, let colorValue = Int(parts[2]) {
                    colorHex = String(format: "#%06X", colorValue & 0xFFFFFF)
                }
            } else if let t = entry["time"] as? Double {
                time = t
            }
            let cid = stringValue(entry["cid"]) ?? "danmu-\(index)"
            result.append(DanmuComment(id: cid, time: time, text: text, colorHex: colorHex, mode: mode))
        }
        return result.sorted { $0.time < $1.time }
    }

    // MARK: - 画中画

    func attach(playerLayer: AVPlayerLayer) {
        self.playerLayer = playerLayer
        playerLayer.videoGravity = videoGravity
        guard pipController == nil, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let controller = AVPictureInPictureController(playerLayer: playerLayer)
        controller?.delegate = self
        if #available(iOS 14.1, *) {
            controller?.canStartPictureInPictureAutomaticallyFromInline = prefersAutoPiP
        }
        pipController = controller
    }

    var canUsePiP: Bool {
        AVPictureInPictureController.isPictureInPictureSupported() && pipController != nil
    }

    func togglePiP() {
        guard let pipController else {
            store?.toast("当前播放器不支持画中画")
            return
        }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else {
            pipController.startPictureInPicture()
        }
    }

    // MARK: - 清理

    func cleanup() {
        guard !isCleanedUp else { return }
        isCleanedUp = true
        reportProgressIfNeeded(force: true)
        player.pause()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        if isPiPActive { pipController?.stopPictureInPicture() }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
}

extension PlayerCoordinator: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        DispatchQueue.main.async { self.isPiPActive = true }
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        DispatchQueue.main.async { self.isPiPActive = true }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        DispatchQueue.main.async { self.isPiPActive = false }
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        DispatchQueue.main.async {
            self.isPiPActive = false
            self.errorMessage = "画中画启动失败：\(error.localizedDescription)"
        }
    }
}
