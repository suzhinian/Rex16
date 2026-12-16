import SwiftUI
import UIKit

enum AppTab: Hashable {
    case home
    case library
    case me
}

struct RootView: View {
    @EnvironmentObject private var store: RexStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .home
    @State private var lockedEnvironment: EnvironmentProfile?

    var body: some View {
        ZStack {
            RexTheme.background.ignoresSafeArea()

            if store.settings.onboardingCompleted {
                mainTabs
            } else {
                OnboardingView()
            }

            if let environment = lockedEnvironment {
                EnvironmentLockView(environment: environment) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        lockedEnvironment = nil
                    }
                }
                .zIndex(10)
            }

            if let toast = store.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(RexTheme.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.black.opacity(0.85))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .stroke(Color.white.opacity(0.14), lineWidth: 0.5)
                        )
                        .padding(.bottom, 96)
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .zIndex(20)
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            checkEnvironmentLock()
        }
        .rexOnChange(of: scenePhase) { phase in
            switch phase {
            case .background:
                store.persist()
                scheduleBackgroundRefresh()
            case .active:
                checkEnvironmentLock()
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .rexOpenURL)) { notification in
            guard let url = notification.object as? URL else { return }
            handleIncomingURL(url)
        }
    }

    private var mainTabs: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                HomeView()
            }
            .tabItem {
                Label("发现", systemImage: "sparkles")
            }
            .tag(AppTab.home)

            NavigationStack {
                LibraryView()
            }
            .tabItem {
                Label("资源库", systemImage: "rectangle.stack")
            }
            .tag(AppTab.library)

            NavigationStack {
                MeView()
            }
            .tabItem {
                Label("我的", systemImage: "person.crop.circle")
            }
            .tag(AppTab.me)
        }
        .tint(RexTheme.accent)
    }

    private func checkEnvironmentLock() {
        guard store.settings.onboardingCompleted else {
            lockedEnvironment = nil
            return
        }
        if let env = store.activeEnvironment, env.lockType != .none {
            lockedEnvironment = env
        }
    }

    private func scheduleBackgroundRefresh() {
        (UIApplication.shared.delegate as? AppDelegate)?.scheduleRefresh()
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme == "rex" else { return }
        switch url.host {
        case "library":
            selectedTab = .library
        case "home":
            selectedTab = .home
        case "search":
            selectedTab = .library
            NotificationCenter.default.post(name: .rexOpenSearch, object: nil)
        case "me":
            selectedTab = .me
        default:
            store.toast("已打开链接：\(url.absoluteString)")
        }
    }
}

extension Notification.Name {
    static let rexOpenSearch = Notification.Name("tv.rexnow.rebuild.openSearch")
}
