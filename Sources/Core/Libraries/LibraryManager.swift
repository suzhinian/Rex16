import Foundation
import CryptoKit

struct PlaybackSource {
    let url: URL
    var headers: [String: String] = [:]
    var isLocalFile: Bool = false
    var libraryID: String
    var item: MediaItem
    var alternateURLs: [URL] = []
    var diagnostic: String? = nil
}

struct SubtitleCandidate: Identifiable, Hashable {
    var id: String { url.absoluteString }
    let name: String
    let url: URL
    let headers: [String: String]
    let languageHint: String?
}

enum LibraryError: LocalizedError {
    case notAuthenticated
    case folderNotFound(String)
    case noPlayableSource
    case unsupported(String)
    case downloadFailed(String)
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: return "资源库登录已失效，请重新登录"
        case .folderNotFound(let path): return "找不到文件夹：\(path)"
        case .noPlayableSource: return "该条目没有可播放的资源"
        case .unsupported(let message): return message
        case .downloadFailed(let message): return "下载失败：\(message)"
        case .emptyResult: return "没有扫描到可播放的视频"
        }
    }
}

private struct ScannedEntry {
    let path: String
    let name: String
    let isDirectory: Bool
    let size: Int64
    let modified: Date?
    let remoteID: String?
}

private struct DownloadFileDelegateBox { }

final class LibraryManager {
    static let shared = LibraryManager()

    private let fm = FileManager.default
    private let maxEntries = 3000

    private init() { }

    // MARK: - 扫描入口

    func scan(
        library: Library,
        credentials: LibraryCredentials,
        progress: ((String) -> Void)? = nil
    ) async throws -> [MediaItem] {
        switch library.kind {
        case .local:
            return try await scanLocal(library: library, progress: progress)
        case .webdav:
            return try await scanWebDAV(library: library, credentials: credentials, progress: progress)
        case .emby:
            return try await scanEmby(library: library, credentials: credentials)
        case .smb:
            return try await scanSMB(library: library, credentials: credentials, progress: progress)
        case .pan115, .guangya, .drivemby:
            return try await scanCloud(library: library, credentials: credentials, progress: progress)
        }
    }

    // MARK: - 本地

    func localRootURL(library: Library) -> URL {
        let raw = library.rootPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty || raw == "/" {
            return AppDatabase.documentsDirectory
        }
        if raw.hasPrefix("/") {
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return AppDatabase.documentsDirectory.appendingPathComponent(raw, isDirectory: true)
    }

    private func scanLocal(library: Library, progress: ((String) -> Void)?) async throws -> [MediaItem] {
        let root = localRootURL(library: library)
        if !fm.fileExists(atPath: root.path) {
            try? fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: nil)
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            throw LibraryError.folderNotFound(root.path)
        }
        var entries: [ScannedEntry] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            throw LibraryError.folderNotFound(root.path)
        }
        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        var count = 0
        for case let url as URL in enumerator {
            if entries.count >= maxEntries { break }
            let values = try? url.resourceValues(forKeys: Set(keys))
            let directory = values?.isDirectory ?? false
            let relative = url.path.hasPrefix(rootPrefix) ? String(url.path.dropFirst(rootPrefix.count)) : url.lastPathComponent
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue }
            if directory {
                entries.append(ScannedEntry(path: relative, name: name, isDirectory: true, size: 0, modified: values?.contentModificationDate, remoteID: nil))
            } else if MediaMetadataParser.videoExtensions.contains(MediaMetadataParser.fileExtension(name)) {
                entries.append(ScannedEntry(
                    path: relative,
                    name: name,
                    isDirectory: false,
                    size: Int64(values?.fileSize ?? 0),
                    modified: values?.contentModificationDate,
                    remoteID: nil
                ))
            }
            count += 1
            if count % 60 == 0 {
                progress?("正在扫描本地文件 \(entries.count) 项")
            }
        }
        return buildMediaItems(from: entries, library: library)
    }

    // MARK: - WebDAV

    func webDAVRootPath(library: Library) -> String {
        var raw = library.serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("://") {
            let lower = raw.lowercased()
            raw = (lower.hasSuffix(":443") || lower.hasSuffix(":8443") ? "https://" : "http://") + raw
        }
        let serverPath = URLComponents(string: raw)?.path ?? ""
        let sub = library.rootPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if sub.isEmpty || sub == "/" {
            return serverPath.isEmpty ? "/" : serverPath
        }
        if sub.hasPrefix("/") { return sub }
        let prefix = serverPath.hasSuffix("/") ? serverPath : serverPath + "/"
        return prefix + sub
    }

    private func scanWebDAV(
        library: Library,
        credentials: LibraryCredentials,
        progress: ((String) -> Void)?
    ) async throws -> [MediaItem] {
        let client = try WebDAVClient(serverURL: library.serverURL, username: credentials.username, password: credentials.password)
        let rootPath = webDAVRootPath(library: library)
        var entries: [ScannedEntry] = []
        var queue: [(path: String, depth: Int)] = [(rootPath, 0)]
        var visited = Set<String>()
        var scannedDirs = 0
        var totalFiles = 0

        while !queue.isEmpty && totalFiles < maxEntries {
            let current = queue.removeFirst()
            if visited.contains(current.path) { continue }
            visited.insert(current.path)
            let children: [RemoteEntry]
            do {
                children = try await client.list(path: current.path)
            } catch {
                if current.depth == 0 { throw error }
                continue
            }
            scannedDirs += 1
            progress?("正在扫描 WebDAV 目录 \(scannedDirs) 个")
            for child in children {
                if child.name.hasPrefix(".") { continue }
                let skipNames: Set<String> = ["@eaDir", "#recycle", "@Recycle", "System Volume Information"]
                if skipNames.contains(child.name) { continue }
                if child.isDirectory {
                    if current.depth < 5 {
                        entries.append(ScannedEntry(path: child.path, name: child.name, isDirectory: true, size: 0, modified: child.modified, remoteID: nil))
                        queue.append((child.path, current.depth + 1))
                    }
                } else {
                    let ext = MediaMetadataParser.fileExtension(child.name)
                    if MediaMetadataParser.videoExtensions.contains(ext) || (child.contentType?.lowercased().hasPrefix("video/") ?? false) {
                        entries.append(ScannedEntry(path: child.path, name: child.name, isDirectory: false, size: child.size, modified: child.modified, remoteID: nil))
                        totalFiles += 1
                        if totalFiles >= maxEntries { break }
                    }
                }
            }
        }
        return buildMediaItems(from: entries, library: library)
    }

    // MARK: - SMB

    private func scanSMB(
        library: Library,
        credentials: LibraryCredentials,
        progress: ((String) -> Void)?
    ) async throws -> [MediaItem] {
        let client = try SMBClient(
            serverURL: library.serverURL,
            shareName: library.shareName,
            username: credentials.username,
            password: credentials.password,
            rootPath: library.rootPath.isEmpty ? "/" : library.rootPath
        )
        var entries: [ScannedEntry] = []
        var queue: [(path: String, depth: Int)] = [(library.rootPath.isEmpty ? "/" : library.rootPath, 0)]
        var visited = Set<String>()
        var totalFiles = 0

        while !queue.isEmpty && totalFiles < maxEntries {
            let current = queue.removeFirst()
            if visited.contains(current.path) { continue }
            visited.insert(current.path)
            let children = try await client.list(path: current.path)
            progress?("正在扫描 SMB 目录 \(visited.count) 个")
            for child in children {
                if child.name.hasPrefix(".") { continue }
                if child.isDirectory {
                    if current.depth < 5 {
                        entries.append(ScannedEntry(path: child.path, name: child.name, isDirectory: true, size: 0, modified: child.modified, remoteID: nil))
                        queue.append((child.path, current.depth + 1))
                    }
                } else if MediaMetadataParser.videoExtensions.contains(MediaMetadataParser.fileExtension(child.name)) {
                    entries.append(ScannedEntry(path: child.path, name: child.name, isDirectory: false, size: child.size, modified: child.modified, remoteID: nil))
                    totalFiles += 1
                    if totalFiles >= maxEntries { break }
                }
            }
        }
        return buildMediaItems(from: entries, library: library)
    }

    // MARK: - 网盘

    private func scanCloud(
        library: Library,
        credentials: LibraryCredentials,
        progress: ((String) -> Void)?
    ) async throws -> [MediaItem] {
        let client = try CloudDriveClient(
            provider: library.kind,
            baseURL: library.serverURL,
            token: credentials.token,
            clientID: credentials.clientID
        )
        var entries: [ScannedEntry] = []
        var queue: [(parentID: String, prefix: String, depth: Int)] = [("0", "", 0)]
        var visited = Set<String>()
        var totalFiles = 0

        while !queue.isEmpty && totalFiles < maxEntries {
            let current = queue.removeFirst()
            if visited.contains(current.parentID) { continue }
            visited.insert(current.parentID)
            let children = try await client.list(parentID: current.parentID)
            progress?("正在扫描网盘目录 \(visited.count) 个")
            for child in children {
                if child.name.hasPrefix(".") { continue }
                let path = current.prefix.isEmpty ? child.name : current.prefix + "/" + child.name
                if child.isDirectory {
                    entries.append(ScannedEntry(path: path, name: child.name, isDirectory: true, size: 0, modified: nil, remoteID: child.id))
                    if current.depth < 3 {
                        queue.append((child.id, path, current.depth + 1))
                    }
                } else {
                    let ext = child.fileExtension?.lowercased() ?? MediaMetadataParser.fileExtension(child.name)
                    if MediaMetadataParser.videoExtensions.contains(ext) {
                        entries.append(ScannedEntry(path: path, name: child.name, isDirectory: false, size: child.size ?? 0, modified: nil, remoteID: child.id))
                        totalFiles += 1
                        if totalFiles >= maxEntries { break }
                    }
                }
            }
        }
        return buildMediaItems(from: entries, library: library)
    }

    // MARK: - Emby

    func embyClient(library: Library, credentials: LibraryCredentials) throws -> EmbyClient {
        guard !credentials.token.isEmpty, !credentials.userID.isEmpty else {
            throw LibraryError.notAuthenticated
        }
        let base = try EmbyClient.normalizeServerURL(library.serverURL)
        return EmbyClient(baseURL: base, token: credentials.token, userID: credentials.userID, deviceID: EmbyClient.deviceID())
    }

    private func scanEmby(library: Library, credentials: LibraryCredentials) async throws -> [MediaItem] {
        let client = try embyClient(library: library, credentials: credentials)
        let rawItems = try await client.fetchTopLevelItems()
        return rawItems.map { mapEmbyItem($0, library: library, client: client) }
    }

    func mapEmbyItem(_ raw: EmbyItem, library: Library, client: EmbyClient, forcedSeriesID: String? = nil) -> MediaItem {
        let kind: MediaKind
        switch raw.itemType {
        case "Series": kind = .series
        case "Episode": kind = .episode
        default: kind = .movie
        }
        let itemID = "\(library.id):emby:\(raw.Id)"
        var item = MediaItem(
            id: itemID,
            libraryID: library.id,
            kind: kind,
            title: raw.Name ?? "未命名",
            overview: raw.Overview,
            remotePosterURL: client.imageURL(itemID: raw.Id, kind: "Primary", tag: raw.ImageTags?["Primary"], maxWidth: 600)?.absoluteString,
            remoteBackdropURL: client.imageURL(itemID: raw.Id, kind: "Backdrop", tag: raw.BackdropImageTags?.first, maxWidth: 1080)?.absoluteString,
            rating: raw.CommunityRating,
            year: raw.ProductionYear,
            genres: raw.Genres ?? [],
            tmdbID: raw.ProviderIds?["Tmdb"].flatMap { Int($0) },
            remotePath: raw.MediaSources?.first?.Path,
            remoteID: raw.Id,
            remoteMediaID: raw.MediaSources?.first?.Id,
            seasonNumber: raw.ParentIndexNumber,
            episodeNumber: raw.IndexNumber,
            seriesID: forcedSeriesID ?? raw.SeriesId.map { "\(library.id):emby:\($0)" },
            metadataSource: "emby",
            airDate: Self.parseEmbyDate(raw.PremiereDate),
            fileExtension: raw.MediaSources?.first?.Container
        )
        if let ticks = raw.RunTimeTicks, ticks > 0 {
            item.duration = TimeInterval(ticks) / 10_000_000
        }
        if let mediaSource = raw.MediaSources?.first, let streams = mediaSource.MediaStreams {
            for stream in streams where stream.streamType == "Video" {
                if let title = stream.DisplayTitle {
                    if title.lowercased().contains("2160") || title.lowercased().contains("4k") { item.resolutionLabel = "4K" }
                    else if title.contains("1080") { item.resolutionLabel = "1080P" }
                    else if title.contains("720") { item.resolutionLabel = "720P" }
                }
            }
        }
        if kind == .episode {
            item.parentID = item.seriesID
        } else {
            item.parentID = library.id
        }
        return item
    }

    func embyEpisodes(for series: MediaItem, library: Library) async throws -> [MediaItem] {
        let credentials = KeychainStore.shared.load(LibraryCredentials.self, account: "library.\(library.credentialRef)") ?? LibraryCredentials()
        let client = try embyClient(library: library, credentials: credentials)
        guard let seriesRemoteID = series.remoteID else { throw LibraryError.notAuthenticated }
        let rawEpisodes = try await client.fetchEpisodes(seriesID: seriesRemoteID)
        return rawEpisodes
            .map { mapEmbyItem($0, library: library, client: client, forcedSeriesID: series.id) }
            .sorted { ($0.seasonNumber ?? 0, $0.episodeNumber ?? 0) < ($1.seasonNumber ?? 0, $1.episodeNumber ?? 0) }
    }

    private static func parseEmbyDate(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: string) { return date }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: string)
    }

    // MARK: - 通用条目构建

    private func stableHash(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private func buildMediaItems(from entries: [ScannedEntry], library: Library) -> [MediaItem] {
        var result: [MediaItem] = []
        var folderIDs: [String: String] = [:]
        let directories = entries.filter { $0.isDirectory }.sorted {
            $0.path.split(separator: "/").count < $1.path.split(separator: "/").count
        }
        for entry in directories {
            let parentPath = (entry.path as NSString).deletingLastPathComponent
            let parentID: String
            if parentPath.isEmpty || parentPath == "." {
                parentID = library.id
            } else {
                parentID = folderIDs[parentPath] ?? library.id
            }
            let folderID = "\(library.id):dir:\(entry.path)"
            folderIDs[entry.path] = folderID
            result.append(MediaItem(
                id: folderID,
                libraryID: library.id,
                kind: .folder,
                title: entry.name,
                remotePath: entry.path,
                remoteID: entry.remoteID,
                isFolder: true,
                parentID: parentID,
                addedAt: entry.modified ?? Date(),
                updatedAt: entry.modified ?? Date(),
                metadataSource: "folder"
            ))
        }

        var seriesByKey: [String: MediaItem] = [:]
        var seriesIndexByKey: [String: Int] = [:]

        for entry in entries where !entry.isDirectory {
            let ext = MediaMetadataParser.fileExtension(entry.name)
            guard MediaMetadataParser.videoExtensions.contains(ext) else { continue }
            let parsed = MediaMetadataParser.parse(filename: entry.name)
            let parentPath = (entry.path as NSString).deletingLastPathComponent
            let folderID = (parentPath.isEmpty || parentPath == ".") ? library.id : (folderIDs[parentPath] ?? library.id)
            let fileID = "\(library.id):file:\(entry.path)"
            let modified = entry.modified ?? Date()

            var item = MediaItem(
                id: fileID,
                libraryID: library.id,
                kind: .movie,
                title: parsed.title.isEmpty ? entry.name : parsed.title,
                year: parsed.year,
                remotePath: entry.path,
                remoteID: entry.remoteID,
                parentID: folderID,
                addedAt: modified,
                updatedAt: modified,
                metadataSource: "filename",
                fileExtension: ext,
                resolutionLabel: parsed.resolution,
                hdrLabel: parsed.hdr
            )

            if parsed.episode != nil {
                let season = parsed.season ?? 1
                let episode = parsed.episode ?? 0
                let seriesKey = "\(parentPath)|\(parsed.title.lowercased())"
                let seriesID: String
                if let existing = seriesByKey[seriesKey], let idx = seriesIndexByKey[seriesKey] {
                    seriesID = existing.id
                    if result[idx].year == nil, let year = parsed.year {
                        result[idx].year = year
                    }
                } else {
                    let newSeries = MediaItem(
                        id: "\(library.id):series:\(stableHash(seriesKey))",
                        libraryID: library.id,
                        kind: .series,
                        title: parsed.title.isEmpty ? entry.name : parsed.title,
                        year: parsed.year,
                        remotePath: parentPath,
                        parentID: folderID,
                        addedAt: modified,
                        updatedAt: modified,
                        metadataSource: "filename"
                    )
                    seriesID = newSeries.id
                    seriesByKey[seriesKey] = newSeries
                    seriesIndexByKey[seriesKey] = result.count
                    result.append(newSeries)
                }
                item.kind = .episode
                item.seriesID = seriesID
                item.parentID = seriesID
                item.seasonNumber = season
                item.episodeNumber = episode
            }
            result.append(item)
        }
        return result
    }

    // MARK: - 连接测试

    func testConnection(
        kind: SourceKind,
        serverURL: String,
        rootPath: String,
        shareName: String,
        username: String,
        password: String
    ) async throws -> String {
        switch kind {
        case .local:
            let temp = Library(id: "test", name: "test", kind: .local, rootPath: rootPath)
            let root = localRootURL(library: temp)
            if !fm.fileExists(atPath: root.path) {
                try? fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: nil)
            }
            return "本地文件夹可用：\(root.path)"
        case .webdav:
            let client = try WebDAVClient(serverURL: serverURL, username: username, password: password)
            let temp = Library(id: "test", name: "test", kind: .webdav, serverURL: serverURL, rootPath: rootPath)
            _ = try await client.list(path: webDAVRootPath(library: temp))
            return "WebDAV 连接成功"
        case .emby:
            let client = try await EmbyClient.authenticate(serverURL: serverURL, username: username, password: password)
            _ = try await client.fetchTopLevelItems()
            return "Emby 登录成功，账号：\(username)"
        case .smb:
            let client = try SMBClient(serverURL: serverURL, shareName: shareName, username: username, password: password, rootPath: rootPath.isEmpty ? "/" : rootPath)
            try await client.testConnection()
            return "SMB 连接成功"
        case .pan115, .guangya, .drivemby:
            guard !serverURL.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw CloudDriveError.invalidEndpoint
            }
            return "已保存网盘桥接地址，扫码登录后开始扫描"
        }
    }

    // MARK: - 播放地址

    func playbackSource(for item: MediaItem, library: Library) async throws -> PlaybackSource {
        let offline = offlineFileURL(for: item)
        if fm.fileExists(atPath: offline.path) {
            return PlaybackSource(url: offline, isLocalFile: true, libraryID: library.id, item: item)
        }

        let credentials = KeychainStore.shared.load(LibraryCredentials.self, account: "library.\(library.credentialRef)") ?? LibraryCredentials()

        switch library.kind {
        case .local:
            let root = localRootURL(library: library)
            let path = item.remotePath ?? ""
            let url = root.appendingPathComponent(path)
            guard fm.fileExists(atPath: url.path) else { throw LibraryError.noPlayableSource }
            return PlaybackSource(url: url, isLocalFile: true, libraryID: library.id, item: item)

        case .webdav:
            let client = try WebDAVClient(serverURL: library.serverURL, username: credentials.username, password: credentials.password)
            guard let path = item.remotePath, !path.isEmpty else { throw LibraryError.noPlayableSource }
            return PlaybackSource(
                url: client.url(forPath: path),
                headers: client.authorizationHeader,
                libraryID: library.id,
                item: item
            )

        case .emby:
            var embyCredentials = credentials
            var client = try embyClient(library: library, credentials: embyCredentials)
            guard let remoteID = item.remoteID else { throw LibraryError.noPlayableSource }
            let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"

            func makeCandidates(for client: EmbyClient) async -> (urls: [URL], diagnostic: String) {
                let info = await client.playbackCandidates(itemID: remoteID)
                let mediaSourceID = (item.remoteMediaID?.isEmpty == false ? item.remoteMediaID : remoteID)
                var candidates: [URL] = info.urls
                if let extDirect = item.fileExtension?.lowercased(), ["mp4", "m4v", "mov", "ts"].contains(extDirect) {
                    candidates.append(client.streamURL(itemID: remoteID, mediaSourceID: mediaSourceID))
                }
                let session = UUID().uuidString.replacingOccurrences(of: "-", with: "")
                candidates.append(client.hlsStreamURL(itemID: remoteID, mediaSourceID: mediaSourceID, playSessionID: session))
                candidates.append(client.streamURL(itemID: remoteID, mediaSourceID: mediaSourceID))
                candidates.append(client.downloadURL(itemID: remoteID))
                var unique: [URL] = []
                var seen = Set<String>()
                for candidate in candidates where !seen.contains(candidate.absoluteString) {
                    seen.insert(candidate.absoluteString)
                    unique.append(candidate)
                }
                var logs: [String] = []
                var viable: [URL] = []
                let probeHeaders = client.playbackHeaders.merging(["User-Agent": userAgent]) { _, new in new }
                for candidate in unique.prefix(5) {
                    let probe = await HTTPClient.shared.probe(url: candidate, headers: probeHeaders)
                    let p = candidate.path
                    if let error = probe.error {
                        logs.append("\(p) ERR(\(error.prefix(24)))")
                    } else {
                        let len = probe.contentLength.isEmpty ? "-" : probe.contentLength
                        var line = "\(p) \(probe.status) \(probe.contentType.prefix(18)) len=\(len) range=\(probe.acceptRanges.prefix(5))"
                        if probe.status >= 400, !probe.bodyPrefix.isEmpty {
                            line += " body=\(probe.bodyPrefix.prefix(60))"
                        }
                        logs.append(line)
                    }
                    if (200..<400).contains(probe.status) { viable.append(candidate) }
                }
                let ordered = viable.isEmpty ? unique : (viable + unique.filter { c in !viable.contains(c) })
                let diag = "\(info.diagnostic) | " + logs.joined(separator: " ; ")
                return (ordered, diag)
            }

            var built = await makeCandidates(for: client)
            // 若候选探测为 401/403，用保存的用户名密码重新登录拿新令牌再试一次
            var needsReauth = false
            if let first = built.urls.first {
                let probe = await HTTPClient.shared.probe(url: first, headers: client.playbackHeaders)
                needsReauth = probe.status == 401 || probe.status == 403
            }
            if needsReauth, !embyCredentials.username.isEmpty, !embyCredentials.password.isEmpty,
               let fresh = try? await EmbyClient.authenticate(serverURL: library.serverURL, username: embyCredentials.username, password: embyCredentials.password) {
                embyCredentials.token = fresh.token
                embyCredentials.userID = fresh.userID
                KeychainStore.shared.save(embyCredentials, account: "library.\(library.credentialRef)")
                client = fresh
                built = await makeCandidates(for: client)
                built.diagnostic = "已重新登录 Emby 刷新令牌 | " + built.diagnostic
            }
            guard let primary = built.urls.first else { throw LibraryError.noPlayableSource }
            let headers = client.playbackHeaders.merging(["User-Agent": userAgent]) { _, new in new }
            return PlaybackSource(
                url: primary,
                headers: headers,
                libraryID: library.id,
                item: item,
                alternateURLs: Array(built.urls.dropFirst()),
                diagnostic: built.diagnostic
            )

        case .smb:
            let client = try SMBClient(
                serverURL: library.serverURL,
                shareName: library.shareName,
                username: credentials.username,
                password: credentials.password,
                rootPath: library.rootPath.isEmpty ? "/" : library.rootPath
            )
            guard let path = item.remotePath else { throw LibraryError.noPlayableSource }
            // AVPlayer 不支持 smb://，先缓存到本地再播放。
            let data = try await client.download(path: path)
            let destination = offlineFileURL(for: item)
            try data.write(to: destination, options: [.atomic])
            return PlaybackSource(url: destination, isLocalFile: true, libraryID: library.id, item: item)

        case .pan115, .guangya, .drivemby:
            let client = try CloudDriveClient(provider: library.kind, baseURL: library.serverURL, token: credentials.token, clientID: credentials.clientID)
            guard let remoteID = item.remoteID else { throw LibraryError.noPlayableSource }
            let url = try await client.playbackURL(fileID: remoteID)
            return PlaybackSource(url: url, libraryID: library.id, item: item)
        }
    }

    // MARK: - 字幕

    func subtitleCandidates(
        for item: MediaItem,
        library: Library,
        credentials: LibraryCredentials
    ) async -> [SubtitleCandidate] {
        let itemStem = ((item.remotePath ?? item.title) as NSString).lastPathComponent
        let stem = (itemStem as NSString).deletingPathExtension.lowercased()

        switch library.kind {
        case .local:
            let root = localRootURL(library: library)
            let path = root.appendingPathComponent(item.remotePath ?? "")
            let directory = path.deletingLastPathComponent()
            guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
            return files.compactMap { file in
                let ext = file.pathExtension.lowercased()
                guard MediaMetadataParser.subtitleExtensions.contains(ext) else { return nil }
                let name = file.lastPathComponent
                let lower = name.lowercased()
                if lower.hasPrefix(stem) || stem.hasPrefix((name as NSString).deletingPathExtension.lowercased()) || files.count <= 6 {
                    return SubtitleCandidate(
                        name: name,
                        url: file,
                        headers: [:],
                        languageHint: Self.languageHint(for: name)
                    )
                }
                return nil
            }

        case .webdav:
            guard let path = item.remotePath, !path.isEmpty else { return [] }
            let client = try? WebDAVClient(serverURL: library.serverURL, username: credentials.username, password: credentials.password)
            guard let client else { return [] }
            let directory = (path as NSString).deletingLastPathComponent
            guard let children = try? await client.list(path: directory.isEmpty ? "/" : directory) else { return [] }
            return children.compactMap { entry in
                guard !entry.isDirectory else { return nil }
                let ext = MediaMetadataParser.fileExtension(entry.name)
                guard MediaMetadataParser.subtitleExtensions.contains(ext) else { return nil }
                let lower = entry.name.lowercased()
                guard lower.hasPrefix(stem) || children.count <= 6 else { return nil }
                return SubtitleCandidate(
                    name: entry.name,
                    url: client.url(forPath: entry.path),
                    headers: client.authorizationHeader,
                    languageHint: Self.languageHint(for: entry.name)
                )
            }

        default:
            return []
        }
    }

    func subtitleData(for candidate: SubtitleCandidate) async throws -> Data {
        if candidate.url.isFileURL {
            return try Data(contentsOf: candidate.url)
        }
        let response = try await HTTPClient.shared.send(url: candidate.url, headers: candidate.headers)
        guard response.isSuccess else {
            throw HTTPError.status(response.statusCode, response.text)
        }
        return response.data
    }

    static func languageHint(for filename: String) -> String? {
        let lower = filename.lowercased()
        if lower.contains("zh-hans") || lower.contains("chs") || lower.contains("简") || lower.contains(".sc.") || lower.contains("zh.cn") {
            return "zh-Hans"
        }
        if lower.contains("zh-hant") || lower.contains("cht") || lower.contains("繁") || lower.contains(".tc.") || lower.contains("zh.tw") || lower.contains("zh.hk") {
            return "zh-Hant"
        }
        if lower.contains(".en.") || lower.contains("eng") || lower.contains("english") { return "en" }
        if lower.contains(".ja.") || lower.contains("jpn") || lower.contains("japanese") { return "ja" }
        if lower.contains(".ko.") || lower.contains("kor") || lower.contains("korean") { return "ko" }
        if lower.contains(".es.") || lower.contains("spa") { return "es" }
        if lower.contains(".fr.") || lower.contains("fre") { return "fr" }
        return nil
    }

    // MARK: - 离线下载

    func offlineFileURL(for item: MediaItem) -> URL {
        let digest = SHA256.hash(data: Data(item.id.utf8))
        let name = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        let ext = (item.fileExtension?.isEmpty == false ? item.fileExtension! : "mp4")
        return AppDatabase.offlineDirectory.appendingPathComponent("\(name).\(ext)")
    }

    func downloadToOffline(item: MediaItem, library: Library) async throws -> URL {
        let source = try await playbackSource(for: item, library: library)
        if source.isLocalFile { return source.url }
        var request = URLRequest(url: source.url)
        request.timeoutInterval = 3600
        for (key, value) in source.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (tempURL, response) = try await URLSession.shared.download(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LibraryError.downloadFailed("HTTP \(http.statusCode)")
        }
        let destination = offlineFileURL(for: item)
        if fm.fileExists(atPath: destination.path) {
            try? fm.removeItem(at: destination)
        }
        try fm.moveItem(at: tempURL, to: destination)
        return destination
    }
}
