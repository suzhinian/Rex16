import SwiftUI

struct PlayTarget: Identifiable {
    let item: MediaItem
    let library: Library
    let queue: [MediaItem]
    var id: String { item.id + library.id }
}

struct DetailsView: View {
    @EnvironmentObject private var store: RexStore
    @StateObject private var viewModel: DetailsViewModel

    @State private var selectedSeason: Int?
    @State private var playTarget: PlayTarget?
    @State private var showNotPlayableAlert = false
    @State private var isDownloading = false
    @State private var showAddLibrary = false

    init(item: MediaItem) {
        _viewModel = StateObject(wrappedValue: DetailsViewModel(item: item))
    }

    private var playableTarget: (item: MediaItem, library: Library)? {
        viewModel.playableTarget(store: store)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heroSection
                actionSection

                if let error = viewModel.errorMessage, !error.isEmpty {
                    RexBanner(text: error, style: .error)
                        .padding(.horizontal, 16)
                }

                if viewModel.isFromModule && viewModel.matchedLibraryItem == nil {
                    VStack(alignment: .leading, spacing: 10) {
                        RexBanner(
                            text: "模块只提供片单与元数据，播放需要先在「资源库」连接视频来源（本地文件夹、Emby、WebDAV、SMB、云盘）并扫描。匹配到视频后播放按钮会自动启用。",
                            style: .info
                        )
                        Button {
                            showAddLibrary = true
                        } label: {
                            Label("添加资源库", systemImage: "plus.circle")
                        }
                        .buttonStyle(RexSecondaryButtonStyle())
                    }
                    .padding(.horizontal, 16)
                }

                if let overview = viewModel.item.overview, !overview.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("简介")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(RexTheme.textPrimary)
                        Text(overview)
                            .font(.system(size: 14))
                            .foregroundStyle(RexTheme.textSecondary)
                            .lineSpacing(3)
                    }
                    .padding(.horizontal, 16)
                }

                if !viewModel.item.genres.isEmpty {
                    RexTagFlow(tags: viewModel.item.genres)
                }

                if !viewModel.item.people.isEmpty {
                    castSection
                }

                if viewModel.item.kind == .series {
                    episodesSection
                }

                if !viewModel.related.isEmpty {
                    HomeShelfRowView(title: "相关推荐", items: viewModel.related.map { ShelfItem(item: $0) })
                }

                technicalSection
            }
            .padding(.bottom, 36)
        }
        .background(RexTheme.background.ignoresSafeArea())
        .navigationTitle(viewModel.item.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: viewModel.item.id) {
            await viewModel.load(item: viewModel.item, store: store)
            if selectedSeason == nil {
                selectedSeason = viewModel.seasons.first ?? viewModel.tmdbSeasons.first?.seasonNumber
            }
        }
        .rexOnChange(of: selectedSeason) { newValue in
            guard let season = newValue, viewModel.episodes.isEmpty else { return }
            Task { await viewModel.loadTMDBEpisodes(season: season, store: store) }
        }
        .fullScreenCover(item: $playTarget) { target in
            PlayerView(item: target.item, library: target.library, queue: target.queue)
                .environmentObject(store)
        }
        .sheet(isPresented: $showAddLibrary) {
            AddLibraryView()
        }
        .alert("暂无可播放资源", isPresented: $showNotPlayableAlert) {
            Button("好", role: .cancel) { }
        } message: {
            Text("该作品还没有在已连接资源库中匹配到可播放文件。可以先加入待看，或到搜索页按标题查找。")
        }
    }

    // MARK: - 头部

    private var heroSection: some View {
        ZStack(alignment: .bottomLeading) {
            RexRemoteImage(url: store.backdropURL(for: viewModel.item), contentMode: .fill)
                .frame(height: 240)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(
                    LinearGradient(
                        colors: [.clear, RexTheme.background.opacity(0.96)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            HStack(alignment: .bottom, spacing: 14) {
                RexRemoteImage(url: store.posterURL(for: viewModel.item), contentMode: .fill)
                    .frame(width: 104, height: 156)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.5), radius: 10, x: 0, y: 4)

                VStack(alignment: .leading, spacing: 6) {
                    Text(viewModel.item.title)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(RexTheme.textPrimary)
                        .lineLimit(2)
                    if let original = viewModel.item.originalTitle, original != viewModel.item.title, !original.isEmpty {
                        Text(original)
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                            .lineLimit(1)
                    }
                    HStack(spacing: 8) {
                        if !viewModel.item.yearText.isEmpty {
                            Text(viewModel.item.yearText)
                        }
                        if !viewModel.item.ratingText.isEmpty {
                            Text("★ \(viewModel.item.ratingText)")
                                .foregroundStyle(RexTheme.accent)
                        }
                        Text(viewModel.item.kind.label)
                        if let duration = viewModel.item.duration, duration > 0 {
                            Text(viewModel.item.durationText)
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(RexTheme.textSecondary)

                    HStack(spacing: 6) {
                        if let resolution = viewModel.item.resolutionLabel, !resolution.isEmpty {
                            RexChip(text: resolution)
                        }
                        if let hdr = viewModel.item.hdrLabel, !hdr.isEmpty {
                            RexChip(text: hdr, tint: RexTheme.success)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    // MARK: - 操作

    private var actionSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    playTargetAction()
                } label: {
                    Label(playButtonTitle, systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(RexPrimaryButtonStyle(isEnabled: playableTarget != nil))
                .disabled(playableTarget == nil)

                Button {
                    store.toggleWatchlist(viewModel.item)
                    RexHaptics.light()
                } label: {
                    Image(systemName: store.isInWatchlist(viewModel.item.id) ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(store.isInWatchlist(viewModel.item.id) ? RexTheme.accent : RexTheme.textPrimary)
                        .frame(width: 44, height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.white.opacity(0.09))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.isInWatchlist(viewModel.item.id) ? "移出待看" : "添加到待看")

                if playableTarget != nil {
                    Button {
                        startDownload()
                    } label: {
                        if isDownloading {
                            ProgressView().frame(width: 44, height: 42)
                        } else {
                            Image(systemName: "arrow.down.circle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(RexTheme.textPrimary)
                                .frame(width: 44, height: 42)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.white.opacity(0.09))
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isDownloading)
                    .accessibilityLabel("下载到离线")
                }
            }

            if let record = playableTarget.flatMap({ store.playbackRecord(for: $0.item.id) }), record.isInProgress || record.watched {
                HStack(spacing: 8) {
                    if record.isInProgress {
                        RexProgressBar(progress: record.progress)
                            .frame(width: 80)
                        Text("已观看 \(Int(record.progress * 100))%")
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                    } else {
                        Text("已看完")
                            .font(.caption)
                            .foregroundStyle(RexTheme.success)
                    }
                    Spacer()
                    Button("清除进度") {
                        store.clearPlayback(itemID: record.itemID)
                        store.toast("已清除播放进度")
                    }
                    .font(.caption)
                    .foregroundStyle(RexTheme.textSecondary)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private var playButtonTitle: String {
        guard let target = playableTarget else { return "暂不可播放" }
        if let record = store.playbackRecord(for: target.item.id), record.isInProgress {
            return "继续播放"
        }
        return viewModel.item.kind == .series ? "播放第 1 集" : "播放"
    }

    // MARK: - 演员

    private var castSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            RexSectionHeader(title: "演员")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(viewModel.item.people.prefix(15)) { person in
                        VStack(spacing: 6) {
                            RexRemoteImage(url: store.personImageURL(path: person.profilePath), contentMode: .fill)
                                .frame(width: 64, height: 64)
                                .clipped()
                                .clipShape(Circle())
                            Text(person.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(RexTheme.textPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                            if let character = person.character, !character.isEmpty {
                                Text(character)
                                    .font(.system(size: 10))
                                    .foregroundStyle(RexTheme.textSecondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(width: 82)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - 剧集

    private var seasonNumbers: [Int] {
        if !viewModel.seasons.isEmpty { return viewModel.seasons }
        return viewModel.tmdbSeasons.compactMap { $0.seasonNumber }
    }

    private var displayedEpisodes: [MediaItem] {
        guard let selectedSeason else { return viewModel.episodes }
        let filtered = viewModel.episodes.filter { ($0.seasonNumber ?? 1) == selectedSeason }
        return filtered.isEmpty ? viewModel.episodes : filtered
    }

    @ViewBuilder
    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                RexSectionHeader(title: "剧集") {
                    if seasonNumbers.count > 1 {
                        Menu {
                            ForEach(seasonNumbers, id: \.self) { season in
                                Button("第 \(season) 季") {
                                    selectedSeason = season
                                }
                            }
                        } label: {
                            Text(selectedSeason.map { "第 \($0) 季" } ?? "选择季")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(RexTheme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(RexTheme.accent.opacity(0.14)))
                        }
                    }
                }
            }

            if !displayedEpisodes.isEmpty {
                VStack(spacing: 10) {
                    ForEach(displayedEpisodes) { episode in
                        episodeRow(episode)
                    }
                }
                .padding(.horizontal, 16)
            } else if !viewModel.tmdbEpisodes.isEmpty {
                VStack(spacing: 8) {
                    ForEach(viewModel.tmdbEpisodes, id: \.id) { episode in
                        HStack(alignment: .top, spacing: 10) {
                            Text(String(format: "S%02dE%02d", episode.seasonNumber ?? 0, episode.episodeNumber ?? 0))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(RexTheme.accent)
                                .frame(width: 58, alignment: .leading)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(episode.name ?? "第 \(episode.episodeNumber ?? 0) 集")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(RexTheme.textPrimary)
                                if let overview = episode.overview, !overview.isEmpty {
                                    Text(overview)
                                        .font(.caption)
                                        .foregroundStyle(RexTheme.textSecondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .rexCardBackground(cornerRadius: 12)
                    }
                }
                .padding(.horizontal, 16)
            } else {
                Text(viewModel.isLoading ? "正在加载剧集…" : "暂无剧集信息")
                    .font(.footnote)
                    .foregroundStyle(RexTheme.textSecondary)
                    .padding(.horizontal, 16)
            }
        }
    }

    private func episodeRow(_ episode: MediaItem) -> some View {
        let record = store.playbackRecord(for: episode.id)
        return Button {
            playEpisode(episode)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                    RexRemoteImage(url: store.backdropURL(for: episode), contentMode: .fill)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Image(systemName: "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(radius: 3)
                }
                .frame(width: 108, height: 62)
                .clipped()

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(String(format: "S%02dE%02d", episode.seasonNumber ?? 1, episode.episodeNumber ?? 0))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(RexTheme.accent)
                        Text(episode.title)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(RexTheme.textPrimary)
                            .lineLimit(1)
                    }
                    if let overview = episode.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.caption)
                            .foregroundStyle(RexTheme.textSecondary)
                            .lineLimit(2)
                    }
                    if let record {
                        if record.watched {
                            Label("已看完", systemImage: "checkmark.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(RexTheme.success)
                        } else if record.isInProgress {
                            RexProgressBar(progress: record.progress)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .rexCardBackground(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                store.markWatched(itemID: episode.id)
            } label: {
                Label("标记为已看", systemImage: "checkmark.circle")
            }
            Button {
                store.clearPlayback(itemID: episode.id)
            } label: {
                Label("清除播放进度", systemImage: "arrow.counterclockwise")
            }
        }
    }

    // MARK: - 技术信息

    private var technicalSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("信息")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(RexTheme.textPrimary)
            infoRow("来源", sourceDescription)
            if let ext = viewModel.item.fileExtension, !ext.isEmpty { infoRow("封装", ext.uppercased()) }
            if let res = viewModel.item.resolutionLabel, !res.isEmpty { infoRow("分辨率", res) }
            if let hdr = viewModel.item.hdrLabel, !hdr.isEmpty { infoRow("动态范围", hdr) }
            if let path = viewModel.item.remotePath, !path.isEmpty {
                infoRow("路径", path)
            }
            if let tmdb = viewModel.item.tmdbID {
                infoRow("TMDB", String(tmdb))
            }
        }
        .padding(.horizontal, 16)
    }

    private var sourceDescription: String {
        if viewModel.isFromModule {
            return "模块 · \(viewModel.item.metadataSource ?? "未知")"
        }
        if let library = store.library(id: viewModel.item.libraryID) {
            return library.kind.displayName + " · " + library.name
        }
        return viewModel.item.metadataSource ?? "资源库"
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.caption)
                .foregroundStyle(RexTheme.textTertiary)
                .frame(width: 56, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundStyle(RexTheme.textSecondary)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }

    // MARK: - 动作

    private func playTargetAction() {
        guard let target = playableTarget else {
            showNotPlayableAlert = true
            return
        }
        playTarget = PlayTarget(
            item: target.item,
            library: target.library,
            queue: viewModel.queue(for: target.item, store: store)
        )
    }

    private func playEpisode(_ episode: MediaItem) {
        guard let library = store.library(id: episode.libraryID) else {
            store.toast("资源库已不存在，请重新添加")
            return
        }
        playTarget = PlayTarget(
            item: episode,
            library: library,
            queue: viewModel.queue(for: episode, store: store)
        )
    }

    private func startDownload() {
        guard let target = playableTarget else { return }
        isDownloading = true
        var record = DownloadRecord(
            itemID: target.item.id,
            libraryID: target.library.id,
            title: target.item.title,
            localFileName: "",
            progress: 0.1,
            state: .downloading
        )
        store.upsertDownload(record)
        Task {
            do {
                let url = try await LibraryManager.shared.downloadToOffline(item: target.item, library: target.library)
                record.localFileName = url.lastPathComponent
                record.progress = 1
                record.state = .completed
                await MainActor.run {
                    store.upsertDownload(record)
                    isDownloading = false
                    store.toast("《\(target.item.title)》已下载到离线")
                }
            } catch {
                record.state = .failed
                record.errorMessage = error.localizedDescription
                await MainActor.run {
                    store.upsertDownload(record)
                    isDownloading = false
                    store.toast("下载失败：\(error.localizedDescription)")
                }
            }
        }
    }
}
