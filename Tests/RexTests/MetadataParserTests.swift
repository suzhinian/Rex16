import XCTest
@testable import Rex

final class MetadataParserTests: XCTestCase {
    func testMovieFile() {
        let info = MediaMetadataParser.parse(filename: "Dune.2021.2160p.WEB-DL.H265.DV.mkv")
        XCTAssertEqual(info.title, "Dune")
        XCTAssertEqual(info.year, 2021)
        XCTAssertEqual(info.resolution, "4K")
        XCTAssertEqual(info.hdr, "DV")
        XCTAssertNil(info.episode)
    }

    func testEpisodeFile() {
        let info = MediaMetadataParser.parse(filename: "权力的游戏.S01E02.1080p.mkv")
        XCTAssertEqual(info.title, "权力的游戏")
        XCTAssertEqual(info.season, 1)
        XCTAssertEqual(info.episode, 2)
        XCTAssertEqual(info.resolution, "1080P")
    }

    func testChineseEpisodeFile() {
        let info = MediaMetadataParser.parse(filename: "白夜追凶 第1季 第3集.mp4")
        XCTAssertEqual(info.title, "白夜追凶")
        XCTAssertEqual(info.season, 1)
        XCTAssertEqual(info.episode, 3)
    }

    func testReleaseGroupCleanup() {
        let info = MediaMetadataParser.parse(filename: "Inception (2010) [1080p BluRay x264]-RARBG.mkv")
        XCTAssertEqual(info.title, "Inception")
        XCTAssertEqual(info.year, 2010)
        XCTAssertEqual(info.resolution, "1080P")
    }

    func testHDR10Plus() {
        let info = MediaMetadataParser.parse(filename: "Movie.2023.2160p.HDR10+.mkv")
        XCTAssertEqual(info.hdr, "HDR10+")
    }

    func testFormatSeasonEpisode() {
        XCTAssertEqual(MediaMetadataParser.formatSeasonEpisode(season: 1, episode: 2), "S01E02")
        XCTAssertEqual(MediaMetadataParser.formatSeasonEpisode(season: 12, episode: nil), "S12")
        XCTAssertEqual(MediaMetadataParser.formatSeasonEpisode(season: nil, episode: 7), "E07")
    }
}
