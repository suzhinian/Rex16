import SwiftUI

@main
struct RexApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = RexStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(RexTheme.accent)
                .task {
                    appDelegate.configure(store: store)
                    ModuleManager.shared.attach(store: store)
                    await ModuleManager.shared.bootstrapOfficialModules()

                    if store.settings.iCloudSyncEnabled && !store.settings.iCloudSyncPaused {
                        do {
                            let message = try await CloudSyncService.shared.syncNow(store: store)
                            RexLog.shared.info("iCloud auto sync: \(message)")
                        } catch {
                            store.lastSyncError = error.localizedDescription
                            RexLog.shared.info("iCloud auto sync failed: \(error.localizedDescription)")
                        }
                    }
                }
        }
    }
}
