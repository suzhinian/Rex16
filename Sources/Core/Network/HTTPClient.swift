import Foundation

struct HTTPResponse {
    let data: Data
    let response: HTTPURLResponse

    var statusCode: Int { response.statusCode }
    var isSuccess: Bool { (200..<300).contains(response.statusCode) }

    var text: String {
        String(data: data, encoding: .utf8) ?? ""
    }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw HTTPError.decoding(String(describing: error))
        }
    }
}

enum HTTPError: LocalizedError {
    case invalidURL(String)
    case transport(String)
    case status(Int, String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let value): return "地址无效：\(value)"
        case .transport(let message): return "网络请求失败：\(message)"
        case .status(let code, let body):
            let snippet = body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)
            return snippet.isEmpty ? "服务器返回 HTTP \(code)" : "服务器返回 HTTP \(code)：\(snippet)"
        case .decoding(let message): return "数据解析失败：\(message)"
        }
    }
}

final class HTTPClient {
    static let shared = HTTPClient()

    let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 180
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.httpAdditionalHeaders = ["User-Agent": "Rex/\(RexStore.appVersion) (iOS 16; Rewrite)"]
            self.session = URLSession(configuration: config)
        }
    }

    func send(
        method: String = "GET",
        url: URL,
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> HTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        if let timeout { request.timeoutInterval = timeout }
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw HTTPError.transport("响应不是 HTTP 响应")
            }
            return HTTPResponse(data: data, response: http)
        } catch let error as HTTPError {
            throw error
        } catch {
            throw HTTPError.transport(error.localizedDescription)
        }
    }

    func request<T: Decodable>(
        _ type: T.Type,
        method: String = "GET",
        url: URL,
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> T {
        let response = try await send(method: method, url: url, headers: headers, body: body)
        guard response.isSuccess else {
            throw HTTPError.status(response.statusCode, response.text)
        }
        return try response.decode(type)
    }

    func requireSuccess(_ response: HTTPResponse) throws {
        guard response.isSuccess else {
            throw HTTPError.status(response.statusCode, response.text)
        }
    }
}

extension URL {
    func appendingQueryItems(_ items: [(String, String?)]) -> URL {
        guard var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return self }
        var queryItems = components.queryItems ?? []
        for (name, value) in items {
            if let value, !value.isEmpty {
                queryItems.append(URLQueryItem(name: name, value: value))
            }
        }
        components.queryItems = queryItems
        return components.url ?? self
    }
}

enum JSONBody {
    static func data(_ object: Any) -> Data? {
        try? JSONSerialization.data(withJSONObject: object, options: [])
    }

    static func any(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }
}


extension HTTPClient {
    /// 用 HEAD 探测媒体地址是否可用，避免把 401/403/404 的地址交给 AVPlayer 长时间等待。
    func probe(url: URL, headers: [String: String] = [:], timeout: TimeInterval = 10) async -> (status: Int, contentType: String, contentLength: String, acceptRanges: String, error: String?, bodyPrefix: String) {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = timeout
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return (0, "", "", "", "非 HTTP 响应", "")
            }
            let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? ""
            let contentLength = http.value(forHTTPHeaderField: "Content-Length") ?? ""
            let acceptRanges = http.value(forHTTPHeaderField: "Accept-Ranges") ?? ""
            var bodyPrefix = ""
            if !(200..<400).contains(http.statusCode) {
                var getRequest = request
                getRequest.httpMethod = "GET"
                getRequest.setValue("bytes=0-255", forHTTPHeaderField: "Range")
                if let (bytes, _) = try? await session.bytes(for: getRequest) {
                    var data = Data()
                    var iterator = bytes.makeAsyncIterator()
                    do {
                        while data.count < 256 {
                            if let byte = try await iterator.next() {
                                data.append(byte)
                            } else {
                                break
                            }
                        }
                    } catch { }
                    bodyPrefix = String(data: data, encoding: .utf8)?
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .prefix(160).description ?? ""
                }
            }
            return (http.statusCode, contentType, contentLength, acceptRanges, nil, bodyPrefix)
        } catch {
            return (0, "", "", "", error.localizedDescription, "")
        }
    }
}
