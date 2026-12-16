import Foundation

struct AppDatabaseSnapshot: Codable {
    var schemaVersion: Int = 1
    var libraries: [Library] = []
    var items: [MediaItem] = []
    var playback: [PlaybackRecord] = []
    var watchlist: [WatchlistEntry] = []
    var environments: [EnvironmentProfile] = []
    var activeEnvironmentID: String?
    var homeConfigurations: [HomeConfiguration] = [HomeConfiguration.defaultHome()]
    var modules: [InstalledModule] = []
    var settings: AppSettings = AppSettings()
    var downloads: [DownloadRecord] = []
    var calendarEntries: [CalendarEntry] = []
    var recentSearches: [String] = []
}

enum AppDatabase {
    static let appFolderName = "Rex"

    static var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(appFolderName, isDirectory: true)
    }

    static var stateURL: URL {
        rootDirectory.appendingPathComponent("state.json")
    }

    static var modulesDirectory: URL {
        rootDirectory.appendingPathComponent("Modules", isDirectory: true)
    }

    static var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(appFolderName, isDirectory: true)
    }

    static var offlineDirectory: URL {
        rootDirectory.appendingPathComponent("Offline", isDirectory: true)
    }

    static var backupDirectory: URL {
        rootDirectory.appendingPathComponent("Backups", isDirectory: true)
    }

    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static func prepareDirectories() {
        let fm = FileManager.default
        for url in [rootDirectory, modulesDirectory, cacheDirectory, offlineDirectory, backupDirectory] {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        }
    }

    static func load() -> AppDatabaseSnapshot {
        prepareDirectories()
        guard let data = try? Data(contentsOf: stateURL) else {
            return AppDatabaseSnapshot()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(AppDatabaseSnapshot.self, from: data)
        } catch {
            // 损坏的状态文件留档后回退到空库，避免 App 无法启动。
            let broken = rootDirectory.appendingPathComponent("state.broken.\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: stateURL, to: broken)
            return AppDatabaseSnapshot()
        }
    }

    static func save(_ snapshot: AppDatabaseSnapshot) {
        prepareDirectories()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(snapshot)
            try data.write(to: stateURL, options: [.atomic])
        } catch {
            NSLog("[Rex] state save failed: \(error)")
        }
    }

    static func wipeLocalState() {
        try? FileManager.default.removeItem(at: stateURL)
    }

    static func cacheSize() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    static func clearCache() {
        let fm = FileManager.default
        if let contents = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for url in contents { try? fm.removeItem(at: url) }
        }
    }
}
