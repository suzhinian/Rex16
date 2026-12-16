import Foundation

/// 网盘桥接服务的统一响应结构。
/// 原 App 的 115 / 光鸭云盘能力由服务端桥接完成，这里保留同样的适配层：
/// 桥接服务地址来自资源库的 serverURL，具体接口约定见 docs/IPA_ANALYSIS.md。

struct CloudDriveEntry: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var isDirectory: Bool
    var size: Int64?
    var fileExtension: String?
}

struct CloudDriveDeviceCode: Codable {
    var deviceCode: String
    var userCode: String
    var verificationURL: String
    var interval: Double?
    var expiresIn: Double?
}

struct CloudDriveTokenResponse: Codable {
    var accessToken: String
    var refreshToken: String?
    var expiresIn: Double?
}

enum CloudDriveError: LocalizedError {
    case invalidEndpoint
    case missingToken
    case pending
    case badStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: return "网盘桥接服务地址无效，请在资源库中填写服务地址"
        case .missingToken: return "网盘凭据缺失，请重新登录"
        case .pending: return "正在等待扫码确认授权"
        case .badStatus(let code, let body):
            return body.isEmpty ? "网盘请求失败（HTTP \(code)）" : "网盘请求失败（HTTP \(code)）：\(body.prefix(120))"
        }
    }
}

final class CloudDriveClient {
    let provider: SourceKind
    let baseURL: URL
    let token: String
    let clientID: String

    init(provider: SourceKind, baseURL: String, token: String = "", clientID: String = "") throws {
        var raw = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("://") { raw = "https://" + raw }
        guard let url = URL(string: raw), url.host != nil else { throw CloudDriveError.invalidEndpoint }
        self.provider = provider
        self.baseURL = url
        self.token = token
        self.clientID = clientID
    }

    private var authHeaders: [String: String] {
        token.isEmpty ? [:] : ["Authorization": "Bearer \(token)"]
    }

    func requestDeviceCode() async throws -> CloudDriveDeviceCode {
        let url = baseURL.appendingPathComponent("oauth/device/code")
        let response = try await HTTPClient.shared.send(
            method: "POST",
            url: url,
            headers: ["Content-Type": "application/json"],
            body: JSONBody.data([
                "provider": provider.rawValue,
                "client_id": clientID
            ])
        )
        guard response.isSuccess else { throw CloudDriveError.badStatus(response.statusCode, response.text) }
        return try response.decode(CloudDriveDeviceCode.self)
    }

    func pollToken(deviceCode: String) async throws -> CloudDriveTokenResponse {
        let url = baseURL.appendingPathComponent("oauth/device/token")
        let response = try await HTTPClient.shared.send(
            method: "POST",
            url: url,
            headers: ["Content-Type": "application/json"],
            body: JSONBody.data([
                "provider": provider.rawValue,
                "device_code": deviceCode,
                "client_id": clientID
            ])
        )
        if response.statusCode == 400 || response.statusCode == 428 {
            let text = response.text.lowercased()
            if text.contains("expired") { throw CloudDriveError.badStatus(response.statusCode, "授权已过期，请重新获取二维码") }
            throw CloudDriveError.pending
        }
        guard response.isSuccess else { throw CloudDriveError.badStatus(response.statusCode, response.text) }
        return try response.decode(CloudDriveTokenResponse.self)
    }

    func list(parentID: String) async throws -> [CloudDriveEntry] {
        guard !token.isEmpty else { throw CloudDriveError.missingToken }
        let url = baseURL.appendingPathComponent("files").appendingQueryItems([
            ("provider", provider.rawValue),
            ("parent_id", parentID)
        ])
        let response = try await HTTPClient.shared.send(url: url, headers: authHeaders)
        guard response.isSuccess else { throw CloudDriveError.badStatus(response.statusCode, response.text) }
        if let list = try? response.decode([CloudDriveEntry].self) { return list }
        if let wrapped = try? response.decode(CloudDriveListResponse.self) { return wrapped.files }
        return []
    }

    func playbackURL(fileID: String) async throws -> URL {
        guard !token.isEmpty else { throw CloudDriveError.missingToken }
        let url = baseURL.appendingPathComponent("files/\(fileID)/playback").appendingQueryItems([
            ("provider", provider.rawValue)
        ])
        let response = try await HTTPClient.shared.send(url: url, headers: authHeaders)
        guard response.isSuccess else { throw CloudDriveError.badStatus(response.statusCode, response.text) }
        let payload = try response.decode(CloudDrivePlaybackResponse.self)
        guard let url = URL(string: payload.url) else { throw CloudDriveError.invalidEndpoint }
        return url
    }
}

private struct CloudDriveListResponse: Codable {
    var files: [CloudDriveEntry]
}

private struct CloudDrivePlaybackResponse: Codable {
    var url: String
}
