import SwiftUI

struct ShelfItem: Identifiable {
    let item: MediaItem
    var progress: Double?
    var id: String { item.id }
}

struct HomeShelfRowView: View {
    let title: String
    var subtitle: String? = nil
    let items: [ShelfItem]
    var cardWidth: CGFloat = 128

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RexSectionHeader(title: title, subtitle: subtitle)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(items) { entry in
                        PosterCardLink(item: entry.item, progress: entry.progress, width: cardWidth)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

struct HomeShelfLoadingView: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RexSectionHeader(title: title)
            HStack(spacing: 10) {
                ProgressView()
                Text("正在加载模块内容…")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}

struct HomeShelfErrorView: View {
    let title: String
    let message: String
    var onRetry: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RexSectionHeader(title: title)
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
                if let onRetry {
                    Button("重试", action: onRetry)
                        .buttonStyle(RexSecondaryButtonStyle())
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .rexCardBackground(cornerRadius: 14)
            .padding(.horizontal, 16)
        }
    }
}

struct CalendarShelfView: View {
    @EnvironmentObject private var store: RexStore
    let title: String
    let entries: [CalendarEntry]

    private var upcoming: [CalendarEntry] {
        let now = Calendar.current.startOfDay(for: Date())
        return entries
            .filter { Calendar.current.startOfDay(for: $0.airDate) >= Calendar.current.date(byAdding: .day, value: -1, to: now)! }
            .sorted { $0.airDate < $1.airDate }
            .prefix(12)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RexSectionHeader(title: title)
            if upcoming.isEmpty {
                Text("待看剧集有播出日期后会显示在这里。")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(upcoming) { entry in
                            calendarCard(entry)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    @ViewBuilder
    private func calendarCard(_ entry: CalendarEntry) -> some View {
        let content = VStack(alignment: .leading, spacing: 6) {
            Text(entry.airDate.rexDayText)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(RexTheme.accent)
            Text(entry.seriesTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(RexTheme.textPrimary)
                .lineLimit(2)
            HStack(spacing: 6) {
                if let season = entry.seasonNumber, let episode = entry.episodeNumber {
                    Text(String(format: "S%02dE%02d", season, episode))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(RexTheme.textSecondary)
                }
                Text(entry.airDate.rexTimeText)
                    .font(.system(size: 11))
                    .foregroundStyle(RexTheme.textSecondary)
            }
            if entry.isWatched {
                RexChip(text: "已看")
            }
        }
        .padding(12)
        .frame(width: 168, alignment: .leading)
        .rexCardBackground(cornerRadius: 14)

        if let series = store.item(id: entry.seriesID) {
            NavigationLink {
                DetailsView(item: series)
            } label: {
                content
            }
            .buttonStyle(.plain)
        } else {
            content
        }
    }
}

struct AIDiscoverShelfView: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RexSectionHeader(title: title)
            NavigationLink {
                SearchView(initialQuery: "随便推荐一点", preferAIModule: true)
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(RexTheme.accent.opacity(0.18))
                            .frame(width: 52, height: 52)
                        Image(systemName: "sparkles")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(RexTheme.accent)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("用一句话描述想看的")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(RexTheme.textPrimary)
                        Text("例如「去年高分科幻片」「诺兰的电影」")
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(RexTheme.textTertiary)
                }
                .padding(14)
                .rexCardBackground(cornerRadius: 16)
                .padding(.horizontal, 16)
            }
            .buttonStyle(.plain)
        }
    }
}
