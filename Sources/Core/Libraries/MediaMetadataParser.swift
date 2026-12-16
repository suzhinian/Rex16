import Foundation

struct ParsedMediaInfo: Equatable {
    var title: String
    var year: Int?
    var season: Int?
    var episode: Int?
    var resolution: String?
    var hdr: String?

    var isEpisode: Bool { season != nil || episode != nil }
}

enum MediaMetadataParser {
    static let videoExtensions: Set<String> = [
        "mp4", "m4v", "mov", "mkv", "avi", "webm", "wmv", "flv",
        "ts", "m2ts", "mpg", "mpeg", "rmvb", "3gp", "vob"
    ]

    static let subtitleExtensions: Set<String> = ["srt", "ass", "ssa", "vtt", "sub", "smi"]

    private static let stopTokens: Set<String> = [
        "1080p", "720p", "2160p", "480p", "4k", "8k", "uhd",
        "bluray", "blu-ray", "bdrip", "brrip", "web-dl", "webdl", "webrip", "web",
        "hdrip", "dvdrip", "hdtv", "remux", "proper", "repack", "internal",
        "x264", "x265", "h264", "h265", "hevc", "avc", "xvid", "divx",
        "aac", "ac3", "eac3", "dts", "dtshd", "truehd", "atmos", "flac", "mp3",
        "10bit", "8bit", "hdr", "hdr10", "hdr10+", "dv", "dovi", "dolby", "hlg",
        "sdr", "imax", "extended", "uncut", "unrated"
    ]

    static func fileExtension(_ filename: String) -> String {
        (filename as NSString).pathExtension.lowercased()
    }

    static func parse(filename: String) -> ParsedMediaInfo {
        let stem = (filename as NSString).deletingPathExtension
        var working = stem

        // S01E02 / S01.E02 / S01 E02
        let seasonEpisodeRegex = try? NSRegularExpression(pattern: "(?i)(?:^|[^a-z0-9])s(\\d{1,2})[ ._-]*e(\\d{1,3})(?:[^0-9]|$)")
        var season: Int?
        var episode: Int?
        if let match = seasonEpisodeRegex?.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)) {
            if let sRange = Range(match.range(at: 1), in: working) { season = Int(working[sRange]) }
            if let eRange = Range(match.range(at: 2), in: working) { episode = Int(working[eRange]) }
            if let full = Range(match.range, in: working) {
                working = working.replacingCharacters(in: full, with: " ")
            }
        }

        // 1x02
        if season == nil && episode == nil {
            let xRegex = try? NSRegularExpression(pattern: "(?i)(?:^|[^a-z0-9])(\\d{1,2})x(\\d{1,3})(?:[^0-9]|$)")
            if let match = xRegex?.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)) {
                if let sRange = Range(match.range(at: 1), in: working) { season = Int(working[sRange]) }
                if let eRange = Range(match.range(at: 2), in: working) { episode = Int(working[eRange]) }
                if let full = Range(match.range, in: working) { working = working.replacingCharacters(in: full, with: " ") }
            }
        }

        // 第 N 季 / 第 N 集 / E03
        if season == nil {
            let cnSeason = try? NSRegularExpression(pattern: "第\\s*(\\d{1,2})\\s*季")
            if let match = cnSeason?.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)) {
                if let r = Range(match.range(at: 1), in: working) { season = Int(working[r]) }
                if let full = Range(match.range, in: working) { working = working.replacingCharacters(in: full, with: " ") }
            }
        }
        if episode == nil {
            let cnEpisode = try? NSRegularExpression(pattern: "第\\s*(\\d{1,3})\\s*[集话話]")
            if let match = cnEpisode?.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)) {
                if let r = Range(match.range(at: 1), in: working) { episode = Int(working[r]) }
                if let full = Range(match.range, in: working) { working = working.replacingCharacters(in: full, with: " ") }
            }
        }
        if episode == nil {
            let bareEpisode = try? NSRegularExpression(pattern: "(?i)(?:^|[^a-z0-9])e(\\d{1,3})(?:[^0-9]|$)")
            if let match = bareEpisode?.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)) {
                if let r = Range(match.range(at: 1), in: working) { episode = Int(working[r]) }
                if let full = Range(match.range, in: working) { working = working.replacingCharacters(in: full, with: " ") }
            }
        }

        // 年份：取括号内或独立出现的 19xx/20xx
        var year: Int?
        let yearRegex = try? NSRegularExpression(pattern: "(?:^|[^0-9])((?:19|20)\\d{2})(?:[^0-9]|$)")
        let matches = yearRegex?.matches(in: working, range: NSRange(working.startIndex..., in: working)) ?? []
        if let last = matches.last, let r = Range(last.range(at: 1), in: working) {
            year = Int(working[r])
            if let full = Range(last.range, in: working) {
                working = working.replacingCharacters(in: full, with: " ")
            }
        }

        let lower = working.lowercased()
        var resolution: String?
        if lower.contains("2160p") || lower.contains("4k") || lower.contains("uhd") {
            resolution = "4K"
        } else if lower.contains("1080p") {
            resolution = "1080P"
        } else if lower.contains("720p") {
            resolution = "720P"
        }

        var hdr: String?
        if lower.contains("dovi") || lower.contains("dolby vision") || lower.contains("dolbyvision") || lower.range(of: "(?i)(^|[^a-z])dv([^a-z]|$)", options: .regularExpression) != nil {
            hdr = "DV"
        } else if lower.contains("hdr10+") {
            hdr = "HDR10+"
        } else if lower.contains("hdr10") {
            hdr = "HDR10"
        } else if lower.contains("hdr") {
            hdr = "HDR"
        } else if lower.contains("hlg") {
            hdr = "HLG"
        }

        var title = cleanTitle(working)
        if title.isEmpty { title = stem }
        return ParsedMediaInfo(
            title: title,
            year: year,
            season: season,
            episode: episode,
            resolution: resolution,
            hdr: hdr
        )
    }

    private static func cleanTitle(_ raw: String) -> String {
        var text = raw
        // 去掉方括号/圆括号中的发布组、字幕组等信息
        text = text.replacingOccurrences(of: "[\\[【（(][^\\]】）)]*[\\]】）)]", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "[._]+", with: " ", options: .regularExpression)
        let tokens = text.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
        var kept: [String] = []
        for token in tokens {
            let normalized = token.trimmingCharacters(in: .punctuationCharacters).lowercased()
            if normalized.isEmpty { continue }
            if stopTokens.contains(normalized) { break }
            if normalized.hasSuffix("p") || normalized.hasSuffix("i") {
                let digits = normalized.dropLast()
                if Int(digits) != nil && digits.count >= 3 { break }
            }
            kept.append(token.trimmingCharacters(in: .punctuationCharacters))
        }
        return kept.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func formatSeasonEpisode(season: Int?, episode: Int?) -> String {
        switch (season, episode) {
        case let (s?, e?): return String(format: "S%02dE%02d", s, e)
        case let (s?, nil): return String(format: "S%02d", s)
        case let (nil, e?): return String(format: "E%02d", e)
        default: return ""
        }
    }
}
