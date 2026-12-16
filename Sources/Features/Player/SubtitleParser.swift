import Foundation

struct SubtitleCue: Identifiable, Equatable {
    let id: String
    let start: TimeInterval
    let end: TimeInterval
    let text: String

    func contains(_ time: TimeInterval) -> Bool {
        time >= start && time <= end
    }
}

enum SubtitleParser {
    static func parse(data: Data, fileExtension: String) -> [SubtitleCue] {
        let text = decodeText(data) ?? ""
        guard !text.isEmpty else { return [] }
        switch fileExtension.lowercased() {
        case "srt": return parseSRT(text)
        case "vtt": return parseVTT(text)
        case "ass", "ssa": return parseASS(text)
        default:
            if text.contains("WEBVTT") { return parseVTT(text) }
            if text.contains("[Script Info]") || text.contains("Dialogue:") { return parseASS(text) }
            return parseSRT(text)
        }
    }

    static func decodeText(_ data: Data) -> String? {
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let utf16 = String(data: data, encoding: .utf16) { return utf16 }
        let gbEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let gb = String(data: data, encoding: gbEncoding) { return gb }
        return String(data: data, encoding: .isoLatin1)
    }

    // MARK: - 时间码

    /// 支持 00:00:01,000 / 00:00:01.000 / 00:01.000 / 0:00:01.00
    static func parseTimecode(_ raw: String) -> TimeInterval? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let parts = cleaned.split(separator: ":").map { String($0) }
        guard parts.count >= 2 && parts.count <= 3 else { return nil }
        var hours = 0.0
        var minutes = 0.0
        var seconds = 0.0
        if parts.count == 3 {
            hours = Double(parts[0].trimmingCharacters(in: .whitespaces)) ?? 0
            minutes = Double(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
            seconds = Double(parts[2].trimmingCharacters(in: .whitespaces)) ?? 0
        } else {
            minutes = Double(parts[0].trimmingCharacters(in: .whitespaces)) ?? 0
            seconds = Double(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
        }
        return hours * 3600 + minutes * 60 + seconds
    }

    private static func parseTimingLine(_ line: String) -> (TimeInterval, TimeInterval)? {
        guard line.contains("-->") else { return nil }
        let parts = line.components(separatedBy: "-->")
        guard parts.count >= 2 else { return nil }
        guard let start = parseTimecode(parts[0]) else { return nil }
        let endToken = parts[1].trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? parts[1]
        guard let end = parseTimecode(endToken), end >= start else { return nil }
        return (start, end)
    }

    // MARK: - SRT

    static func parseSRT(_ string: String) -> [SubtitleCue] {
        let normalized = string.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard !lines.isEmpty else { continue }
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }),
                  let (start, end) = parseTimingLine(lines[timingIndex]) else { continue }
            let textLines = Array(lines[(timingIndex + 1)...])
            let text = cleanSubtitleText(textLines.joined(separator: "\n"))
            if text.isEmpty { continue }
            cues.append(SubtitleCue(id: "srt-\(cues.count)-\(Int(start * 1000))", start: start, end: end, text: text))
        }
        return cues.sorted { $0.start < $1.start }
    }

    // MARK: - WebVTT

    static func parseVTT(_ string: String) -> [SubtitleCue] {
        let normalized = string.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard !lines.isEmpty else { continue }
            if lines[0].hasPrefix("NOTE") || lines[0].hasPrefix("STYLE") || lines[0].hasPrefix("WEBVTT") { continue }
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }),
                  let (start, end) = parseTimingLine(lines[timingIndex]) else { continue }
            let textLines = Array(lines[(timingIndex + 1)...])
            let text = cleanSubtitleText(textLines.joined(separator: "\n"))
            if text.isEmpty { continue }
            cues.append(SubtitleCue(id: "vtt-\(cues.count)-\(Int(start * 1000))", start: start, end: end, text: text))
        }
        return cues.sorted { $0.start < $1.start }
    }

    // MARK: - ASS / SSA

    static func parseASS(_ string: String) -> [SubtitleCue] {
        let normalized = string.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var cues: [SubtitleCue] = []
        var fields: [String] = []
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Format:") && fields.isEmpty && line.contains("Start") {
                let formatFields = line.dropFirst("Format:".count).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces)
                }
                fields = formatFields
                continue
            }
            guard line.hasPrefix("Dialogue:") else { continue }
            let payload = String(line.dropFirst("Dialogue:".count)).trimmingCharacters(in: .whitespaces)
            let parts = payload.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 10 else { continue }
            let startIndex = fields.firstIndex(of: "Start") ?? 1
            let endIndex = fields.firstIndex(of: "End") ?? 2
            let textIndex = min(9, parts.count - 1)
            guard parts.indices.contains(startIndex), parts.indices.contains(endIndex) else { continue }
            guard let start = parseTimecode(parts[startIndex]), let end = parseTimecode(parts[endIndex]), end >= start else { continue }
            let rawText = parts[textIndex]
                .replacingOccurrences(of: "\\N", with: "\n")
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\h", with: " ")
            let text = cleanSubtitleText(rawText)
            if text.isEmpty { continue }
            cues.append(SubtitleCue(id: "ass-\(cues.count)-\(Int(start * 1000))", start: start, end: end, text: text))
        }
        return cues.sorted { $0.start < $1.start }
    }

    // MARK: - 文本清理

    static func cleanSubtitleText(_ raw: String) -> String {
        var text = raw
        // ASS 覆写标签 {\an8} / {\pos(...)} 等
        text = text.replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression)
        // 简单 HTML 标签
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        text = text.replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: "&gt;", with: ">")
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    static func activeCue(in cues: [SubtitleCue], at time: TimeInterval) -> SubtitleCue? {
        // 二分查找最近开始的字幕，再回溯少量条目处理重叠
        guard !cues.isEmpty else { return nil }
        var low = 0
        var high = cues.count - 1
        var best = -1
        while low <= high {
            let mid = (low + high) / 2
            if cues[mid].start <= time {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard best >= 0 else { return nil }
        var index = best
        while index >= 0 {
            let cue = cues[index]
            if cue.contains(time) { return cue }
            if time - cue.start > 30 { break }
            index -= 1
        }
        return nil
    }
}
