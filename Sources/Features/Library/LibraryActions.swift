import Foundation

enum LibraryActions {
    @MainActor
    static func scan(library: Library, store: RexStore) async {
        var current = store.library(id: library.id) ?? library
        current.status = .scanning
        current.lastError = nil
        store.updateLibrary(current)

        let credentials = store.credentials(for: current)
        do {
            let items = try await LibraryManager.shared.scan(library: current, credentials: credentials) { message in
                Task { @MainActor in
                    if var latest = store.library(id: current.id) {
                        latest.lastError = nil
                        latest.status = .scanning
                        store.updateLibrary(latest)
                    }
                    RexLog.shared.info(message)
                }
            }
            store.replaceItems(libraryID: current.id, with: items)
            var updated = store.library(id: current.id) ?? current
            updated.status = items.isEmpty ? .failed : .ready
            updated.lastScanAt = Date()
            updated.lastError = items.isEmpty ? "没有扫描到可播放的视频" : nil
            store.updateLibrary(updated)
            if items.isEmpty {
                store.toast("「\(current.name)」没有扫描到可播放的视频")
            } else {
                store.toast("「\(current.name)」扫描完成，共 \(store.library(id: current.id)?.itemCount ?? 0) 部作品")
            }
            RexHaptics.success()
        } catch {
            var updated = store.library(id: current.id) ?? current
            updated.status = .failed
            updated.lastError = error.localizedDescription
            store.updateLibrary(updated)
            store.toast(error.localizedDescription)
            RexHaptics.error()
        }
    }

    @MainActor
    static func reauthenticateEmby(library: Library, store: RexStore, username: String, password: String) async throws {
        let client = try await EmbyClient.authenticate(serverURL: library.serverURL, username: username, password: password)
        var credentials = store.credentials(for: library)
        credentials.username = username
        credentials.password = password
        credentials.token = client.token
        credentials.userID = client.userID
        store.saveCredentials(credentials, for: library)
        var updated = library
        updated.username = username
        updated.status = .idle
        updated.lastError = nil
        store.updateLibrary(updated)
    }

    @MainActor
    static func deleteLibrary(_ library: Library, store: RexStore) {
        store.deleteLibrary(id: library.id)
        store.toast("已删除资源库「\(library.name)」")
    }
}
