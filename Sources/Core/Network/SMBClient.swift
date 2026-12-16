import Foundation

#if canImport(AMSMB2)
import AMSMB2
#endif

enum SMBError: LocalizedError {
    case invalidAddress
    case unavailable
    case unauthorized
    case notFound
    case failure(String)

    var errorDescription: String? {
        switch self {
        case .invalidAddress: return "SMB 服务器地址无效"
        case .unavailable:
            return "此构建未集成 SMB 组件。请在工程中加入 AMSMB2 Swift Package 后重新构建（见 README 的 SMB 集成说明）"
        case .unauthorized: return "SMB 用户名或密码不正确"
        case .notFound: return "SMB 共享或路径不存在"
        case .failure(let message): return "SMB 操作失败：\(message)"
        }
    }
}

/// SMB 适配层。默认构建走可编译占位；加入 AMSMB2 包后自动启用真实实现。
final class SMBClient {
    let serverURL: String
    let shareName: String
    let username: String
    let password: String
    let rootPath: String

    init(serverURL: String, shareName: String, username: String, password: String, rootPath: String = "/") throws {
        var raw = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("://") { raw = "smb://" + raw }
        guard let url = URL(string: raw), url.host != nil else { throw SMBError.invalidAddress }
        self.serverURL = raw
        self.shareName = shareName
        self.username = username
        self.password = password
        self.rootPath = rootPath.isEmpty ? "/" : rootPath
    }

#if canImport(AMSMB2)
    private func makeManager() throws -> SMBManager {
        guard let url = URL(string: serverURL) else { throw SMBError.invalidAddress }
        let credential = URLCredential(user: username, password: password, persistence: .forSession)
        return SMBManager(url: url, credential: credential)
    }

    private func withShare<T>(_ body: (SMBManager) async throws -> T) async throws -> T {
        let manager = try makeManager()
        do {
            try await manager.connectShare(name: shareName)
        } catch {
            throw mapError(error)
        }
        do {
            let value = try await body(manager)
            try? await manager.disconnectShare()
            return value
        } catch {
            try? await manager.disconnectShare()
            throw mapError(error)
        }
    }

    private func mapError(_ error: Error) -> Error {
        let ns = error as NSError
        // libsmb2 常见错误码：STATUS_LOGON_FAILURE / STATUS_ACCESS_DENIED / STATUS_OBJECT_NAME_NOT_FOUND
        if ns.domain == NSPOSIXErrorDomain {
            if ns.code == Int(EACCES) || ns.code == Int(EPERM) { return SMBError.unauthorized }
            if ns.code == Int(ENOENT) { return SMBError.notFound }
        }
        return SMBError.failure(error.localizedDescription)
    }

    func list(path: String) async throws -> [RemoteEntry] {
        try await withShare { manager in
            let entries = try await manager.contentsOfDirectory(atPath: path)
            return entries.map { entry in
                let entryPath = path.hasSuffix("/") ? path + entry.name : path + "/" + entry.name
                return RemoteEntry(
                    name: entry.name,
                    path: entryPath,
                    isDirectory: entry.isDirectory,
                    size: entry.fileSize,
                    modified: entry.modificationDate,
                    contentType: nil
                )
            }
        }
    }

    func download(path: String) async throws -> Data {
        try await withShare { manager in
            try await manager.contents(atPath: path)
        }
    }
#else
    func list(path: String) async throws -> [RemoteEntry] {
        throw SMBError.unavailable
    }

    func download(path: String) async throws -> Data {
        throw SMBError.unavailable
    }
#endif

    func testConnection() async throws {
        _ = try await list(path: rootPath)
    }
}
