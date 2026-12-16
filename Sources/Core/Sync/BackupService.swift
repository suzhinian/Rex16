import Foundation

struct BackupEnvelope: Codable {
    var manifest: BackupManifest
    var moduleScripts: [String: String] = [:]
}

enum BackupError: LocalizedError {
    case unreadable
    case invalidFormat
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadable: return "无法读取备份文件"
        case .invalidFormat: return "备份文件格式无效"
        case .writeFailed(let message): return "写入备份失败：\(message)"
        }
    }
}

final class BackupService {
    static let shared = BackupService()

    private init() { }

    func exportBackup(store: RexStore) throws -> URL {
        let manifest = store.exportBackup()
        var envelope = BackupEnvelope(manifest: manifest)
        for module in store.modules {
            if let script = ModuleManager.shared.scriptText(for: module) {
                envelope.moduleScripts[module.id] = script
            }
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(envelope)
        AppDatabase.prepareDirectories()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let name = "Rex-Backup-\(formatter.string(from: Date())).rexbackup"
        let url = AppDatabase.backupDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: [.atomic])
        } catch {
            throw BackupError.writeFailed(error.localizedDescription)
        }
        return url
    }

    func importBackup(from url: URL, store: RexStore, merge: Bool) throws -> BackupManifest {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { throw BackupError.unreadable }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let envelope = try? decoder.decode(BackupEnvelope.self, from: data) else {
            throw BackupError.invalidFormat
        }
        store.restoreBackup(envelope.manifest, merge: merge)
        for (moduleID, script) in envelope.moduleScripts {
            let safeID = moduleID.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
            let fileName = "restored-\(safeID).js"
            let target = AppDatabase.modulesDirectory.appendingPathComponent(fileName)
            try? script.write(to: target, atomically: true, encoding: .utf8)
            if let existing = store.module(id: moduleID) {
                var copy = existing
                copy.scriptFileName = fileName
                store.upsertModule(copy)
            }
        }
        return envelope.manifest
    }

    func backupFileList() -> [URL] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: AppDatabase.backupDirectory, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return []
        }
        return files
            .filter { $0.pathExtension == "rexbackup" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
    }
}
