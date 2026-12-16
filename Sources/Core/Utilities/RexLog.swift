import Foundation
import UIKit

final class RexLog {
    static let shared = RexLog()

    private let lock = NSLock()
    private var entries: [String] = []
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private init() { }

    func info(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        let name = (file as NSString).lastPathComponent
        let lineText = "\(formatter.string(from: Date())) [\(name):\(line)] \(message)"
        lock.lock()
        entries.append(lineText)
        if entries.count > 800 { entries.removeFirst(entries.count - 800) }
        lock.unlock()
        if UserDefaults.standard.bool(forKey: "rex.diag.logging") {
            NSLog("[Rex] %@", lineText)
        }
    }

    func recent(limit: Int = 200) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(entries.suffix(limit))
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
    }
}

enum RexDiagnostics {
    static func summary() -> String {
        let device = UIDevice.current
        let systemVersion = device.systemVersion
        let model = device.model
        let appVersion = RexStore.appVersion
        let build = RexStore.buildNumber
        return """
        App: Rex \(appVersion) (\(build)) iOS 16 Rewrite
        iOS: \(systemVersion)
        Device: \(model) (\(device.identifierForVendor?.uuidString ?? "no-id"))
        Locale: \(Locale.current.identifier)
        """
    }
}
