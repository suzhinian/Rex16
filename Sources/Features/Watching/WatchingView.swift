import SwiftUI
import UserNotifications

struct WatchingView: View {
    @EnvironmentObject private var store: RexStore
    @State private var tab = 0
    @State private var notificationMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("追剧", selection: $tab) {
                Text("待看").tag(0)
                Text("日历").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if tab == 0 {
                watchlistContent
            } else {
                WatchCalendarView()
            }
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationTitle("待看与追剧")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    scheduleEpisodeNotifications()
                } label: {
                    Image(systemName: "bell.badge")
                }
            }
        }
        .alert("播出提醒", isPresented: Binding(
            get: { notificationMessage != nil },
            set: { if !$0 { notificationMessage = nil } }
        )) {
            Button("好", role: .cancel) { notificationMessage = nil }
        } message: {
            Text(notificationMessage ?? "")
        }
    }

    @ViewBuilder
    private var watchlistContent: some View {
        if store.watchlist.isEmpty {
            RexEmptyStateView(
                systemImage: "ticket",
                title: "待看票根还是空的",
                message: "在详情页点「待看」，想看的作品会收进这里。"
            )
            .padding(.top, 50)
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(store.watchlist) { entry in
                        WatchlistRow(entry: entry)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 32)
            }
        }
    }

    private func scheduleEpisodeNotifications() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
            DispatchQueue.main.async {
                if let error {
                    notificationMessage = "通知授权失败：\(error.localizedDescription)"
                    return
                }
                guard granted else {
                    notificationMessage = "请在系统设置中允许通知，才能收到剧集播出提醒。"
                    return
                }
                let entries = store.calendarEntries.filter { $0.airDate > Date() && $0.airDate.timeIntervalSinceNow < 60 * 60 * 24 * 30 }
                center.removePendingNotificationRequests(withIdentifiers: entries.map { "rex.episode.\($0.id)" })
                var scheduled = 0
                for entry in entries {
                    let fireDate = entry.airDate.addingTimeInterval(-3600)
                    guard fireDate > Date() else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = entry.seriesTitle
                    if let season = entry.seasonNumber, let episode = entry.episodeNumber {
                        content.subtitle = String(format: "S%02dE%02d 即将播出", season, episode)
                    }
                    content.body = "一小时后播出，记得回来观看。"
                    content.sound = .default
                    let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                    let request = UNNotificationRequest(identifier: "rex.episode.\(entry.id)", content: content, trigger: trigger)
                    center.add(request)
                    scheduled += 1
                }
                notificationMessage = scheduled > 0 ? "已为 \(scheduled) 个即将播出的剧集安排提前 1 小时提醒。" : "最近 30 天内没有需要提醒的播出日期。"
            }
        }
    }
}

private struct WatchlistRow: View {
    @EnvironmentObject private var store: RexStore
    let entry: WatchlistEntry

    private var progress: Double? {
        store.playbackRecord(for: entry.media.id)?.progress
    }

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink {
                DetailsView(item: entry.media)
            } label: {
                HStack(spacing: 12) {
                    PosterCard(
                        title: "",
                        imageURL: store.posterURL(for: entry.media),
                        progress: progress,
                        width: 68
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.media.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(RexTheme.textPrimary)
                            .lineLimit(2)
                        HStack(spacing: 6) {
                            Text(entry.media.kind.label)
                            if !entry.media.yearText.isEmpty {
                                Text("·")
                                Text(entry.media.yearText)
                            }
                            if !entry.media.ratingText.isEmpty {
                                Text("· ★ \(entry.media.ratingText)")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(RexTheme.textSecondary)
                        Text("加入于 \(entry.addedAt.rexRelativeText)")
                            .font(.caption2)
                            .foregroundStyle(RexTheme.textTertiary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)

            Button {
                store.removeFromWatchlist(itemID: entry.media.id)
                RexHaptics.light()
            } label: {
                Image(systemName: "bookmark.fill")
                    .foregroundStyle(RexTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(RexTheme.accent.opacity(0.14)))
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .rexCardBackground(cornerRadius: 14)
    }
}

struct WatchCalendarView: View {
    @EnvironmentObject private var store: RexStore
    @State private var monthOffset = 0
    @State private var selectedDate: Date = Calendar.current.startOfDay(for: Date())

    private let calendar = Calendar.current
    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]

    private var monthDate: Date {
        calendar.date(byAdding: .month, value: monthOffset, to: calendar.startOfDay(for: Date())) ?? Date()
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hans_CN")
        f.dateFormat = "yyyy 年 M 月"
        return f.string(from: monthDate)
    }

    private var daysInMonth: [Date?] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: monthDate),
              let monthFirstWeekday = calendar.dateComponents([.weekday], from: monthInterval.start).weekday else {
            return []
        }
        let firstOffset = (monthFirstWeekday + 5) % 7 // 周一为 0
        let dayCount = calendar.range(of: .day, in: .month, for: monthDate)?.count ?? 30
        var days: [Date?] = Array(repeating: nil, count: firstOffset)
        for day in 0..<dayCount {
            if let date = calendar.date(byAdding: .day, value: day, to: monthInterval.start) {
                days.append(date)
            }
        }
        return days
    }

    private func entries(on date: Date) -> [CalendarEntry] {
        store.calendarEntries.filter { calendar.isDate($0.airDate, inSameDayAs: date) }.sorted { $0.airDate < $1.airDate }
    }

    private var selectedEntries: [CalendarEntry] {
        entries(on: selectedDate)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                monthHeader
                weekdayHeader
                dayGrid
                selectedDaySection
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
    }

    private var monthHeader: some View {
        HStack {
            Button {
                monthOffset -= 1
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            Spacer()
            Text(monthTitle)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(RexTheme.textPrimary)
            Spacer()
            Button {
                monthOffset += 1
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
    }

    private var weekdayHeader: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(weekdays, id: \.self) { day in
                Text(day)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(RexTheme.textTertiary)
            }
        }
    }

    private var dayGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
            ForEach(daysInMonth.indices, id: \.self) { index in
                if let date = daysInMonth[index] {
                    dayCell(date)
                } else {
                    Color.clear.frame(height: 42)
                }
            }
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(date)
        let hasEntries = !entries(on: date).isEmpty
        let day = calendar.component(.day, from: date)
        return Button {
            selectedDate = calendar.startOfDay(for: date)
        } label: {
            VStack(spacing: 3) {
                Text("\(day)")
                    .font(.system(size: 14, weight: isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.black : (isToday ? RexTheme.accent : RexTheme.textPrimary))
                Circle()
                    .fill(hasEntries ? (isSelected ? Color.black : RexTheme.accent) : Color.clear)
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? RexTheme.accent : Color.white.opacity(0.04))
            )
        }
        .buttonStyle(.plain)
    }

    private var selectedDaySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(selectedDate.rexDayText) 的播出")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(RexTheme.textPrimary)

            if selectedEntries.isEmpty {
                Text("这一天没有待看剧集的播出安排。")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
            } else {
                ForEach(selectedEntries) { entry in
                    entryRow(entry)
                }
            }
        }
        .padding(.top, 6)
    }

    @ViewBuilder
    private func entryRow(_ entry: CalendarEntry) -> some View {
        let content = HStack(spacing: 12) {
            Text(entry.airDate.rexTimeText)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(RexTheme.accent)
                .frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.seriesTitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(RexTheme.textPrimary)
                    .lineLimit(1)
                if let season = entry.seasonNumber, let episode = entry.episodeNumber {
                    Text(String(format: "S%02dE%02d", season, episode))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(RexTheme.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if entry.isWatched {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(RexTheme.success)
            }
        }
        .padding(12)
        .rexCardBackground(cornerRadius: 12)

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
