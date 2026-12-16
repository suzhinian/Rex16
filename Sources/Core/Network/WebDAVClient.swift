import Foundation

struct RemoteEntry: Identifiable, Hashable {
    var id: String { path }
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modified: Date?
    let contentType: String?
}

private final class WebDAVPropfindParser: NSObject, XMLParserDelegate {
    struct RawEntry {
        var href: String = ""
        var displayName: String = ""
        var isDirectory: Bool = false
        var size: Int64 = 0
        var modified: Date?
        var contentType: String = ""
    }

    var entries: [RawEntry] = []
    private var current: RawEntry?
    private var textBuffer: String = ""
    private var inResponse = false

    private static let dateFormatters: [DateFormatter] = {
        let patterns = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        ]
        return patterns.map { pattern in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            f.dateFormat = pattern
            return f
        }
    }()

    private func localName(_ elementName: String) -> String {
        if let idx = elementName.lastIndex(of: ":") {
            return String(elementName[elementName.index(after: idx)...])
        }
        return elementName
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = localName(elementName)
        textBuffer = ""
        if name == "response" {
            current = RawEntry()
            inResponse = true
        } else if name == "collection", inResponse {
            current?.isDirectory = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = localName(elementName)
        let text = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if inResponse, var entry = current {
            switch name {
            case "href":
                entry.href = text
            case "displayname":
                entry.displayName = text
            case "getcontentlength":
                entry.size = Int64(text) ?? 0
            case "getlastmodified":
                entry.modified = Self.dateFormatters.compactMap { $0.date(from: text) }.first
            case "getcontenttype":
                entry.contentType = text
            case "response":
                if !entry.href.isEmpty {
                    entries.append(entry)
                }
                current = nil
                inResponse = false
            default:
                break
            }
            if name != "response" {
                current = entry
            }
        }
        textBuffer = ""
    }
}

enum WebDAVError: LocalizedError {
    case invalidServerURL
    case unauthorized
    case forbidden
    case notFound
    case badStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidServerURL: return "服务器地址无效"
        case .unauthorized: return "WebDAV 用户名或密码不正确"
        case .forbidden: return "服务器拒绝访问该 WebDAV 目录"
        case .notFound: return "WebDAV 目录不存在"
        case .badStatus(let code, let body):
            return body.isEmpty ? "WebDAV 返回 HTTP \(code)" : "WebDAV 返回 HTTP \(code)：\(body.prefix(120))"
        }
    }
}

final class WebDAVClient {
    let serverURL: URL
    let username: String
    let password: String

    init(serverURL: String, username: String, password: String) throws {
        var raw = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("://") {
            let lower = raw.lowercased()
            if lower.hasSuffix(":443") || lower.hasSuffix(":8443") {
                raw = "https://" + raw
            } else {
                raw = "http://" + raw
            }
        }
        guard var components = URLComponents(string: raw),
              let originalScheme = components.scheme?.lowercased(),
              ["http", "https"].contains(originalScheme),
              components.host != nil else {
            throw WebDAVError.invalidServerURL
        }
        if originalScheme == "http", components.port == 443 || components.port == 8443 {
            components.scheme = "https"
        }
        while components.path.hasSuffix("/") && components.path.count > 1 {
            components.path.removeLast()
        }
        guard let finalURL = components.url else { throw WebDAVError.invalidServerURL }
        self.serverURL = finalURL
        self.username = username
        self.password = password
    }

    var authorizationHeader: [String: String] {
        if username.isEmpty && password.isEmpty { return [:] }
        let token = Data("\(username):\(password)".utf8).base64EncodedString()
        return ["Authorization": "Basic \(token)"]
    }

    func url(forPath path: String) -> URL {
        let encodedPath = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        var components = URLComponents()
        components.scheme = serverURL.scheme
        components.host = serverURL.host
        components.port = serverURL.port
        components.percentEncodedPath = encodedPath
        return components.url ?? serverURL
    }

    func absolutePath(forHref href: String, relativeTo basePath: String) -> String {
        let decoded = href.removingPercentEncoding ?? href
        if decoded.hasPrefix("http://") || decoded.hasPrefix("https://"), let u = URL(string: decoded) {
            return u.path.isEmpty ? "/" : u.path
        }
        if decoded.hasPrefix("/") { return decoded }
        let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
        return prefix + decoded
    }

    private func propfindBody() -> Data {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:">
          <d:prop>
            <d:displayname/>
            <d:resourcetype/>
            <d:getcontentlength/>
            <d:getlastmodified/>
            <d:getcontenttype/>
          </d:prop>
        </d:propfind>
        """
        return Data(xml.utf8)
    }

    func list(path: String) async throws -> [RemoteEntry] {
        let basePath = path.isEmpty ? serverURL.path : path
        let target = url(forPath: basePath.isEmpty ? "/" : basePath)
        var headers = authorizationHeader
        headers["Depth"] = "1"
        headers["Content-Type"] = "application/xml; charset=utf-8"
        let response = try await HTTPClient.shared.send(
            method: "PROPFIND",
            url: target,
            headers: headers,
            body: propfindBody()
        )
        switch response.statusCode {
        case 207, 200:
            break
        case 401:
            throw WebDAVError.unauthorized
        case 403:
            throw WebDAVError.forbidden
        case 404:
            throw WebDAVError.notFound
        default:
            throw WebDAVError.badStatus(response.statusCode, response.text)
        }

        let parser = WebDAVPropfindParser()
        let xmlParser = XMLParser(data: response.data)
        xmlParser.delegate = parser
        xmlParser.parse()

        let normalizedBase = basePath.hasSuffix("/") ? basePath : basePath + "/"
        var result: [RemoteEntry] = []
        for raw in parser.entries {
            let path = absolutePath(forHref: raw.href, relativeTo: basePath)
            let normalizedPath = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
            let normalizedBaseWithoutSlash = normalizedBase.count > 1 && normalizedBase.hasSuffix("/") ? String(normalizedBase.dropLast()) : normalizedBase
            // 跳过目录自身
            if normalizedPath == normalizedBaseWithoutSlash { continue }
            let name: String
            if !raw.displayName.isEmpty {
                name = raw.displayName
            } else {
                name = (normalizedPath as NSString).lastPathComponent
            }
            if name.isEmpty { continue }
            result.append(RemoteEntry(
                name: name,
                path: normalizedPath,
                isDirectory: raw.isDirectory,
                size: raw.size,
                modified: raw.modified,
                contentType: raw.contentType.isEmpty ? nil : raw.contentType
            ))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func download(path: String) async throws -> Data {
        let response = try await HTTPClient.shared.send(url: url(forPath: path), headers: authorizationHeader)
        switch response.statusCode {
        case 200: return response.data
        case 401: throw WebDAVError.unauthorized
        case 403: throw WebDAVError.forbidden
        case 404: throw WebDAVError.notFound
        default: throw WebDAVError.badStatus(response.statusCode, response.text)
        }
    }

    func testConnection() async throws {
        _ = try await list(path: serverURL.path.isEmpty ? "/" : serverURL.path)
    }
}
