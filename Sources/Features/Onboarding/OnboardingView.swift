import SwiftUI

struct OnboardingPage: Identifiable {
    let id: Int
    let symbol: String
    let title: String
    let subtitle: String
    let bullets: [String]
}

struct OnboardingView: View {
    @EnvironmentObject private var store: RexStore
    @State private var page = 0

    private let pages: [OnboardingPage] = [
        OnboardingPage(
            id: 0,
            symbol: "ticket.fill",
            title: "一张票，收好想看的",
            subtitle: "在详情页加入待看，想看的作品随时都能回来。",
            bullets: ["待看票根集中管理", "支持剧集与电影", "独立首页也各自保留收藏"]
        ),
        OnboardingPage(
            id: 1,
            symbol: "rectangle.stack.badge.play",
            title: "连接你的所有资源",
            subtitle: "统一浏览 Emby、网盘、WebDAV、SMB 和本地媒体库。",
            bullets: ["Emby 媒体服务器", "WebDAV / SMB 网络共享", "115 云盘、光鸭云盘与本地文件夹"]
        ),
        OnboardingPage(
            id: 2,
            symbol: "square.grid.2x2.fill",
            title: "所有首页模块自由组合",
            subtitle: "所有首页模块都能自由组合，也可以直接滑动浏览。",
            bullets: ["官方 TMDB / 动漫 / AI 搜索模块", "继续观看与最近添加", "可导入第三方 JavaScript 模块"]
        ),
        OnboardingPage(
            id: 3,
            symbol: "calendar.badge.clock",
            title: "剧集进度落进日历",
            subtitle: "剧集进度和播出日期，会集中落进你的日历。",
            bullets: ["待看与追剧日历", "本地通知提醒", "多环境隔离观影记录"]
        )
    ]

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [RexTheme.background, Color(red: 0.10, green: 0.09, blue: 0.07), RexTheme.background],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Text("Rex")
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(RexTheme.accent)
                    Spacer()
                    Text("iOS 16 · 重写版")
                        .font(.caption)
                        .foregroundStyle(RexTheme.textSecondary)
                }
                .padding(.horizontal, 24)
                .padding(.top, 18)

                TabView(selection: $page) {
                    ForEach(pages) { item in
                        OnboardingPageView(page: item)
                            .tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .interactive))

                VStack(spacing: 10) {
                    Button(page == pages.count - 1 ? "开始使用" : "继续") {
                        if page < pages.count - 1 {
                            withAnimation { page += 1 }
                        } else {
                            finishOnboarding()
                        }
                    }
                    .buttonStyle(RexPrimaryButtonStyle())
                    .frame(maxWidth: .infinity)

                    Button("跳过引导") {
                        finishOnboarding()
                    }
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 18)
            }
        }
    }

    private func finishOnboarding() {
        RexHaptics.success()
        store.updateSettings { $0.onboardingCompleted = true }
    }
}

private struct OnboardingPageView: View {
    let page: OnboardingPage

    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 8)

            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [RexTheme.accent.opacity(0.28), RexTheme.accent.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 190, height: 190)
                Image(systemName: page.symbol)
                    .font(.system(size: 72, weight: .semibold))
                    .foregroundStyle(RexTheme.accent)
            }
            .padding(.bottom, 8)

            Text(page.title)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(RexTheme.textPrimary)
                .multilineTextAlignment(.center)

            Text(page.subtitle)
                .font(.system(size: 15))
                .foregroundStyle(RexTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            VStack(alignment: .leading, spacing: 10) {
                ForEach(page.bullets, id: \.self) { bullet in
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(RexTheme.accent)
                        Text(bullet)
                            .font(.system(size: 14))
                            .foregroundStyle(RexTheme.textPrimary)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 330)
            .rexCardBackground(cornerRadius: 16)

            Spacer(minLength: 16)
        }
        .padding(.horizontal, 16)
    }
}
