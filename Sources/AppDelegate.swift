import UIKit
import AVFAudio
import BackgroundTasks
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let refreshTaskIdentifier = "tv.rexnow.app.rebuild.refresh"

    weak var store: RexStore?
    private var token: String = ""

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        configureAudioSession()
        registerBackgroundTasks()
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
        application.registerForRemoteNotifications()
        return true
    }

    func configure(store: RexStore) {
        self.store = store
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetooth])
            try session.setActive(true)
        } catch {
            RexLog.shared.info("audio session error: \(error.localizedDescription)")
        }
    }

    // MARK: - 后台刷新

    private func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskIdentifier, using: nil) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleRefresh(task: refreshTask)
        }
    }

    func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        request.earliestBeginDate = Date().addingTimeInterval(2 * 60 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            RexLog.shared.info("BGTask submit error: \(error.localizedDescription)")
        }
    }

    private func handleRefresh(task: BGAppRefreshTask) {
        scheduleRefresh()
        let currentStore = self.store
        let operation = Task {
            await ModuleManager.shared.bootstrapOfficialModules()
            if let currentStore {
                RexLog.shared.info("background refresh: libraries=\(currentStore.libraries.count) items=\(currentStore.items.count)")
            }
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = {
            operation.cancel()
        }
    }

    // MARK: - 推送

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        token = deviceToken.map { String(format: "%02x", $0) }.joined()
        RexLog.shared.info("APNs token received: \(token.prefix(12))…")
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        RexLog.shared.info("APNs registration failed: \(error.localizedDescription)")
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    // MARK: - URL Scheme

    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        NotificationCenter.default.post(name: .rexOpenURL, object: url)
        return true
    }
}

extension Notification.Name {
    static let rexOpenURL = Notification.Name("tv.rexnow.rebuild.openURL")
}
