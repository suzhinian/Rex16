import XCTest
@testable import Rex

final class SubtitleParserTests: XCTestCase {
    func testSRTParse() {
        let sample = """
        1
        00:00:01,000 --> 00:00:03,500
        你好，<i>世界</i>

        2
        00:00:04,000 --> 00:00:06,000
        第二句
        换行
        """
        let cues = SubtitleParser.parseSRT(sample)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].start, 1.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 3.5, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "你好，世界")
        XCTAssertEqual(cues[1].text, "第二句\n换行")
    }

    func testVTTParse() {
        let sample = """
        WEBVTT

        NOTE comment

        00:01.000 --> 00:04.000 align:middle
        Hello world
        """
        let cues = SubtitleParser.parseVTT(sample)
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].start, 1.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 4.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "Hello world")
    }

    func testASSParse() {
        let sample = """
        [Script Info]
        Title: test

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,{\\an8}顶部字幕\\N第二行
        Comment: 0,0:00:04.00,0:00:05.00,Default,,0,0,0,,忽略
        """
        let cues = SubtitleParser.parseASS(sample)
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].start, 1.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 3.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "顶部字幕\n第二行")
    }

    func testActiveCueLookup() {
        let cues = [
            SubtitleCue(id: "a", start: 1, end: 2, text: "A"),
            SubtitleCue(id: "b", start: 3, end: 5, text: "B"),
            SubtitleCue(id: "c", start: 6, end: 8, text: "C")
        ]
        XCTAssertEqual(SubtitleParser.activeCue(in: cues, at: 0.5)?.text, nil)
        XCTAssertEqual(SubtitleParser.activeCue(in: cues, at: 1.2)?.text, "A")
        XCTAssertEqual(SubtitleParser.activeCue(in: cues, at: 4.5)?.text, "B")
        XCTAssertEqual(SubtitleParser.activeCue(in: cues, at: 7.9)?.text, "C")
        XCTAssertEqual(SubtitleParser.activeCue(in: cues, at: 9.0)?.text, nil)
    }

    func testParseByExtension() {
        let srt = "1\n00:00:00,500 --> 00:00:01,500\nHi\n"
        let data = Data(srt.utf8)
        let cues = SubtitleParser.parse(data: data, fileExtension: "srt")
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].text, "Hi")
    }
}
