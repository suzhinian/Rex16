import Foundation

struct TMDBGenre: Codable, Hashable {
    var id: Int
    var name: String
}

struct TMDBMedia: Codable, Hashable {
    var id: Int
    var mediaType: String?
    var title: String?
    var name: String?
    var originalTitle: String?
    var originalName: String?
    var overview: String?
    var posterPath: String?
    var backdropPath: String?
    var voteAverage: Double?
    var voteCount: Int?
    var releaseDate: String?
    var firstAirDate: String?
    var genreIDs: [Int]?
    var genres: [TMDBGenre]?
    var runtime: Int?
    var episodeRunTime: [Int]?
    var popularity: Double?
    var status: String?
    var numberOfSeasons: Int?
    var numberOfEpisodes: Int?
    var seasons: [TMDBSeason]?
    var credits: TMDBCredits?
    var externalIDs: [String: String]?

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview, genres, runtime, popularity, status, seasons, credits
        case mediaType = "media_type"
        case originalTitle = "original_title"
        case originalName = "original_name"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case genreIDs = "genre_ids"
        case episodeRunTime = "episode_run_time"
        case numberOfSeasons = "number_of_seasons"
        case numberOfEpisodes = "number_of_episodes"
        case externalIDs = "external_ids"
    }

    var resolvedTitle: String {
        title ?? name ?? originalTitle ?? originalName ?? "未命名"
    }

    var resolvedMediaType: String {
        if let mediaType, mediaType == "tv" || mediaType == "movie" { return mediaType }
        if name != nil || firstAirDate != nil { return "tv" }
        return "movie"
    }

    var resolvedDate: String? {
        releaseDate ?? firstAirDate
    }

    var resolvedYear: Int? {
        guard let date = resolvedDate, date.count >= 4 else { return nil }
        return Int(date.prefix(4))
    }
}

struct TMDBSeason: Codable, Hashable {
    var id: Int?
    var name: String?
    var overview: String?
    var posterPath: String?
    var seasonNumber: Int?
    var episodeCount: Int?
    var airDate: String?

    enum CodingKeys: String, CodingKey {
        case id, name, overview
        case posterPath = "poster_path"
        case seasonNumber = "season_number"
        case episodeCount = "episode_count"
        case airDate = "air_date"
    }
}

struct TMDBEpisode: Codable, Hashable {
    var id: Int?
    var name: String?
    var overview: String?
    var stillPath: String?
    var episodeNumber: Int?
    var seasonNumber: Int?
    var airDate: String?
    var runtime: Int?
    var voteAverage: Double?

    enum CodingKeys: String, CodingKey {
        case id, name, overview, runtime
        case stillPath = "still_path"
        case episodeNumber = "episode_number"
        case seasonNumber = "season_number"
        case airDate = "air_date"
        case voteAverage = "vote_average"
    }
}

struct TMDBCastMember: Codable, Hashable {
    var id: Int?
    var name: String?
    var character: String?
    var profilePath: String?
    var order: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, character, order
        case profilePath = "profile_path"
    }
}

struct TMDBCrewMember: Codable, Hashable {
    var id: Int?
    var name: String?
    var job: String?
    var department: String?
    var profilePath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, job, department
        case profilePath = "profile_path"
    }
}

struct TMDBCredits: Codable, Hashable {
    var cast: [TMDBCastMember]?
    var crew: [TMDBCrewMember]?
}

struct TMDBSearchResponse: Codable {
    var page: Int?
    var results: [TMDBMedia]
    var totalPages: Int?
    var totalResults: Int?

    enum CodingKeys: String, CodingKey {
        case page, results
        case totalPages = "total_pages"
        case totalResults = "total_results"
    }
}

struct TMDBSeasonDetails: Codable {
    var episodes: [TMDBEpisode]?
}

enum TMDBError: LocalizedError {
    case missingKey
    case badStatus(Int, String)
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .missingKey: return "请先在设置中填写 TMDB API Key"
        case .badStatus(let code, let body):
            return body.isEmpty ? "TMDB 请求失败（HTTP \(code)）" : "TMDB 请求失败（HTTP \(code)）：\(body.prefix(120))"
        case .invalidURL: return "TMDB 请求地址无效"
        }
    }
}

final class TMDBClient {
    let apiKey: String
    let baseURL: URL

    init(apiKey: String, baseURL: String = "https://api.themoviedb.org/3") {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.baseURL = URL(string: normalized.isEmpty ? "https://api.themoviedb.org/3" : normalized)
            ?? URL(string: "https://api.themoviedb.org/3")!
    }

    static func imageURL(path: String?, size: String = "w500") -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http") { return URL(string: path) }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(path)")
    }

    private var authHeaders: [String: String] {
        if apiKey.hasPrefix("eyJ") {
            return ["Authorization": "Bearer \(apiKey)", "Accept": "application/json"]
        }
        return ["Accept": "application/json"]
    }

    private func makeURL(path: String, query: [(String, String?)] = []) throws -> URL {
        guard !apiKey.isEmpty else { throw TMDBError.missingKey }
        let url = baseURL.appendingPathComponent(path)
        var items = query
        if !apiKey.hasPrefix("eyJ") {
            items.append(("api_key", apiKey))
        }
        guard let finalURL = URL(string: url.absoluteString + "?" + items.compactMap { item -> String? in
            guard let value = item.1, !value.isEmpty else { return nil }
            let escaped = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
            return "\(item.0)=\(escaped)"
        }.joined(separator: "&")) else {
            throw TMDBError.invalidURL
        }
        return finalURL
    }

    private func get<T: Decodable>(_ type: T.Type, path: String, query: [(String, String?)] = []) async throws -> T {
        let url = try makeURL(path: path, query: query)
        let response = try await HTTPClient.shared.send(url: url, headers: authHeaders)
        guard response.isSuccess else {
            throw TMDBError.badStatus(response.statusCode, response.text)
        }
        return try response.decode(type)
    }

    func search(query: String, language: String = "zh-CN") async throws -> [TMDBMedia] {
        let payload = try await get(
            TMDBSearchResponse.self,
            path: "search/multi",
            query: [
                ("query", query),
                ("language", language),
                ("include_adult", "false"),
                ("page", "1")
            ]
        )
        return payload.results.filter { $0.resolvedMediaType == "movie" || $0.resolvedMediaType == "tv" }
    }

    func searchMovies(query: String, language: String = "zh-CN") async throws -> [TMDBMedia] {
        let payload = try await get(
            TMDBSearchResponse.self,
            path: "search/movie",
            query: [("query", query), ("language", language), ("include_adult", "false")]
        )
        return payload.results
    }

    func searchTV(query: String, language: String = "zh-CN") async throws -> [TMDBMedia] {
        let payload = try await get(
            TMDBSearchResponse.self,
            path: "search/tv",
            query: [("query", query), ("language", language), ("include_adult", "false")]
        )
        return payload.results
    }

    func trending(mediaType: String = "all", window: String = "week", language: String = "zh-CN") async throws -> [TMDBMedia] {
        let payload = try await get(
            TMDBSearchResponse.self,
            path: "trending/\(mediaType)/\(window)",
            query: [("language", language)]
        )
        return payload.results
    }

    func details(mediaType: String, id: Int, language: String = "zh-CN") async throws -> TMDBMedia {
        try await get(
            TMDBMedia.self,
            path: "\(mediaType)/\(id)",
            query: [
                ("language", language),
                ("append_to_response", "credits,external_ids")
            ]
        )
    }

    func season(tvID: Int, seasonNumber: Int, language: String = "zh-CN") async throws -> [TMDBEpisode] {
        let payload = try await get(
            TMDBSeasonDetails.self,
            path: "tv/\(tvID)/season/\(seasonNumber)",
            query: [("language", language)]
        )
        return payload.episodes ?? []
    }

    func toMediaItem(_ media: TMDBMedia, libraryID: String = "tmdb") -> MediaItem {
        let type = media.resolvedMediaType
        var item = MediaItem(
            id: "tmdb:\(type):\(media.id)",
            libraryID: libraryID,
            kind: type == "tv" ? .series : .movie,
            title: media.resolvedTitle,
            originalTitle: media.originalTitle ?? media.originalName,
            overview: media.overview,
            posterPath: media.posterPath,
            backdropPath: media.backdropPath,
            rating: media.voteAverage,
            year: media.resolvedYear,
            genres: media.genres?.map(\.name) ?? [],
            tmdbID: media.id,
            metadataSource: "tmdb",
            airDate: Self.date(from: media.resolvedDate)
        )
        if let runtime = media.runtime { item.duration = TimeInterval(runtime * 60) }
        if let seasons = media.seasons {
            item.people = []
            _ = seasons
        }
        if let cast = media.credits?.cast {
            item.people = cast.prefix(12).map {
                Person(name: $0.name ?? "", role: "演员", character: $0.character, profilePath: $0.profilePath)
            }
        }
        return item
    }

    static func date(from string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: string)
    }
}
