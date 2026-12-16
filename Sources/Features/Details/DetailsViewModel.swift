import Foundation
import Combine

final class DetailsViewModel: ObservableObject {
    @Published var item: MediaItem
    @Published var matchedLibraryItem: MediaItem?
    @Published var episodes: [MediaItem] = []
    @Published var seasons: [Int] = []
    @Published var tmdbEpisodes: [TMDBEpisode] = []
    @Published var tmdbSeasons: [TMDBSeason] = []
    @Published var related: [MediaItem] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    init(item: MediaItem) {
        self.item = item
    }

    var isFromModule: Bool {
        item.libraryID.hasPrefix("module:") || item.libraryID == "tmdb"
    }

    func load(item initialItem: MediaItem, store: RexStore) async {
        await MainActor.run {
            self.isLoading = true
            self.errorMessage = nil
        }
        var working = initialItem

        // 1. TMDB 元数据补全（模块条目或带 TMDB ID 的资源库条目）
        let apiKey = store.settings.tmdbAPIKey
        if let tmdbID = working.tmdbID, !apiKey.isEmpty {
            let mediaType = working.kind == .series ? "tv" : "movie"
            let client = TMDBClient(apiKey: apiKey, baseURL: store.settings.tmdbBaseURL)
            if let details = try? await client.details(mediaType: mediaType, id: tmdbID, language: store.settings.metadataLanguage) {
                await MainActor.run { self.tmdbSeasons = (details.seasons ?? []).filter { ($0.seasonNumber ?? 0) > 0 } }
                working.overview = details.overview ?? working.overview
                working.posterPath = details.posterPath ?? working.posterPath
                working.backdropPath = details.backdropPath ?? working.backdropPath
                working.rating = details.voteAverage ?? working.rating
                working.originalTitle = working.originalTitle ?? details.originalTitle ?? details.originalName
                working.year = details.resolvedYear ?? working.year
                if let genres = details.genres, !genres.isEmpty { working.genres = genres.map(\.name) }
                if working.duration == nil, let runtime = details.runtime { working.duration = TimeInterval(runtime * 60) }
                if let cast = details.credits?.cast, !cast.isEmpty {
                    working.people = cast.prefix(15).map {
                        Person(name: $0.name ?? "", role: "演员", character: $0.character, profilePath: $0.profilePath)
                    }
                }
            }
        }

        // 2. 在资源库中按标题匹配可播放条目
        let libraryCandidates = store.searchIndex(query: working.title)
        let matched: MediaItem?
        if working.kind == .series {
            matched = libraryCandidates.first { $0.kind == .series }
        } else {
            matched = libraryCandidates.first { $0.kind == .movie || $0.kind == .series } ?? libraryCandidates.first
        }

        await MainActor.run {
            self.item = working
            self.matchedLibraryItem = matched
        }

        // 3. 剧集列表
        if working.kind == .series, let series = matched, let library = store.library(id: series.libraryID) {
            if library.kind == .emby {
                do {
                    let remoteEpisodes = try await LibraryManager.shared.embyEpisodes(for: series, library: library)
                    store.upsert(items: remoteEpisodes)
                    await MainActor.run {
                        self.episodes = remoteEpisodes
                        self.seasons = Array(Set(remoteEpisodes.compactMap { $0.seasonNumber })).sorted()
                    }
                } catch {
                    await MainActor.run { self.errorMessage = error.localizedDescription }
                }
            } else {
                let stored = store.episodes(seriesID: series.id)
                await MainActor.run {
                    self.episodes = stored
                    self.seasons = Array(Set(stored.compactMap { $0.seasonNumber })).sorted()
                }
            }
        }

        // 4. 相关推荐（同资源库、题材相近）
        let relatedItems = store.items.filter { candidate in
            guard candidate.libraryID == working.libraryID,
                  candidate.id != working.id,
                  !candidate.isFolder,
                  candidate.kind != .episode,
                  candidate.kind != .folder else { return false }
            if working.genres.isEmpty { return false }
            return !Set(candidate.genres).isDisjoint(with: working.genres)
        }
        await MainActor.run {
            self.related = Array(relatedItems.prefix(12))
            self.isLoading = false
        }
    }

    func loadTMDBEpisodes(season: Int, store: RexStore) async {
        let apiKey = store.settings.tmdbAPIKey
        guard !apiKey.isEmpty else {
            await MainActor.run { self.tmdbEpisodes = [] }
            return
        }
        let client = TMDBClient(apiKey: apiKey, baseURL: store.settings.tmdbBaseURL)
        let episodes = (try? await client.season(tvID: item.tmdbID ?? 0, seasonNumber: season, language: store.settings.metadataLanguage)) ?? []
        await MainActor.run { self.tmdbEpisodes = episodes }
    }

    func playableTarget(store: RexStore) -> (item: MediaItem, library: Library)? {
        if let matched = matchedLibraryItem ?? store.item(id: item.id) {
            if matched.kind == .series {
                let all = episodes.isEmpty ? store.episodes(seriesID: matched.id) : episodes
                if let first = all.first, let library = store.library(id: first.libraryID) {
                    return (first, library)
                }
            } else if matched.isPlayable, let library = store.library(id: matched.libraryID) {
                return (matched, library)
            }
        }
        if item.isPlayable, let library = store.library(id: item.libraryID) {
            return (item, library)
        }
        return nil
    }

    func queue(for target: MediaItem, store: RexStore) -> [MediaItem] {
        if target.kind == .episode, let seriesID = target.seriesID {
            let all = episodes.isEmpty ? store.episodes(seriesID: seriesID) : episodes
            return all.filter { $0.isPlayable }
        }
        return []
    }
}
