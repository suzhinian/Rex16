import Foundation

struct TraktAccount: Codable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date?
    var username: String?
}

struct TraktDeviceCode {
    let deviceCode: String
    let userCode: String
    let verificationURL: URL
    let expiresIn: TimeInterval
    let interval: TimeInterval
}

enum TraktError: LocalizedError {
    case missingClientID
    case notAuthorized
    case pending
    case expired
    case badStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingClientID: return "请先填写 Trakt Client ID"
        case .notAuthorized: return "尚未连接 Trakt"
        case .pending: return "等待在 Trakt 网页确认授权"
        case .expired: return "Trakt 授权码已过期，请重新获取"
        case .badStatus(let code, let body):
            return body.isEmpty ? "Trakt 请求失败（HTTP \(code)）" : "Trakt 请求失败（HTTP \(code)）：\(body.prefix(120))"
        }
    }
}

final class TraktClient {
    static let shared = TraktClient()
    static let keychainAccount = "trakt.account"

    private let apiBase = "https://api.trakt.tv"

    var clientID: String {
        UserDefaults.standard.string(forKey: "rex.trakt.clientID") ?? ""
    }

    var account: TraktAccount? {
        KeychainStore.shared.load(TraktAccount.self, account: Self.keychainAccount)
    }

    var isAuthorized: Bool {
        account != nil
    }

    func save(account: TraktAccount) {
        KeychainStore.shared.save(account, account: Self.keychainAccount)
    }

    func disconnect() {
        KeychainStore.shared.remove(account: Self.keychainAccount)
    }

    private func headers(authorized: Bool) -> [String: String] {
        var h = [
            "Content-Type": "application/json",
            "trakt-api-version": "2",
            "trakt-api-key": clientID
        ]
        if authorized, let token = account?.accessToken {
            h["Authorization"] = "Bearer \(token)"
        }
        return h
    }

    func startDeviceAuthorization() async throws -> TraktDeviceCode {
        guard !clientID.isEmpty else { throw TraktError.missingClientID }
        guard let url = URL(string: apiBase + "/oauth/device/code") else { throw TraktError.missingClientID }
        let response = try await HTTPClient.shared.send(
            method: "POST",
            url: url,
            headers: ["Content-Type": "application/json"],
            body: JSONBody.data(["client_id": clientID])
        )
        guard response.isSuccess else { throw TraktError.badStatus(response.statusCode, response.text) }
        guard let json = JSONBody.any(response.data) as? [String: Any],
              let deviceCode = json["device_code"] as? String,
              let userCode = json["user_code"] as? String,
              let verification = json["verification_url"] as? String,
              let verificationURL = URL(string: verification) else {
            throw TraktError.badStatus(response.statusCode, "授权返回数据不完整")
        }
        let expires = (json["expires_in"] as? Double) ?? 600
        let interval = (json["interval"] as? Double) ?? 5
        return TraktDeviceCode(
            deviceCode: deviceCode,
            userCode: userCode,
            verificationURL: verificationURL,
            expiresIn: expires,
            interval: interval
        )
    }

    /// 轮询一次令牌端点；等待用户确认时抛出 TraktError.pending。
    func pollDeviceToken(deviceCode: String) async throws -> TraktAccount {
        guard !clientID.isEmpty else { throw TraktError.missingClientID }
        guard let url = URL(string: apiBase + "/oauth/device/token") else { throw TraktError.missingClientID }
        let response = try await HTTPClient.shared.send(
            method: "POST",
            url: url,
            headers: ["Content-Type": "application/json"],
            body: JSONBody.data([
                "code": deviceCode,
                "client_id": clientID,
                "client_secret": UserDefaults.standard.string(forKey: "rex.trakt.clientSecret") ?? ""
            ])
        )
        if response.statusCode == 400 {
            // Trakt 设备授权：400 表示尚未确认，403 表示拒绝，410 表示过期
            let message = response.text.lowercased()
            if message.contains("expired") || message.contains("invalid") { throw TraktError.expired }
            throw TraktError.pending
        }
        if response.statusCode == 410 { throw TraktError.expired }
        guard response.isSuccess else { throw TraktError.badStatus(response.statusCode, response.text) }
        guard let json = JSONBody.any(response.data) as? [String: Any],
              let access = json["access_token"] as? String else {
            throw TraktError.badStatus(response.statusCode, "授权返回数据不完整")
        }
        let refresh = json["refresh_token"] as? String
        let expiresIn = (json["expires_in"] as? Double) ?? 7776000
        let account = TraktAccount(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: Date().addingTimeInterval(expiresIn),
            username: nil
        )
        save(account: account)
        return account
    }

    /// 上报播放状态：action 为 start / pause / stop。
    func scrobble(
        action: String,
        media: MediaItem,
        progress: Double,
        episodeTMDBID: Int? = nil
    ) async {
        guard isAuthorized, !clientID.isEmpty else { return }
        guard let url = URL(string: apiBase + "/scrobble/\(action)") else { return }
        var body: [String: Any] = ["progress": max(0, min(100, progress * 100))]
        if media.kind == .episode {
            if let episodeID = episodeTMDBID ?? media.tmdbID {
                body["episode"] = ["ids": ["tmdb": episodeID]]
            } else if let seriesID = media.tmdbID {
                body["show"] = ["ids": ["tmdb": seriesID]]
            } else {
                return
            }
        } else if let tmdb = media.tmdbID {
            body["movie"] = ["ids": ["tmdb": tmdb]]
        } else {
            return
        }
        guard let data = JSONBody.data(body) else { return }
        _ = try? await HTTPClient.shared.send(
            method: "POST",
            url: url,
            headers: headers(authorized: true),
            body: data
        )
    }

    func refreshIfNeeded() async {
        guard var current = account, let refresh = current.refreshToken,
              let expires = current.expiresAt, expires.timeIntervalSinceNow < 3600 else { return }
        guard let url = URL(string: apiBase + "/oauth/token") else { return }
        let response = try? await HTTPClient.shared.send(
            method: "POST",
            url: url,
            headers: ["Content-Type": "application/json"],
            body: JSONBody.data([
                "refresh_token": refresh,
                "client_id": clientID,
                "client_secret": UserDefaults.standard.string(forKey: "rex.trakt.clientSecret") ?? "",
                "grant_type": "refresh_token"
            ])
        )
        guard let response, response.isSuccess,
              let json = JSONBody.any(response.data) as? [String: Any],
              let access = json["access_token"] as? String else { return }
        current.accessToken = access
        if let newRefresh = json["refresh_token"] as? String { current.refreshToken = newRefresh }
        let expiresIn = (json["expires_in"] as? Double) ?? 7776000
        current.expiresAt = Date().addingTimeInterval(expiresIn)
        save(account: current)
    }
}
