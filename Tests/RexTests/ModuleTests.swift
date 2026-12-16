import XCTest
@testable import Rex

final class ModuleTests: XCTestCase {
    func testDecodeModuleMetadata() throws {
        let json = """
        {
          "id": "rex.tmdb",
          "title": "Rex TMDB",
          "version": "1.2.4",
          "requiredVersion": "0.0.1",
          "description": "desc",
          "author": "Rex",
          "modules": [
            {
              "id": "nowPlaying",
              "title": "正在热映",
              "functionName": "nowPlaying",
              "params": [
                { "name": "type", "title": "接口", "type": "enumeration", "enumOptions": [ { "title": "电影", "value": "movie" } ] }
              ]
            }
          ],
          "search": { "title": "AI 搜索", "functionName": "nlSearch", "params": [ { "name": "keyword", "type": "input" } ] }
        }
        """
        let metadata = try JSONDecoder().decode(ModuleMetadata.self, from: Data(json.utf8))
        XCTAssertEqual(metadata.id, "rex.tmdb")
        XCTAssertEqual(metadata.modules?.first?.functionName, "nowPlaying")
        XCTAssertEqual(metadata.modules?.first?.params?.first?.enumOptions?.first?.value, "movie")
        XCTAssertEqual(metadata.search?.functionName, "nlSearch")
    }

    func testJavaScriptEngineRunsSyncBridgeFunction() async throws {
        let script = """
        WidgetMetadata = {
          id: "test.engine",
          title: "Test Engine",
          version: "1.0.0",
          modules: [
            { id: "hello", title: "Hello", functionName: "hello", params: [ { name: "keyword", title: "关键词", type: "input" } ] }
          ]
        };
        async function hello(params) {
          console.log("called hello", params.keyword);
          return [{ id: 1, type: "tmdb", title: "Hello " + (params.keyword || ""), mediaType: "movie" }];
        }
        """
        let engine = JSModuleEngine(
            apiKeyProvider: { "" },
            tmdbBaseProvider: { "https://api.themoviedb.org/3" }
        )
        let metadata = try await engine.loadMetadata(script: script)
        XCTAssertEqual(metadata.id, "test.engine")
        XCTAssertEqual(metadata.modules?.count, 1)

        let result = try await engine.call(script: script, functionName: "hello", params: ["keyword": "Rex"])
        let rows = result.value as? [[String: Any]]
        XCTAssertEqual(rows?.first?["title"] as? String, "Hello Rex")
        XCTAssertTrue(result.logs.contains { $0.contains("called hello") })
    }

    func testJavaScriptEngineReportsMissingFunction() async throws {
        let script = "WidgetMetadata = { id: 'test.missing', title: 'Missing' };"
        let engine = JSModuleEngine(apiKeyProvider: { "" }, tmdbBaseProvider: { "https://api.themoviedb.org/3" })
        do {
            _ = try await engine.call(script: script, functionName: "nope", params: [:])
            XCTFail("Expected missing function error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("nope") || error.localizedDescription.contains("缺少函数"))
        }
    }
}
