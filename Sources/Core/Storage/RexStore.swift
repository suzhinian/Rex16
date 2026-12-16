import Foundation
import SwiftUI
import UIKit
import CryptoKit
import Combine

final class RexStore: ObservableObject {
    static let appVersion = "1.0.1"
    static let buildNumber = "7"

    // MARK: - 持久化状态

    @Published var settings = AppSettings()
    @Published var libraries: [Library] = []
    @Published var items: [MediaItem] = []
    @Published var playback: [PlaybackRecord] = []
    @Published var watchlist: [WatchlistEntry] = []
    @Published var environments: [EnvironmentProfile] = []
    @Published var activeEnvironmentID: String?
    @Published var homeConfigurations: [HomeConfiguration] = [HomeConfiguration.defaultHome()]
    @Published var modules: [InstalledModule] = []
    @Published var downloads: [DownloadRecord] = []
    @Published var calendarEntries: [CalendarEntry] = []
    @Published var recentSearches: [String] = []

    // MARK: - 运行时状态（不持久化）

    /// 正在全屏播放的条目
    @Published var playingItem: MediaItem?
    /// 全局 toast 提示
    @Published var toastMessage: String?
    @Published var isSyncing = false
    @Published var lastSyncError: String?
    @Published var didBootstrapModules = false

    private let saveQueue = DispatchQueue(label: "tv.rexnow.rebuild.store.save", qos: .utility)
    private var toastWorkItem: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - 启动

    init() {
        AppDatabase.prepareDirectories()
        let snapshot = AppDatabase.load()
        apply(snapshot)
        ensureDefaults()
    }

    private func apply(_ snapshot: AppDatabaseSnapshot) {
        settings = snapshot.settings
        libraries = snapshot.libraries
        items = snapshot.items
        playback = snapshot.playback
        watchlist = snapshot.watchlist
        environments = snapshot.environments
        activeEnvironmentID = snapshot.activeEnvironmentID
        homeConfigurations = snapshot.homeConfigurations.isEmpty ? [HomeConfiguration.defaultHome()] : snapshot.homeConfigurations
        modules = snapshot.modules
        downloads = snapshot.downloads
        calendarEntries = snapshot.calendarEntries
        recentSearches = snapshot.recentSearches
    }

    private func ensureDefaults() {
        if homeConfigurations.isEmpty {
            homeConfigurations = [.defaultHome()]
        }
        if environments.isEmpty {
            let env = EnvironmentProfile(
                id: "env.default",
                name: "我的环境",
                libraryIDs: [],
                homeID: homeConfigurations.first?.id
            )
            environments = [env]
            activeEnvironmentID = env.id
        }
        if activeEnvironmentID == nil || !environments.contains(where: { $0.id == activeEnvironmentID }) {
            activeEnvironmentID = environments.first?.id
        }
        persist()
    }

    private func makeSnapshot() -> AppDatabaseSnapshot {
        var s = AppDatabaseSnapshot()
        s.libraries = libraries
        s.items = items
        s.playback = playback
        s.watchlist = watchlist
        s.environments = environments
        s.activeEnvironmentID = activeEnvironmentID
        s.homeConfigurations = homeConfigurations
        s.modules = modules
        s.settings = settings
        s.downloads = downloads
        s.calendarEntries = calendarEntries
        s.recentSearches = recentSearches
        return s
    }

    func persist() {
        let snapshot = makeSnapshot()
        saveQueue.async {
            AppDatabase.save(snapshot)
        }
    }

    // MARK: - 提示

    func toast(_ message: String) {
        toastMessage = message
        toastWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.toastMessage = nil
            }
        }
        toastWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }

    // MARK: - 设置

    func updateSettings(_ body: (inout AppSettings) -> Void) {
        var copy = settings
        body(&copy)
        settings = copy
        persist()
    }

    // MARK: - 资源库

    func library(id: String?) -> Library? {
        guard let id else { return nil }
        return libraries.first { $0.id == id }
    }

    func addLibrary(_ library: Library, credentials: LibraryCredentials) {
        var lib = library
        if lib.id.isEmpty { lib.id = UUID().uuidString }
        if lib.credentialRef.isEmpty { lib.credentialRef = UUID().uuidString }
        KeychainStore.shared.save(credentials, account: "library.\(lib.credentialRef)")
        if let idx = libraries.firstIndex(where: { $0.id == lib.id }) {
            libraries[idx] = lib
        } else {
            libraries.append(lib)
        }
        persist()
    }

    func updateLibrary(_ library: Library) {
        guard let idx = libraries.firstIndex(where: { $0.id == library.id }) else { return }
        libraries[idx] = library
        persist()
    }

    func deleteLibrary(id: String) {
        guard let idx = libraries.firstIndex(where: { $0.id == id }) else { return }
        let lib = libraries[idx]
        KeychainStore.shared.remove(account: "library.\(lib.credentialRef)")
        libraries.remove(at: idx)
        let removedIDs = Set(items.filter { $0.libraryID == id }.map(\.id))
        items.removeAll { $0.libraryID == id }
        playback.removeAll { removedIDs.contains($0.itemID) || $0.itemID.hasPrefix("\(id):") }
        watchlist.removeAll { $0.sourceLibraryID == id }
        for i in environments.indices {
            environments[i].libraryIDs.removeAll { $0 == id }
        }
        persist()
    }

    func credentials(for library: Library) -> LibraryCredentials {
        if let stored = KeychainStore.shared.load(LibraryCredentials.self, account: "library.\(library.credentialRef)") {
            return stored
        }
        return LibraryCredentials(username: library.username)
    }

    func saveCredentials(_ credentials: LibraryCredentials, for library: Library) {
        var lib = library
        if lib.credentialRef.isEmpty {
            lib.credentialRef = UUID().uuidString
            updateLibrary(lib)
        }
        KeychainStore.shared.save(credentials, account: "library.\(lib.credentialRef)")
        if let idx = libraries.firstIndex(where: { $0.id == lib.id }), libraries[idx].username != credentials.username {
            libraries[idx].username = credentials.username
            persist()
        }
    }

    // MARK: - 媒体条目

    func item(id: String?) -> MediaItem? {
        guard let id else { return nil }
        return items.first { $0.id == id }
    }

    func upsert(items newItems: [MediaItem]) {
        guard !newItems.isEmpty else { return }
        var indexByID: [String: Int] = [:]
        for (idx, item) in items.enumerated() { indexByID[item.id] = idx }
        for var item in newItems {
            if let idx = indexByID[item.id] {
                item.addedAt = items[idx].addedAt
                items[idx] = item
            } else {
                indexByID[item.id] = items.count
                items.append(item)
            }
        }
        recomputeLibraryCounts()
        persist()
    }

    /// 资源库重新扫描后替换该库的全部索引。
    func replaceItems(libraryID: String, with newItems: [MediaItem]) {
        items.removeAll { $0.libraryID == libraryID }
        items.append(contentsOf: newItems)
        recomputeLibraryCounts()
        persist()
    }

    private func recomputeLibraryCounts() {
        var counts: [String: Int] = [:]
        for item in items where !item.isFolder && item.kind != .episode {
            counts[item.libraryID, default: 0] += 1
        }
        for idx in libraries.indices {
            libraries[idx].itemCount = counts[libraries[idx].id, default: 0]
        }
    }

    func items(inLibrary libraryID: String) -> [MediaItem] {
        items.filter { $0.libraryID == libraryID }
    }

    func children(of parentID: String?, libraryID: String) -> [MediaItem] {
        let filtered = items.filter { item in
            guard item.libraryID == libraryID else { return false }
            if item.kind == .episode { return false }
            if let parentID {
                return item.parentID == parentID
            }
            return item.parentID == nil || item.parentID == libraryID
        }
        return filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func episodes(seriesID: String) -> [MediaItem] {
        items
            .filter { $0.seriesID == seriesID && $0.kind == .episode }
            .sorted { a, b in
                let sa = a.seasonNumber ?? 0
                let sb = b.seasonNumber ?? 0
                if sa != sb { return sa < sb }
                return (a.episodeNumber ?? 0) < (b.episodeNumber ?? 0)
            }
    }

    func seasons(seriesID: String) -> [Int] {
        Array(Set(episodes(seriesID: seriesID).compactMap { $0.seasonNumber })).sorted()
    }

    static func normalizedSearchText(_ text: String) -> String {
        let lowered = text.lowercased()
        let filtered = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(filtered))
    }

    func searchIndex(query: String, libraryIDs: Set<String>? = nil) -> [MediaItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        let normalizedQuery = RexStore.normalizedSearchText(q)
        let rawMatches = items.filter { item in
            if item.kind == .episode || item.isFolder { return false }
            if let libraryIDs, !libraryIDs.contains(item.libraryID) { return false }
            return item.title.lowercased().contains(q)
                || (item.originalTitle?.lowercased().contains(q) ?? false)
                || item.genres.contains { $0.lowercased().contains(q) }
                || item.people.contains { $0.name.lowercased().contains(q) }
        }
        if !normalizedQuery.isEmpty {
            let fuzzy = items.filter { item in
                if item.kind == .episode || item.isFolder || rawMatches.contains(where: { $0.id == item.id }) { return false }
                if let libraryIDs, !libraryIDs.contains(item.libraryID) { return false }
                let titleNorm = RexStore.normalizedSearchText(item.title)
                let originalNorm = item.originalTitle.map { RexStore.normalizedSearchText($0) } ?? ""
                return titleNorm.contains(normalizedQuery) || normalizedQuery.contains(titleNorm) && titleNorm.count >= 2
                    || (!originalNorm.isEmpty && (originalNorm.contains(normalizedQuery) || normalizedQuery.contains(originalNorm)))
            }
            return rawMatches + fuzzy
        }
        return rawMatches
    }

    // MARK: - 播放进度

    func playbackRecord(for itemID: String) -> PlaybackRecord? {
        playback.first { $0.itemID == itemID }
    }

    func updateProgress(itemID: String, position: TimeInterval, duration: TimeInterval) {
        guard duration > 0 else { return }
        let watched = position / duration >= 0.97
        let record = PlaybackRecord(
            itemID: itemID,
            position: watched ? duration : max(0, position),
            duration: duration,
            watched: watched,
            updatedAt: Date(),
            deviceID: UIDevice.current.identifierForVendor?.uuidString ?? "unknown"
        )
        if let idx = playback.firstIndex(where: { $0.itemID == itemID }) {
            playback[idx] = record
        } else {
            playback.append(record)
        }
        persist()
    }

    func markWatched(itemID: String) {
        guard let item = item(id: itemID) else { return }
        let duration = item.duration ?? playbackRecord(for: itemID)?.duration ?? 1
        updateProgress(itemID: itemID, position: duration, duration: duration)
    }

    func clearPlayback(itemID: String) {
        playback.removeAll { $0.itemID == itemID }
        persist()
    }

    func continueWatching(limit: Int = 12) -> [(item: MediaItem, record: PlaybackRecord)] {
        let records = playback
            .filter { $0.isInProgress }
            .sorted { $0.updatedAt > $1.updatedAt }
        var result: [(item: MediaItem, record: PlaybackRecord)] = []
        let allowed = Set(librariesInActiveEnvironment().map(\.id))
        for record in records {
            if let item = item(id: record.itemID), allowed.contains(item.libraryID) {
                result.append((item: item, record: record))
                if result.count >= limit { break }
            }
        }
        return result
    }

    func recentlyAdded(limit: Int = 16) -> [MediaItem] {
        let allowed = Set(librariesInActiveEnvironment().map(\.id))
        return items
            .filter { allowed.contains($0.libraryID) && $0.kind != .episode && !$0.isFolder && $0.kind != .folder }
            .sorted { $0.addedAt > $1.addedAt }
            .prefix(limit)
            .map { $0 }
    }

    // MARK: - 待看

    func isInWatchlist(_ itemID: String) -> Bool {
        watchlist.contains { $0.media.id == itemID }
    }

    func addToWatchlist(_ item: MediaItem, sourceLibraryID: String? = nil) {
        guard !isInWatchlist(item.id) else { return }
        watchlist.insert(WatchlistEntry(media: item, sourceLibraryID: sourceLibraryID ?? (item.libraryID.isEmpty ? nil : item.libraryID)), at: 0)
        persist()
    }

    func removeFromWatchlist(itemID: String) {
        watchlist.removeAll { $0.media.id == itemID }
        persist()
    }

    func toggleWatchlist(_ item: MediaItem) {
        if isInWatchlist(item.id) {
            removeFromWatchlist(itemID: item.id)
            toast("已从待看移除")
        } else {
            addToWatchlist(item)
            toast("已添加到待看")
        }
    }

    // MARK: - 环境

    var activeEnvironment: EnvironmentProfile? {
        if let id = activeEnvironmentID, let env = environments.first(where: { $0.id == id }) {
            return env
        }
        return environments.first
    }

    func librariesInActiveEnvironment() -> [Library] {
        let enabled = libraries.filter { $0.isEnabled }
        guard let env = activeEnvironment, !env.libraryIDs.isEmpty else { return enabled }
        let allowed = Set(env.libraryIDs)
        return enabled.filter { allowed.contains($0.id) }
    }

    @discardableResult
    func addEnvironment(name: String, libraryIDs: [String] = [], homeID: String? = nil) -> EnvironmentProfile {
        let env = EnvironmentProfile(name: name, libraryIDs: libraryIDs, homeID: homeID ?? activeHome.id)
        environments.append(env)
        persist()
        return env
    }

    func updateEnvironment(_ env: EnvironmentProfile) {
        guard let idx = environments.firstIndex(where: { $0.id == env.id }) else { return }
        environments[idx] = env
        persist()
    }

    func deleteEnvironment(id: String) {
        guard environments.count > 1 else { return }
        environments.removeAll { $0.id == id }
        KeychainStore.shared.remove(account: "env.pin.\(id)")
        if activeEnvironmentID == id {
            activeEnvironmentID = environments.first?.id
        }
        persist()
    }

    func setActiveEnvironment(id: String) {
        guard environments.contains(where: { $0.id == id }) else { return }
        activeEnvironmentID = id
        persist()
    }

    // MARK: - 环境 PIN

    private struct PINRecord: Codable {
        let salt: String
        let hash: String
    }

    private func pinRecord(for environmentID: String) -> PINRecord? {
        KeychainStore.shared.load(PINRecord.self, account: "env.pin.\(environmentID)")
    }

    func hasPIN(for environmentID: String) -> Bool {
        pinRecord(for: environmentID) != nil
    }

    func setPIN(_ pin: String, for environmentID: String) {
        let salt = UUID().uuidString
        let hash = RexStore.hash(pin: pin, salt: salt)
        let record = PINRecord(salt: salt, hash: hash)
        KeychainStore.shared.save(record, account: "env.pin.\(environmentID)")
    }

    func removePIN(for environmentID: String) {
        KeychainStore.shared.remove(account: "env.pin.\(environmentID)")
    }

    func verifyPIN(_ pin: String, for environmentID: String) -> Bool {
        guard let record = pinRecord(for: environmentID) else { return true }
        return RexStore.hash(pin: pin, salt: record.salt) == record.hash
    }

    private static func hash(pin: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + pin).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 首页配置

    func homeConfig(id: String?) -> HomeConfiguration? {
        guard let id else { return nil }
        return homeConfigurations.first { $0.id == id }
    }

    var activeHome: HomeConfiguration {
        if let id = activeEnvironment?.homeID, let config = homeConfig(id: id) {
            return config
        }
        if let first = homeConfigurations.first {
            return first
        }
        return HomeConfiguration.defaultHome()
    }

    var activeHomeWidgets: [HomeWidget] {
        activeHome.widgets.filter { $0.isEnabled }
    }

    func updateHome(_ config: HomeConfiguration) {
        var copy = config
        copy.updatedAt = Date()
        if let idx = homeConfigurations.firstIndex(where: { $0.id == copy.id }) {
            homeConfigurations[idx] = copy
        } else {
            homeConfigurations.append(copy)
        }
        persist()
    }

    @discardableResult
    func createHome(name: String) -> HomeConfiguration {
        let config = HomeConfiguration(name: name, widgets: [
            HomeWidget(kind: .continueWatching),
            HomeWidget(kind: .recentlyAdded)
        ])
        homeConfigurations.append(config)
        persist()
        return config
    }

    func deleteHome(id: String) {
        guard homeConfigurations.count > 1, !(homeConfigurations.first { $0.id == id }?.isBuiltIn ?? false) else { return }
        homeConfigurations.removeAll { $0.id == id }
        for idx in environments.indices where environments[idx].homeID == id {
            environments[idx].homeID = homeConfigurations.first?.id
        }
        persist()
    }

    // MARK: - 模块

    func module(id: String?) -> InstalledModule? {
        guard let id else { return nil }
        return modules.first { $0.id == id }
    }

    func upsertModule(_ module: InstalledModule) {
        if let idx = modules.firstIndex(where: { $0.id == module.id }) {
            var copy = module
            copy.installedAt = modules[idx].installedAt
            modules[idx] = copy
        } else {
            modules.append(module)
        }
        persist()
    }

    func removeModule(id: String) {
        modules.removeAll { $0.id == id }
        for homeIdx in homeConfigurations.indices {
            homeConfigurations[homeIdx].widgets.removeAll { $0.moduleID == id }
        }
        persist()
    }

    /// 首次安装官方模块后，为首页自动加入可直接出内容的模块横排。
    func seedOfficialHomeWidgetsIfNeeded() {
        let key = "rex.home.seeded.official.v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let hasTMDB = modules.contains { $0.id == "rex.tmdb" && $0.enabled }
        let hasBangumi = modules.contains { $0.id == "rex.bangumi" && $0.enabled }
        guard hasTMDB || hasBangumi else { return }

        var seeded: [HomeWidget] = []
        if hasTMDB {
            seeded.append(HomeWidget(kind: .scriptFunction, title: "热门电影", moduleID: "rex.tmdb", functionID: "trendingMovies"))
            seeded.append(HomeWidget(kind: .scriptFunction, title: "最新电影", moduleID: "rex.tmdb", functionID: "latestMovies"))
        }
        if hasBangumi {
            seeded.append(HomeWidget(kind: .scriptFunction, title: "每日播出", moduleID: "rex.bangumi", functionID: "dailySchedule", params: ["day": "today"]))
            seeded.append(HomeWidget(kind: .scriptFunction, title: "近期注目", moduleID: "rex.bangumi", functionID: "trending"))
            seeded.append(HomeWidget(kind: .scriptFunction, title: "排行榜", moduleID: "rex.bangumi", functionID: "ranking"))
        }
        seeded.append(HomeWidget(kind: .aiSearch, title: "AI 发现"))

        var config: HomeConfiguration
        if let id = activeEnvironment?.homeID, let existing = homeConfig(id: id) {
            config = existing
        } else if let first = homeConfigurations.first {
            config = first
        } else {
            config = HomeConfiguration.defaultHome()
        }
        if !config.widgets.contains(where: { $0.kind == .scriptFunction }) {
            let index = min(2, config.widgets.count)
            config.widgets.insert(contentsOf: seeded, at: index)
            updateHome(config)
            toast("已为首页加入官方模块内容")
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    func moduleFunctionTitle(moduleID: String?, functionID: String?) -> String? {
        guard let module = module(id: moduleID) else { return nil }
        guard let functions = module.metadata?.modules else { return module.title }
        if let f = functions.first(where: { $0.id == functionID || $0.functionName == functionID }) {
            return f.title ?? f.functionName
        }
        return module.title
    }

    // MARK: - 日历 / 搜索 / 下载

    func replaceCalendarEntries(_ entries: [CalendarEntry]) {
        calendarEntries = entries
        persist()
    }

    func addRecentSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentSearches.removeAll { $0 == trimmed }
        recentSearches.insert(trimmed, at: 0)
        if recentSearches.count > 12 { recentSearches = Array(recentSearches.prefix(12)) }
        persist()
    }

    func clearRecentSearches() {
        recentSearches = []
        persist()
    }

    func upsertDownload(_ record: DownloadRecord) {
        if let idx = downloads.firstIndex(where: { $0.id == record.id }) {
            downloads[idx] = record
        } else {
            downloads.append(record)
        }
        persist()
    }

    func removeDownload(id: String) {
        if let record = downloads.first(where: { $0.id == id }) {
            let url = AppDatabase.offlineDirectory.appendingPathComponent(record.localFileName)
            try? FileManager.default.removeItem(at: url)
        }
        downloads.removeAll { $0.id == id }
        persist()
    }

    // MARK: - 美术图

    func posterURL(for item: MediaItem) -> URL? {
        if let remote = item.remotePosterURL, let url = URL(string: remote) { return url }
        if let path = item.posterPath, !path.isEmpty {
            if path.hasPrefix("http") { return URL(string: path) }
            return URL(string: "https://image.tmdb.org/t/p/w500\(path)")
        }
        return nil
    }

    func backdropURL(for item: MediaItem) -> URL? {
        if let remote = item.remoteBackdropURL, let url = URL(string: remote) { return url }
        if let path = item.backdropPath, !path.isEmpty {
            if path.hasPrefix("http") { return URL(string: path) }
            return URL(string: "https://image.tmdb.org/t/p/w780\(path)")
        }
        return nil
    }

    func personImageURL(path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http") { return URL(string: path) }
        return URL(string: "https://image.tmdb.org/t/p/w185\(path)")
    }

    // MARK: - iCloud 快照

    func exportSnapshotData() -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(makeSnapshot())
    }

    func importSnapshotData(_ data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(AppDatabaseSnapshot.self, from: data)
        apply(snapshot)
        ensureDefaults()
        persist()
    }

    // MARK: - 备份恢复

    func exportBackup(includeCredentials: Bool = false) -> BackupManifest {
        var manifest = BackupManifest()
        manifest.environments = environments
        manifest.libraries = libraries
        manifest.homeConfigurations = homeConfigurations
        manifest.settings = settings
        manifest.watchlist = watchlist
        manifest.playback = playback
        manifest.moduleIDs = modules.map(\.id)
        manifest.containsCredentials = includeCredentials
        return manifest
    }

    func restoreBackup(_ manifest: BackupManifest, merge: Bool = false) {
        if !merge {
            environments = manifest.environments.isEmpty ? environments : manifest.environments
            homeConfigurations = manifest.homeConfigurations.isEmpty ? homeConfigurations : manifest.homeConfigurations
            watchlist = manifest.watchlist
            playback = manifest.playback
            if let s = manifest.settings { settings = s }
        } else {
            for env in manifest.environments where !environments.contains(where: { $0.id == env.id }) {
                environments.append(env)
            }
            for home in manifest.homeConfigurations where !homeConfigurations.contains(where: { $0.id == home.id }) {
                homeConfigurations.append(home)
            }
            for entry in manifest.watchlist where !watchlist.contains(where: { $0.id == entry.id }) {
                watchlist.append(entry)
            }
            for record in manifest.playback {
                if let idx = playback.firstIndex(where: { $0.itemID == record.itemID }) {
                    if record.updatedAt > playback[idx].updatedAt { playback[idx] = record }
                } else {
                    playback.append(record)
                }
            }
        }
        ensureDefaults()
        persist()
    }

    func resetAllData() {
        libraries = []
        items = []
        playback = []
        watchlist = []
        environments = []
        homeConfigurations = [.defaultHome()]
        modules = []
        downloads = []
        calendarEntries = []
        recentSearches = []
        settings = AppSettings()
        activeEnvironmentID = nil
        KeychainStore.shared.removeAll()
        AppDatabase.wipeLocalState()
        ensureDefaults()
    }
}
