import Foundation

// MARK: - 来源类型

enum SourceKind: String, Codable, CaseIterable, Identifiable {
    case local
    case webdav
    case emby
    case smb
    case pan115
    case guangya
    case drivemby

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .local: return "本地文件夹"
        case .webdav: return "WebDAV"
        case .emby: return "Emby"
        case .smb: return "SMB"
        case .pan115: return "115 云盘"
        case .guangya: return "光鸭云盘"
        case .drivemby: return "Drivemby"
        }
    }

    var detail: String {
        switch self {
        case .local: return "浏览本机「文件」App 中的视频文件夹"
        case .webdav: return "连接 NAS 或网盘提供的 WebDAV 服务"
        case .emby: return "使用 Emby 媒体服务器及其元数据"
        case .smb: return "连接局域网 SMB / Samba 共享"
        case .pan115: return "登录 115 账号，浏览云盘视频"
        case .guangya: return "登录光鸭云盘，浏览云端视频"
        case .drivemby: return "使用 Drivemby 生成的海报墙媒体库"
        }
    }

    var symbolName: String {
        switch self {
        case .local: return "folder"
        case .webdav: return "externaldrive.connected.to.line.below"
        case .emby: return "server.rack"
        case .smb: return "network"
        case .pan115: return "cloud"
        case .guangya: return "cloud.fill"
        case .drivemby: return "rectangle.stack.fill"
        }
    }

    var isCloudDrive: Bool {
        self == .pan115 || self == .guangya || self == .drivemby
    }
}

enum LibraryStatus: String, Codable {
    case idle
    case scanning
    case ready
    case failed
    case needsAuth

    var label: String {
        switch self {
        case .idle: return "未扫描"
        case .scanning: return "扫描中"
        case .ready: return "已就绪"
        case .failed: return "出错"
        case .needsAuth: return "需要登录"
        }
    }
}

struct Library: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var kind: SourceKind
    var serverURL: String = ""
    var rootPath: String = "/"
    var shareName: String = ""
    var username: String = ""
    var isEnabled: Bool = true
    var iCloudSyncEnabled: Bool = true
    var traktReportEnabled: Bool = false
    var createdAt: Date = Date()
    var lastScanAt: Date?
    var itemCount: Int = 0
    var status: LibraryStatus = .idle
    var lastError: String?
    /// Keychain 中的凭据键（不存明文）
    var credentialRef: String = UUID().uuidString

    var addressLabel: String {
        switch kind {
        case .local: return "本机 · " + (rootPath.isEmpty ? "/" : rootPath)
        case .smb:
            let server = serverURL.replacingOccurrences(of: "smb://", with: "")
            return "\(server)/\(shareName)\(rootPath)"
        default:
            return serverURL.isEmpty ? kind.displayName : serverURL
        }
    }
}

struct LibraryCredentials: Codable, Equatable {
    var username: String = ""
    var password: String = ""
    var token: String = ""
    var userID: String = ""
    var clientID: String = ""
    var clientSecret: String = ""
    var refreshToken: String = ""
    var expiresAt: Date?
}

// MARK: - 媒体

enum MediaKind: String, Codable, Hashable {
    case movie
    case series
    case episode
    case anime
    case folder
    case unknown

    var label: String {
        switch self {
        case .movie: return "电影"
        case .series: return "剧集"
        case .episode: return "单集"
        case .anime: return "动漫"
        case .folder: return "文件夹"
        case .unknown: return "视频"
        }
    }
}

struct Person: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var role: String?
    var character: String?
    var profilePath: String?
}

struct MediaItem: Identifiable, Codable, Hashable {
    var id: String
    var libraryID: String
    var kind: MediaKind = .movie
    var title: String
    var originalTitle: String?
    var overview: String?
    /// TMDB 相对路径（/xxx.jpg），没有则为 nil
    var posterPath: String?
    var backdropPath: String?
    /// 完整的远程美术图地址（Emby 等）
    var remotePosterURL: String?
    var remoteBackdropURL: String?
    var rating: Double?
    var year: Int?
    var genres: [String] = []
    var duration: TimeInterval?
    var tmdbID: Int?
    var runtimeMinutes: Int?
    /// 本地相对路径 / WebDAV 路径 / Emby ItemId / 网盘 fileId
    var remotePath: String?
    var remoteID: String?
    /// Emby MediaSourceId（HLS 转码/直连时需要）
    var remoteMediaID: String? = nil
    var streamURL: String?
    var isFolder: Bool = false
    var seasonNumber: Int?
    var episodeNumber: Int?
    /// 单集所属剧集 id
    var seriesID: String?
    var parentID: String?
    var people: [Person] = []
    var addedAt: Date = Date()
    var updatedAt: Date = Date()
    var metadataSource: String?
    var airDate: Date?
    var fileExtension: String?
    var resolutionLabel: String?
    var hdrLabel: String?

    var displayYear: String {
        if let year { return String(year) }
        return ""
    }

    var isPlayable: Bool {
        !isFolder && kind != .series && kind != .folder
    }

    var progressKey: String { id }
}

// MARK: - 播放与观看数据

struct PlaybackRecord: Identifiable, Codable, Hashable {
    var itemID: String
    var position: TimeInterval
    var duration: TimeInterval
    var watched: Bool
    var updatedAt: Date = Date()
    var deviceID: String = ""

    var id: String { itemID }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return max(0, min(1, position / duration))
    }

    var isInProgress: Bool {
        !watched && progress > 0.01 && progress < 0.97
    }
}

struct WatchlistEntry: Identifiable, Codable, Hashable {
    var media: MediaItem
    var addedAt: Date = Date()
    var sourceLibraryID: String?

    var id: String { media.id }
}

struct CalendarEntry: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var seriesID: String
    var seriesTitle: String
    var seasonNumber: Int?
    var episodeNumber: Int?
    var episodeTitle: String?
    var airDate: Date
    var posterPath: String?
    var remotePosterURL: String?
    var isWatched: Bool = false
}

// MARK: - 环境（多观影环境 / 带锁）

enum LockType: String, Codable, CaseIterable, Identifiable {
    case none
    case pin
    case faceID

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "不锁定"
        case .pin: return "PIN 码"
        case .faceID: return "Face ID / 触控 ID"
        }
    }
}

struct EnvironmentProfile: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var libraryIDs: [String] = []
    var homeID: String?
    var accentHex: String = "#F2C14E"
    var lockType: LockType = .none
    var isHidden: Bool = false
    var createdAt: Date = Date()

    var isLocked: Bool { lockType != .none }
}

// MARK: - 首页

enum HomeWidgetKind: String, Codable, CaseIterable, Identifiable {
    case continueWatching
    case recentlyAdded
    case watchlist
    case libraryShelf
    case scriptFunction
    case calendar
    case aiSearch

    var id: String { rawValue }

    var label: String {
        switch self {
        case .continueWatching: return "继续观看"
        case .recentlyAdded: return "最近添加"
        case .watchlist: return "待看"
        case .libraryShelf: return "资源库横排"
        case .scriptFunction: return "模块内容"
        case .calendar: return "播出日历"
        case .aiSearch: return "AI 发现"
        }
    }

    var symbolName: String {
        switch self {
        case .continueWatching: return "play.circle"
        case .recentlyAdded: return "clock.arrow.circlepath"
        case .watchlist: return "bookmark"
        case .libraryShelf: return "rectangle.stack"
        case .scriptFunction: return "puzzlepiece.extension"
        case .calendar: return "calendar"
        case .aiSearch: return "sparkles"
        }
    }
}

struct HomeWidget: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var kind: HomeWidgetKind
    var title: String = ""
    var libraryID: String?
    var moduleID: String?
    var functionID: String?
    var params: [String: String] = [:]
    var isEnabled: Bool = true

    func resolvedTitle(store: RexStore) -> String {
        if !title.isEmpty { return title }
        switch kind {
        case .continueWatching: return "继续观看"
        case .recentlyAdded: return "最近添加"
        case .watchlist: return "待看"
        case .libraryShelf:
            return store.library(id: libraryID)?.name ?? "资源库"
        case .scriptFunction:
            return store.moduleFunctionTitle(moduleID: moduleID, functionID: functionID) ?? "模块内容"
        case .calendar: return "播出日历"
        case .aiSearch: return "AI 发现"
        }
    }
}

struct HomeConfiguration: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var widgets: [HomeWidget] = []
    var isBuiltIn: Bool = false
    var updatedAt: Date = Date()
    var sharedBy: String?
    var requiresPassword: Bool = false

    static func defaultHome() -> HomeConfiguration {
        HomeConfiguration(
            id: "builtin.default",
            name: "默认首页",
            widgets: [
                HomeWidget(kind: .continueWatching),
                HomeWidget(kind: .recentlyAdded),
                HomeWidget(kind: .watchlist),
                HomeWidget(kind: .calendar)
            ],
            isBuiltIn: true
        )
    }
}

// MARK: - 模块

struct ModuleOption: Codable, Hashable {
    var title: String = ""
    var value: String = ""
    var description: String?
}

struct ModuleParam: Codable, Hashable {
    var name: String
    var title: String?
    var type: String?
    var value: String?
    var description: String?
    var enumOptions: [ModuleOption]?
    var placeholders: [ModuleOption]?
}

struct ModuleFunction: Codable, Hashable {
    var id: String
    var title: String?
    var functionName: String
    var type: String?
    var cacheDuration: Double?
    var params: [ModuleParam]?
}

struct ModuleSearchDefinition: Codable, Hashable {
    var title: String?
    var functionName: String
    var params: [ModuleParam]?
}

struct ModuleMetadata: Codable, Hashable {
    var id: String
    var title: String
    var version: String?
    var requiredVersion: String?
    var description: String?
    var author: String?
    var site: String?
    var iconurl: String?
    var i18n: [String: [String: String]]?
    var globalParams: [ModuleParam]?
    var modules: [ModuleFunction]?
    var search: ModuleSearchDefinition?
}

struct InstalledModule: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var version: String?
    var sourceURL: String?
    var scriptFileName: String
    var enabled: Bool = true
    var metadata: ModuleMetadata?
    var installedAt: Date = Date()
    var updatedAt: Date = Date()
    var isOfficial: Bool = false
    var lastError: String?

    var functions: [ModuleFunction] { metadata?.modules ?? [] }
    var isDanmuModule: Bool {
        (metadata?.modules ?? []).contains { $0.type == "danmu" }
    }
}

// MARK: - 离线下载

enum DownloadState: String, Codable {
    case queued
    case downloading
    case completed
    case failed
    case cancelled

    var label: String {
        switch self {
        case .queued: return "等待中"
        case .downloading: return "下载中"
        case .completed: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }
}

struct DownloadRecord: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var itemID: String
    var libraryID: String
    var title: String
    var localFileName: String
    var progress: Double = 0
    var totalBytes: Int64 = 0
    var state: DownloadState = .queued
    var createdAt: Date = Date()
    var errorMessage: String?
}

// MARK: - 设置

enum PlaybackEngine: String, Codable, CaseIterable, Identifiable {
    case auto
    case avPlayer
    case ffmpeg

    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "自动（推荐）"
        case .avPlayer: return "系统 AVPlayer"
        case .ffmpeg: return "FFmpeg 内核"
        }
    }
}

struct AppSettings: Codable, Equatable {
    // 播放
    var playbackEngine: PlaybackEngine = .auto
    var defaultSpeed: Double = 1.0
    var autoPlayNext: Bool = true
    var autoPiP: Bool = false
    var rememberSpeedPerVideo: Bool = false
    var preferHiFiAudioEngine: Bool = false
    var hdrEnhancement: Bool = false
    var dolbyVisionToneMap: Bool = true
    var dv7ToDV81: Bool = false
    var sdrToHDR: Bool = false

    // 弹幕
    var danmuEnabled: Bool = false
    var danmuOpacity: Double = 0.9
    var danmuFontSize: Double = 16
    var danmuServer: String = ""

    // 字幕
    var subtitleEnabled: Bool = true
    var subtitleFontSize: Double = 22
    var subtitleTextColorHex: String = "#FFFFFF"
    var subtitleBackgroundOpacity: Double = 0.35
    var subtitleOutline: Bool = true
    var ignoreASSOverride: Bool = false
    var subtitleHDR: Bool = false
    var preferredSubtitleLanguages: [String] = ["zh-Hans", "zh-Hant", "en"]
    var preferredAudioLanguages: [String] = ["zh-Hans", "zh-Hant", "ja", "en"]

    // 元数据与语言
    var metadataLanguage: String = "zh-CN"
    var artworkLanguage: String = "auto"
    var tmdbAPIKey: String = ""
    var tmdbBaseURL: String = "https://api.themoviedb.org/3"
    var preferTMDBTextlessPoster: Bool = false
    var preferTMDBOriginalArtwork: Bool = false

    // 集成
    var traktEnabled: Bool = false
    var traktClientID: String = ""
    var iCloudSyncEnabled: Bool = false
    var iCloudSyncPaused: Bool = false

    // AI 字幕
    var aiTranslationEnabled: Bool = false
    var aiBaseURL: String = "https://api.openai.com/v1"
    var aiModel: String = "gpt-4o-mini"
    var aiTokenUsage: Int = 0
    var speechSubtitleEnabled: Bool = false
    var speechLanguage: String = "zh-CN"

    // 应用
    var cacheTTLHours: Int = 24
    var feedbackEndpoint: String = ""
    var diagLogging: Bool = false
    var onboardingCompleted: Bool = false
    var defaultLibrarySort: String = "recent"
    var showHDRBadges: Bool = true
    var isPro: Bool = false
}

// MARK: - 备份清单

struct BackupManifest: Codable {
    var formatVersion: Int = 1
    var appVersion: String = "1.0.1"
    var exportedAt: Date = Date()
    var environments: [EnvironmentProfile] = []
    var libraries: [Library] = []
    var homeConfigurations: [HomeConfiguration] = []
    var settings: AppSettings?
    var watchlist: [WatchlistEntry] = []
    var playback: [PlaybackRecord] = []
    var moduleIDs: [String] = []
    var containsCredentials: Bool = false
}

struct HomeSharePayload: Codable {
    var name: String
    var widgets: [HomeWidget]
    var moduleScripts: [String: String] = [:]
    var creator: String?
    var updatedAt: Date = Date()
}

// MARK: - 展示辅助

extension MediaItem {
    var yearText: String { year.map { String($0) } ?? "" }

    var ratingText: String {
        guard let rating, rating > 0 else { return "" }
        return String(format: "%.1f", rating)
    }

    var durationText: String {
        guard let duration, duration > 0 else { return "" }
        let total = Int(duration)
        let h = total / 3600
        let m = (total % 3600) / 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, total % 60) }
        return String(format: "%d:%02d", m, total % 60)
    }
}

extension Date {
    var rexRelativeText: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: self, relativeTo: Date())
    }

    var rexDayText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hans_CN")
        f.dateFormat = "M月d日"
        return f.string(from: self)
    }

    var rexTimeText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hans_CN")
        f.dateFormat = "HH:mm"
        return f.string(from: self)
    }
}
