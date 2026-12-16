import Foundation
import Network
import Combine
import UIKit

struct HomeShareDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let endpoint: NWEndpoint
}

enum HomeShareError: LocalizedError {
    case notRunning
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notRunning: return "共享服务未启动"
        case .invalidResponse: return "共享设备返回的数据无效"
        }
    }
}

/// 通过 Bonjour（_rex-home._tcp）分享首页配置，不包含资源库与账号。
final class HomeSharingService: ObservableObject {
    static let shared = HomeSharingService()

    @Published private(set) var isRunning = false
    @Published private(set) var port: UInt16?
    @Published var lastError: String?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "tv.rexnow.rebuild.homeshare.server")
    private var payloadProvider: (() -> Data?)?

    private init() { }

    func start(serviceName: String, payloadProvider: @escaping () -> Data?) throws {
        stop()
        self.payloadProvider = payloadProvider
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let listener = try NWListener(using: parameters)
        let safeHost = UIDevice.current.name.replacingOccurrences(of: " ", with: "-")
        listener.service = NWListener.Service(name: "\(serviceName)-\(safeHost)", type: "_rex-home._tcp")
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .ready:
                    self?.isRunning = true
                    self?.port = listener.port?.rawValue
                    self?.lastError = nil
                case .failed(let error):
                    self?.isRunning = false
                    self?.lastError = error.localizedDescription
                    self?.listener?.cancel()
                    self?.listener = nil
                case .cancelled:
                    self?.isRunning = false
                default:
                    break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection: connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        port = nil
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, _, _ in
            guard let data, let request = String(data: data, encoding: .utf8), request.contains("\r\n\r\n") else {
                connection.cancel()
                return
            }
            let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let body: Data
            if path.hasPrefix("/home") {
                body = self?.payloadProvider?() ?? Data("{}".utf8)
            } else if path.hasPrefix("/health") {
                body = Data("ok".utf8)
            } else {
                body = Data("{}".utf8)
            }
            let contentType = path.hasPrefix("/health") ? "text/plain; charset=utf-8" : "application/json; charset=utf-8"
            let header = "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            var response = Data(header.utf8)
            response.append(body)
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    func makePayload(store: RexStore) -> Data? {
        let share = HomeSharePayload(
            name: store.activeHome.name,
            widgets: store.activeHome.widgets,
            moduleScripts: [:],
            creator: UIDevice.current.name
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(share)
    }
}

final class HomeShareBrowser: ObservableObject {
    @Published private(set) var devices: [HomeShareDevice] = []
    @Published var errorMessage: String?
    @Published private(set) var isBrowsing = false

    private var browser: NWBrowser?
    private let queue = DispatchQueue(label: "tv.rexnow.rebuild.homeshare.browser")

    func start() {
        stop()
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: "_rex-home._tcp", domain: nil), using: parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let mapped: [HomeShareDevice] = results.compactMap { result in
                switch result.endpoint {
                case .service(let name, _, _, _):
                    return HomeShareDevice(id: name, name: name, endpoint: result.endpoint)
                default:
                    return nil
                }
            }
            Task { @MainActor in
                self?.devices = mapped.sorted { $0.name < $1.name }
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .ready:
                    self?.isBrowsing = true
                    self?.errorMessage = nil
                case .failed(let error):
                    self?.isBrowsing = false
                    self?.errorMessage = error.localizedDescription
                case .cancelled:
                    self?.isBrowsing = false
                default:
                    break
                }
            }
        }
        browser.start(queue: queue)
        self.browser = browser
        isBrowsing = true
    }

    func stop() {
        browser?.cancel()
        browser = nil
        isBrowsing = false
    }

    func fetchPayload(from device: HomeShareDevice) async throws -> HomeSharePayload {
        let connection = NWConnection(to: device.endpoint, using: .tcp)
        connection.start(queue: queue)
        let request = "GET /home HTTP/1.1\r\nHost: rex\r\nConnection: close\r\n\r\n"
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            connection.send(content: Data(request.utf8), completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                connection.receive(minimumIncompleteLength: 1, maximumLength: 512 * 1024) { received, _, _, recvError in
                    if let recvError {
                        continuation.resume(throwing: recvError)
                    } else if let received {
                        continuation.resume(returning: received)
                    } else {
                        continuation.resume(throwing: HomeShareError.invalidResponse)
                    }
                    connection.cancel()
                }
            })
        }
        guard let text = String(data: data, encoding: .utf8),
              let range = text.range(of: "\r\n\r\n") else {
            throw HomeShareError.invalidResponse
        }
        let bodyString = String(text[range.upperBound...])
        guard let bodyData = bodyString.data(using: .utf8) else { throw HomeShareError.invalidResponse }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(HomeSharePayload.self, from: bodyData)
    }
}
