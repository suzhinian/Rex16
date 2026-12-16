import Foundation

struct EmbyUserData: Codable {
    var PlayedPercentage: Double?
    var PlaybackPositionTicks: Int64?
    var Played: Bool?
}

struct EmbyMediaStream: Codable {
    var streamType: String?
    var Index: Int?
    var Codec: String?
    var Language: String?
    var DisplayTitle: String?
    var IsDefault: Bool?

    enum CodingKeys: String, CodingKey {
        case streamType = "Type"
        case Index, Codec, Language, DisplayTitle, IsDefault
    }
}

struct EmbyMediaSource: Codable {
    var Id: String?
    var Path: String?
    var Container: String?
    var RunTimeTicks: Int64?
    var MediaStreams: [EmbyMediaStream]?
}

struct EmbyItem: Codable {
    var Id: String
    var Name: String?
    var itemType: String?
    var Overview: String?
    var ProductionYear: Int?
    var RunTimeTicks: Int64?
    var CommunityRating: Double?
    var Genres: [String]?
    var ImageTags: [String: String]?
    var BackdropImageTags: [String]?
    var SeriesId: String?
    var SeriesName: String?
    var ParentIndexNumber: Int?
    var IndexNumber: Int?
    var PremiereDate: String?
    var ProviderIds: [String: String]?
    var UserData: EmbyUserData?
    var MediaSources: [EmbyMediaSource]?

    enum CodingKeys: String, CodingKey {
        case Id, Name, Overview, ProductionYear, RunTimeTicks, CommunityRating, Genres
        case ImageTags, BackdropImageTags, SeriesId, SeriesName, ParentIndexNumber, IndexNumber
        case PremiereDate, ProviderIds, UserData, MediaSources
        case itemType = "Type"
    }
}

struct EmbyItemsResponse: Codable {
    var Items: [EmbyItem]?
    var TotalRecordCount: Int?
}

private struct EmbyAuthResponse: Codable {
    struct User: Codable {
        var Id: String
        var Name: String?
    }
    var AccessToken: String
    var User: User
}

enum EmbyError: LocalizedError {
    case invalidServer
    case unauthorized
    case badStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidServer: return "Emby 服务器地址无效"
        case .unauthorized: return "Emby 用户名或密码不正确"
        case .badStatus(let code, let body):
            return body.isEmpty ? "Emby 返回 HTTP \(code)" : "Emby 返回 HTTP \(code)：\(body.prefix(120))"
        }
    }
}

final class EmbyClient {
    let baseURL: URL
    let token: String
    let userID: String
    let deviceID: String

    init(baseURL: URL, token: String, userID: String, deviceID: String) {
        self.baseURL = baseURL
        self.token = token
        self.userID = userID
        self.deviceID = deviceID
    }

    static func normalizeServerURL(_ raw: String) throws -> URL {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.contains("://") {
            let lower = value.lowercased()
            if lower.hasSuffix(":443") || lower.hasSuffix(":8920") || lower.hasSuffix(":8443") {
                value = "https://" + value
            } else {
                value = "http://" + value
            }
        }
        while value.hasSuffix("/") { value.removeLast() }
        guard var components = URLComponents(string: value) else { throw EmbyError.invalidServer }
        if components.scheme?.lowercased() == "http", components.port == 443 || components.port == 8920 || components.port == 8443 {
            components.scheme = "https"
        }
        guard let url = components.url,
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else {
            throw EmbyError.invalidServer
        }
        return url
    }

    static func deviceID() -> String {
        let keychainKey = "emby.deviceID"
        if let existing = KeychainStore.shared.string(account: keychainKey) { return existing }
        let defaultsKey = "rex.emby.deviceID"
        let value = UserDefaults.standard.string(forKey: defaultsKey) ?? UUID().uuidString
        UserDefaults.standard.set(value, forKey: defaultsKey)
        KeychainStore.shared.set(value, account: keychainKey)
        return value
    }

    static func authHeader(deviceID: String, token: String? = nil) -> String {
        var header = "MediaBrowser Client=\"Rex\", Device=\"iOS\", DeviceId=\"\(deviceID)\", Version=\"\(RexStore.appVersion)\""
        if let token, !token.isEmpty {
            header += ", Token=\"\(token)\""
        }
        return header
    }

    var playbackHeaders: [String: String] {
        [
            "X-Emby-Token": token,
            "X-Emby-Authorization": Self.authHeader(deviceID: deviceID, token: token)
        ]
    }

    static func authenticate(serverURL: String, username: String, password: String) async throws -> EmbyClient {
        let base = try normalizeServerURL(serverURL)
        let device = deviceID()
        let url = base.appendingPathComponent("Users/AuthenticateByName")
        let response = try await HTTPClient.shared.send(
            method: "POST",
            url: url,
            headers: [
                "Content-Type": "application/json",
                "X-Emby-Authorization": authHeader(deviceID: device)
            ],
            body: JSONBody.data(["Username": username, "Pw": password])
        )
        if response.statusCode == 401 { throw EmbyError.unauthorized }
        if response.text.contains("plain HTTP request was sent to HTTPS port") {
            throw EmbyError.badStatus(400, "服务器要求 HTTPS，请把服务器地址改成 https:// 开头")
        }
        guard response.isSuccess else { throw EmbyError.badStatus(response.statusCode, response.text) }
        let auth = try response.decode(EmbyAuthResponse.self)
        return EmbyClient(baseURL: base, token: auth.AccessToken, userID: auth.User.Id, deviceID: device)
    }

    private var authHeaders: [String: String] {
        [
            "X-Emby-Token": token,
            "X-Emby-Authorization": Self.authHeader(deviceID: deviceID)
        ]
    }

    func fetchTopLevelItems() async throws -> [EmbyItem] {
        let url = baseURL.appendingPathComponent("Users/\(userID)/Items")
            .appendingQueryItems([
                ("Recursive", "true"),
                ("IncludeItemTypes", "Movie,Series"),
                ("Fields", "Overview,ProductionYear,Genres,CommunityRating,Path,MediaSources,ProviderIds"),
                ("ImageTypeLimit", "1"),
                ("EnableImageTypes", "Primary,Backdrop"),
                ("SortBy", "DateCreated"),
                ("SortOrder", "Descending"),
                ("Limit", "400")
            ])
        let response = try await HTTPClient.shared.send(url: url, headers: authHeaders)
        if response.statusCode == 401 { throw EmbyError.unauthorized }
        guard response.isSuccess else { throw EmbyError.badStatus(response.statusCode, response.text) }
        let payload = try response.decode(EmbyItemsResponse.self)
        return payload.Items ?? []
    }

    func fetchEpisodes(seriesID: String) async throws -> [EmbyItem] {
        let url = baseURL.appendingPathComponent("Shows/\(seriesID)/Episodes")
            .appendingQueryItems([
                ("UserId", userID),
                ("Fields", "Overview,ProductionYear,Genres,MediaSources,ProviderIds")
            ])
        let response = try await HTTPClient.shared.send(url: url, headers: authHeaders)
        if response.statusCode == 401 { throw EmbyError.unauthorized }
        guard response.isSuccess else { throw EmbyError.badStatus(response.statusCode, response.text) }
        let payload = try response.decode(EmbyItemsResponse.self)
        return payload.Items ?? []
    }

    func fetchItem(itemID: String) async throws -> EmbyItem {
        let url = baseURL.appendingPathComponent("Users/\(userID)/Items/\(itemID)")
        let response = try await HTTPClient.shared.send(url: url, headers: authHeaders)
        if response.statusCode == 401 { throw EmbyError.unauthorized }
        guard response.isSuccess else { throw EmbyError.badStatus(response.statusCode, response.text) }
        return try response.decode(EmbyItem.self)
    }

    /// 直接播放地址（静态直连，交给播放器处理封装）。
    func streamURL(itemID: String, mediaSourceID: String? = nil) -> URL {
        var items: [(String, String?)] = [
            ("static", "true"),
            ("api_key", token),
            ("DeviceId", deviceID)
        ]
        if let mediaSourceID, !mediaSourceID.isEmpty {
            items.append(("MediaSourceId", mediaSourceID))
        }
        return baseURL.appendingPathComponent("Videos/\(itemID)/stream").appendingQueryItems(items)
    }

    private struct EmbyPlaybackInfoResponse: Codable {
        var MediaSources: [EmbyPlaybackSource]?
    }

    private struct EmbyPlaybackSource: Codable {
        var Id: String?
        var Container: String?
        var SupportsDirectStream: Bool?
        var SupportsDirectPlay: Bool?
        var DirectStreamUrl: String?
        var TranscodingUrl: String?
    }

    struct PlaybackCandidates {
        var urls: [URL]
        var diagnostic: String
    }

    /// 向 Emby 请求 PlaybackInfo，拿到服务器认可的直连/转码地址与 MediaSourceId。
    func playbackCandidates(itemID: String) async -> PlaybackCandidates {
        let url = baseURL.appendingPathComponent("Items/\(itemID)/PlaybackInfo")
            .appendingQueryItems([("UserId", userID), ("api_key", token)])
        let profile: [String: Any] = [
            "UserId": userID,
            "DeviceProfile": [
                "Name": "Rex",
                "MaxStreamingBitrate": 12_000_000,
                "MaxStaticBitrate": 100_000_000,
                "DirectPlayProfiles": [
                    [
                        "Container": "mp4,m4v,mov,ts",
                        "Type": "Video",
                        "VideoCodec": "h264,hevc,mpeg4",
                        "AudioCodec": "aac,mp3,ac3,eac3,flac"
                    ],
                    [
                        "Container": "mp3,aac,flac,m4a",
                        "Type": "Audio",
                        "AudioCodec": "aac,mp3,flac"
                    ]
                ],
                "TranscodingProfiles": [
                    [
                        "Container": "ts",
                        "Type": "Video",
                        "VideoCodec": "h264",
                        "AudioCodec": "aac",
                        "Protocol": "hls",
                        "Context": "Streaming",
                        "MaxAudioChannels": "2",
                        "MinSegments": 1,
                        "BreakOnNonKeyFrames": true
                    ]
                ],
                "SubtitleProfiles": [
                    ["Format": "vtt", "Method": "External"]
                ]
            ]
        ]
        guard let body = JSONBody.data(profile) else {
            return PlaybackCandidates(urls: [], diagnostic: "PlaybackInfo 请求体序列化失败")
        }
        let headers = authHeaders.merging(["Content-Type": "application/json"]) { _, new in new }
        var diagnostic = ""
        var infoURL: URL?
        do {
            let response = try await HTTPClient.shared.send(method: "POST", url: url, headers: headers, body: body)
            diagnostic = "PlaybackInfo HTTP \(response.statusCode)"
            if response.isSuccess {
                if let payload = try? response.decode(EmbyPlaybackInfoResponse.self), let source = payload.MediaSources?.first {
                    let container = (source.Container ?? "").lowercased()
                    let directContainers: Set<String> = ["mp4", "m4v", "mov", "ts"]
                    let canDirect = (source.SupportsDirectPlay == true || source.SupportsDirectStream == true) && directContainers.contains(container)
                    diagnostic += " container=\(container) direct=\(canDirect) sourceId=\(source.Id ?? "-")"
                    if canDirect, let direct = source.DirectStreamUrl, let resolved = resolveEmbyURL(direct, token: token) {
                        infoURL = resolved
                    } else if let transcoding = source.TranscodingUrl, let resolved = resolveEmbyURL(transcoding, token: token) {
                        infoURL = resolved
                    } else if canDirect {
                        infoURL = streamURL(itemID: itemID, mediaSourceID: source.Id)
                    } else {
                        let session = UUID().uuidString.replacingOccurrences(of: "-", with: "")
                        infoURL = hlsStreamURL(itemID: itemID, mediaSourceID: source.Id, playSessionID: session)
                    }
                } else {
                    diagnostic += " 无 MediaSources"
                }
            } else {
                diagnostic += " \(response.text.prefix(100))"
            }
        } catch {
            diagnostic = "PlaybackInfo 请求失败：\(error.localizedDescription)"
        }
        var urls: [URL] = []
        if let infoURL { urls.append(infoURL) }
        return PlaybackCandidates(urls: urls, diagnostic: diagnostic)
    }

    func downloadURL(itemID: String) -> URL {
        baseURL.appendingPathComponent("Items/\(itemID)/Download").appendingQueryItems([("api_key", token)])
    }

    private func resolveEmbyURL(_ raw: String, token: String) -> URL? {
        var candidate: String
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            candidate = raw
        } else if raw.hasPrefix("/") {
            var origin = "\(baseURL.scheme ?? "https")://\(baseURL.host ?? "")"
            if let port = baseURL.port, port != 443, port != 80 {
                origin += ":\(port)"
            }
            let basePath = baseURL.path
            if basePath != "/" && !basePath.isEmpty && !raw.hasPrefix(basePath) {
                candidate = origin + basePath + raw
            } else {
                candidate = origin + raw
            }
        } else {
            var base = baseURL.absoluteString
            if !base.hasSuffix("/") { base += "/" }
            candidate = base + raw
        }
        if candidate.hasPrefix("http://"), baseURL.scheme?.lowercased() == "https" {
            candidate = "https://" + candidate.dropFirst("http://".count)
        }
        guard var components = URLComponents(string: candidate) else { return nil }
        var items = components.queryItems ?? []
        if !items.contains(where: { $0.name.lowercased() == "api_key" }) {
            items.append(URLQueryItem(name: "api_key", value: token))
            components.queryItems = items
        }
        return components.url
    }

    /// 非直连容器（mkv/avi 等）走 Emby HLS 转码，AVPlayer 才能播放。
    func hlsStreamURL(itemID: String, mediaSourceID: String?, playSessionID: String) -> URL {
        var items: [(String, String?)] = [
            ("api_key", token),
            ("DeviceId", deviceID),
            ("PlaySessionId", playSessionID),
            ("VideoCodec", "h264"),
            ("AudioCodec", "aac"),
            ("VideoBitrate", "8000000"),
            ("AudioBitrate", "192000"),
            ("MaxAudioChannels", "2"),
            ("TranscodingContainer", "ts"),
            ("TranscodingProtocol", "hls"),
            ("SegmentContainer", "ts"),
            ("MinSegments", "1"),
            ("BreakOnNonKeyFrames", "true"),
            ("AllowVideoStreamCopy", "true"),
            ("AllowAudioStreamCopy", "true")
        ]
        if let mediaSourceID, !mediaSourceID.isEmpty {
            items.append(("MediaSourceId", mediaSourceID))
        }
        return baseURL.appendingPathComponent("Videos/\(itemID)/master.m3u8").appendingQueryItems(items)
    }

    func imageURL(itemID: String, kind: String, tag: String?, maxWidth: Int = 600) -> URL? {
        var path = "Items/\(itemID)/Images/\(kind)"
        if kind == "Backdrop" { path += "/0" }
        var items: [(String, String?)] = [("api_key", token), ("maxWidth", String(maxWidth))]
        if let tag, !tag.isEmpty { items.append(("tag", tag)) }
        return baseURL.appendingPathComponent(path).appendingQueryItems(items)
    }

    func reportProgress(itemID: String, positionTicks: Int64, isPaused: Bool) {
        let url = baseURL.appendingPathComponent("Sessions/Playing/Progress")
        let body: [String: Any] = [
            "ItemId": itemID,
            "PositionTicks": positionTicks,
            "IsPaused": isPaused,
            "CanSeek": true,
            "PlayMethod": "DirectStream"
        ]
        guard let data = JSONBody.data(body) else { return }
        Task.detached(priority: .utility) { [headers = authHeaders] in
            _ = try? await HTTPClient.shared.send(
                method: "POST",
                url: url,
                headers: headers.merging(["Content-Type": "application/json"]) { _, new in new },
                body: data
            )
        }
    }
}
