import Foundation
import CloudKit
import UIKit

enum CloudSyncError: LocalizedError {
    case disabled
    case accountUnavailable(String)
    case remoteMissing
    case badData

    var errorDescription: String? {
        switch self {
        case .disabled: return "iCloud 同步未开启"
        case .accountUnavailable(let message): return message
        case .remoteMissing: return "云端还没有可恢复的数据"
        case .badData: return "云端数据无法解析"
        }
    }
}

final class CloudSyncService {
    static let shared = CloudSyncService()

    private let container = CKContainer.default()
    private var database: CKDatabase { container.privateCloudDatabase }
    private let recordName = "RexSnapshot.current"
    private let lastSyncKey = "rex.icloud.lastSyncAt"

    private init() { }

    // MARK: - 状态

    func accountStatus() async throws -> CKAccountStatus {
        try await withCheckedThrowingContinuation { continuation in
            container.accountStatus { status, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: status)
                }
            }
        }
    }

    func ensureAvailable() async throws {
        let status = try await accountStatus()
        switch status {
        case .available: return
        case .noAccount: throw CloudSyncError.accountUnavailable("请先登录 iCloud")
        case .restricted: throw CloudSyncError.accountUnavailable("当前设备限制了 iCloud 访问")
        case .couldNotDetermine: throw CloudSyncError.accountUnavailable("无法确定 iCloud 账号状态")
        case .temporarilyUnavailable: throw CloudSyncError.accountUnavailable("iCloud 暂时不可用，请稍后重试")
        @unknown default: throw CloudSyncError.accountUnavailable("iCloud 状态异常")
        }
    }

    // MARK: - 同步

    func syncNow(store: RexStore) async throws -> String {
        guard store.settings.iCloudSyncEnabled, !store.settings.iCloudSyncPaused else {
            throw CloudSyncError.disabled
        }
        try await ensureAvailable()
        let lastSync = UserDefaults.standard.object(forKey: lastSyncKey) as? Date
        let remote = try await fetchRemote()

        let localDate = (try? AppDatabase.stateURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast

        if let remote {
            let remoteModified = remote.modifiedAt
            if remoteModified > localDate && (lastSync == nil || remoteModified > lastSync!) {
                try store.importSnapshotData(remote.data)
                UserDefaults.standard.set(Date(), forKey: lastSyncKey)
                return "已从 iCloud 合并最新数据"
            }
        }

        try await upload(store: store)
        UserDefaults.standard.set(Date(), forKey: lastSyncKey)
        return "本机数据已同步到 iCloud"
    }

    func uploadLocal(store: RexStore) async throws {
        try await ensureAvailable()
        try await upload(store: store)
        UserDefaults.standard.set(Date(), forKey: lastSyncKey)
    }

    func downloadRemote(store: RexStore) async throws {
        try await ensureAvailable()
        guard let remote = try await fetchRemote() else { throw CloudSyncError.remoteMissing }
        try store.importSnapshotData(remote.data)
        UserDefaults.standard.set(Date(), forKey: lastSyncKey)
    }

    func deleteRemote() async throws {
        try await ensureAvailable()
        let recordID = CKRecord.ID(recordName: recordName)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            database.delete(withRecordID: recordID) { _, error in
                if let error, (error as NSError).code != CKError.Code.unknownItem.rawValue {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
        UserDefaults.standard.removeObject(forKey: lastSyncKey)
    }

    private struct RemoteSnapshot {
        let data: Data
        let modifiedAt: Date
    }

    private func upload(store: RexStore) async throws {
        guard let data = store.exportSnapshotData() else { throw CloudSyncError.badData }
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("rex-icloud-\(UUID().uuidString).json")
        try data.write(to: tempURL, options: [.atomic])
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let recordID = CKRecord.ID(recordName: recordName)
        let record: CKRecord
        do {
            record = try await fetchRecord(recordID: recordID) ?? CKRecord(recordType: "RexSnapshot", recordID: recordID)
        } catch {
            record = CKRecord(recordType: "RexSnapshot", recordID: recordID)
        }
        record["asset"] = CKAsset(fileURL: tempURL)
        record["deviceID"] = UIDevice.current.identifierForVendor?.uuidString ?? "unknown"
        record["updatedAt"] = Date() as NSDate
        _ = try await save(record: record)
    }

    private func fetchRemote() async throws -> RemoteSnapshot? {
        let recordID = CKRecord.ID(recordName: recordName)
        guard let record = try await fetchRecord(recordID: recordID),
              let asset = record["asset"] as? CKAsset,
              let url = asset.fileURL,
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return RemoteSnapshot(data: data, modifiedAt: record.modificationDate ?? Date())
    }

    private func fetchRecord(recordID: CKRecord.ID) async throws -> CKRecord? {
        try await withCheckedThrowingContinuation { continuation in
            database.fetch(withRecordID: recordID) { record, error in
                if let error {
                    if (error as NSError).code == CKError.Code.unknownItem.rawValue {
                        continuation.resume(returning: nil)
                    } else {
                        continuation.resume(throwing: error)
                    }
                } else {
                    continuation.resume(returning: record)
                }
            }
        }
    }

    private func save(record: CKRecord) async throws -> CKRecord {
        try await withCheckedThrowingContinuation { continuation in
            database.save(record) { saved, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let saved {
                    continuation.resume(returning: saved)
                } else {
                    continuation.resume(throwing: CloudSyncError.badData)
                }
            }
        }
    }
}
