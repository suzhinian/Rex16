import Foundation
import UIKit

struct ModuleCallResult {
    let value: Any?
    let logs: [String]
}

private struct OfficialManifest: Codable {
    var title: String?
    var description: String?
    var icon: String?
    var widgets: [OfficialWidget]?
}

private struct OfficialWidget: Codable {
    var id: String
    var title: String
    var version: String?
    var requiredVersion: String?
    var description: String?
    var author: String?
    var url: String?
    var iconurl: String?
}

final class ModuleManager {
    static let shared = ModuleManager()

    private weak var store: RexStore?
    private let fm = FileManager.default

    private init() { }

    func attach(store: RexStore) {
        self.store = store
    }

    // MARK: - 官方模块引导

    func bootstrapOfficialModules(force: Bool = false) async {
        guard let store else { return }
        let hasOfficial = store.modules.contains { $0.isOfficial }
        if hasOfficial && !force && store.didBootstrapModules { return }
        store.didBootstrapModules = true

        guard let manifestURL = bundleResourceURL(name: "manifest", ext: "json", subdirectory: "OfficialModules"),
              let manifestData = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(OfficialManifest.self, from: manifestData) else {
            return
        }

        AppDatabase.prepareDirectories()
        for widget in manifest.widgets ?? [] {
            let fileName = (widget.url.map { ($0 as NSString).lastPathComponent }) ?? "\(widget.id).js"
            guard let sourceURL = bundleResourceURL(name: (fileName as NSString).deletingPathExtension, ext: "js", subdirectory: "OfficialModules") else {
                continue
            }
            let targetName = "official-\(fileName)"
            let targetURL = AppDatabase.modulesDirectory.appendingPathComponent(targetName)
            if let data = try? Data(contentsOf: sourceURL) {
                try? data.write(to: targetURL, options: [.atomic])
            }

            let existing = store.module(id: widget.id)
            if let existing, existing.version == widget.version, !force, existing.enabled, !existing.scriptFileName.isEmpty {
                continue
            }

            var metadata: ModuleMetadata?
            if let script = try? String(contentsOf: targetURL, encoding: .utf8) {
                metadata = try? await makeEngine(store: store).loadMetadata(script: script)
            }

            let module = InstalledModule(
                id: metadata?.id ?? widget.id,
                title: metadata?.title ?? widget.title,
                version: metadata?.version ?? widget.version,
                sourceURL: widget.url,
                scriptFileName: targetName,
                enabled: existing?.enabled ?? true,
                metadata: metadata,
                installedAt: existing?.installedAt ?? Date(),
                updatedAt: Date(),
                isOfficial: true,
                lastError: metadata == nil ? "模块元数据加载失败" : nil
            )
            store.upsertModule(module)
        }
        store.seedOfficialHomeWidgetsIfNeeded()
    }

    private func bundleResourceURL(name: String, ext: String, subdirectory: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: subdirectory) {
            return url
        }
        return Bundle.main.url(forResource: name, withExtension: ext)
    }

    // MARK: - 导入与管理

    func importModule(fromRemoteURL urlString: String) async throws -> InstalledModule {
        guard let store else { throw ModuleEngineError.scriptException("应用状态未初始化") }
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw ModuleEngineError.scriptException("模块地址无效")
        }
        let response = try await HTTPClient.shared.send(url: url)
        guard response.isSuccess else {
            throw HTTPError.status(response.statusCode, response.text)
        }
        return try await installModule(scriptData: response.data, sourceURL: urlString, suggestedName: url.lastPathComponent)
    }

    func importModule(fromFileURL fileURL: URL) async throws -> InstalledModule {
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: fileURL)
        return try await installModule(scriptData: data, sourceURL: nil, suggestedName: fileURL.lastPathComponent)
    }

    func installDownloadedScript(_ data: Data, sourceURL: String? = nil) async throws -> InstalledModule {
        try await installModule(scriptData: data, sourceURL: sourceURL, suggestedName: "imported.js")
    }

    private func installModule(scriptData: Data, sourceURL: String?, suggestedName: String) async throws -> InstalledModule {
        guard let store else { throw ModuleEngineError.scriptException("应用状态未初始化") }
        guard let script = String(data: scriptData, encoding: .utf8) else {
            throw ModuleEngineError.scriptException("模块文件不是有效的文本脚本")
        }
        let metadata = try await makeEngine(store: store).loadMetadata(script: script)
        let safeID = metadata.id.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        let fileName = "imported-\(safeID).js"
        let target = AppDatabase.modulesDirectory.appendingPathComponent(fileName)
        try scriptData.write(to: target, options: [.atomic])
        let module = InstalledModule(
            id: metadata.id,
            title: metadata.title,
            version: metadata.version,
            sourceURL: sourceURL,
            scriptFileName: fileName,
            enabled: true,
            metadata: metadata,
            updatedAt: Date(),
            isOfficial: false,
            lastError: nil
        )
        store.upsertModule(module)
        return module
    }

    func updateModule(_ module: InstalledModule) async throws -> InstalledModule {
        guard let store else { throw ModuleEngineError.scriptException("应用状态未初始化") }
        guard let sourceURL = module.sourceURL, !sourceURL.isEmpty, let url = URL(string: sourceURL) else {
            throw ModuleEngineError.scriptException("该模块没有远程更新地址")
        }
        let response = try await HTTPClient.shared.send(url: url)
        guard response.isSuccess else {
            throw HTTPError.status(response.statusCode, response.text)
        }
        guard let script = String(data: response.data, encoding: .utf8) else {
            throw ModuleEngineError.scriptException("模块文件不是有效的文本脚本")
        }
        let metadata = try await makeEngine(store: store).loadMetadata(script: script)
        try response.data.write(to: AppDatabase.modulesDirectory.appendingPathComponent(module.scriptFileName), options: [.atomic])
        var updated = module
        updated.metadata = metadata
        updated.title = metadata.title
        updated.version = metadata.version
        updated.updatedAt = Date()
        updated.lastError = nil
        store.upsertModule(updated)
        return updated
    }

    func remove(_ module: InstalledModule) {
        store?.removeModule(id: module.id)
        let url = AppDatabase.modulesDirectory.appendingPathComponent(module.scriptFileName)
        try? fm.removeItem(at: url)
    }

    func setEnabled(_ enabled: Bool, for module: InstalledModule) {
        var copy = module
        copy.enabled = enabled
        copy.updatedAt = Date()
        store?.upsertModule(copy)
    }

    // MARK: - 脚本读取

    func scriptText(for module: InstalledModule) -> String? {
        let local = AppDatabase.modulesDirectory.appendingPathComponent(module.scriptFileName)
        if let text = try? String(contentsOf: local, encoding: .utf8) { return text }
        if module.isOfficial, let sourceURL = module.sourceURL, let url = URL(string: sourceURL) {
            let name = (url.lastPathComponent as NSString).deletingPathExtension
            if let bundled = bundleResourceURL(name: name, ext: "js", subdirectory: "OfficialModules"),
               let text = try? String(contentsOf: bundled, encoding: .utf8) {
                try? text.write(to: local, atomically: true, encoding: .utf8)
                return text
            }
        }
        return nil
    }

    // MARK: - 执行

    private func makeEngine(store: RexStore) -> JSModuleEngine {
        let apiKey = store.settings.tmdbAPIKey
        let baseURL = store.settings.tmdbBaseURL
        return JSModuleEngine(
            apiKeyProvider: { apiKey },
            tmdbBaseProvider: { baseURL }
        )
    }

    func call(moduleID: String, functionName: String, params: [String: Any] = [:]) async throws -> ModuleCallResult {
        guard let store else { throw ModuleEngineError.scriptException("应用状态未初始化") }
        guard let module = store.module(id: moduleID) else {
            throw ModuleEngineError.scriptException("模块不存在：\(moduleID)")
        }
        guard module.enabled else {
            throw ModuleEngineError.scriptException("模块已禁用：\(module.title)")
        }
        guard let script = scriptText(for: module) else {
            throw ModuleEngineError.scriptException("找不到模块脚本文件")
        }
        let result = try await makeEngine(store: store).call(script: script, functionName: functionName, params: params)
        return ModuleCallResult(value: result.value, logs: result.logs)
    }

    func callFunction(moduleID: String, functionID: String, params: [String: Any] = [:]) async throws -> ModuleCallResult {
        guard let store else { throw ModuleEngineError.scriptException("应用状态未初始化") }
        guard let module = store.module(id: moduleID) else {
            throw ModuleEngineError.scriptException("模块不存在")
        }
        let functionName = module.metadata?.modules?.first(where: { $0.id == functionID || $0.functionName == functionID })?.functionName ?? functionID
        return try await call(moduleID: moduleID, functionName: functionName, params: params)
    }

    func searchAcrossModules(query: String, language: String) async -> [MediaItem] {
        guard let store else { return [] }
        var results: [MediaItem] = []
        for module in store.modules where module.enabled {
            guard let search = module.metadata?.search else { continue }
            var params: [String: Any] = [:]
            for param in search.params ?? [] {
                switch param.name {
                case "keyword", "query": params[param.name] = query
                case "language": params[param.name] = language
                case "userId", "user_id": params[param.name] = UIDevice.current.identifierForVendor?.uuidString ?? ""
                default:
                    if let value = param.value { params[param.name] = value }
                }
            }
            if let result = try? await call(moduleID: module.id, functionName: search.functionName, params: params) {
                results.append(contentsOf: mapModuleItems(result.value, moduleID: module.id))
            }
        }
        return results
    }

    // MARK: - 结果映射

    func describeRawShape(_ raw: Any?) -> String {
        guard let raw else { return "返回 null" }
        if raw is NSNull { return "返回 null" }
        if let string = raw as? String { return "返回字符串（长度 \(string.count)）" }
        if let array = raw as? [Any] { return "返回数组（\(array.count) 项）" }
        if let dict = raw as? [String: Any] {
            let keys = dict.keys.sorted().prefix(8).joined(separator: ", ")
            return "返回对象（键：\(keys)）"
        }
        return "返回类型 \(type(of: raw))"
    }

    func mapModuleItems(_ raw: Any?, moduleID: String) -> [MediaItem] {
        var value = raw
        if let string = raw as? String,
           let data = string.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            value = parsed
        }
        let dictionaries = Self.extractDictionaries(from: value, depth: 0)
        return dictionaries.map { mapModuleItem($0, moduleID: moduleID) }
    }

    /// 兼容模块返回的各种结构：数组、{results/items/data/list/videos/...}、嵌套对象里的字典数组。
    private static func extractDictionaries(from raw: Any?, depth: Int) -> [[String: Any]] {
        guard depth < 4, let raw else { return [] }
        if let array = raw as? [[String: Any]] {
            return array
        }
        if let anyArray = raw as? [Any] {
            let dicts = anyArray.compactMap { $0 as? [String: Any] }
            if !dicts.isEmpty { return dicts }
            for item in anyArray {
                let nested = extractDictionaries(from: item, depth: depth + 1)
                if !nested.isEmpty { return nested }
            }
            return []
        }
        guard let dict = raw as? [String: Any] else { return [] }
        let preferredKeys = ["results", "items", "data", "list", "videos", "records", "rows", "animes", "episodes", "listData", "contents", "posts"]
        for key in preferredKeys {
            if let value = dict[key] {
                let result = extractDictionaries(from: value, depth: depth + 1)
                if !result.isEmpty { return result }
            }
        }
        for (_, value) in dict {
            let result = extractDictionaries(from: value, depth: depth + 1)
            if !result.isEmpty { return result }
        }
        return []
    }

    func mapModuleItem(_ dict: [String: Any], moduleID: String) -> MediaItem {
        let idValue: String
        if let intID = dict["id"] as? Int { idValue = String(intID) }
        else if let stringID = dict["id"] as? String { idValue = stringID }
        else { idValue = UUID().uuidString }
        let title = (dict["title"] as? String) ?? (dict["name"] as? String) ?? "未命名"
        let overview = (dict["description"] as? String) ?? (dict["overview"] as? String)
        let mediaType = (dict["mediaType"] as? String) ?? (dict["media_type"] as? String) ?? "movie"
        let releaseDate = (dict["releaseDate"] as? String) ?? (dict["release_date"] as? String)
        let year = releaseDate.flatMap { Int($0.prefix(4)) }
        let ratingValue = (dict["rating"] as? Double) ?? (dict["vote_average"] as? Double) ?? (dict["rating"] as? NSNumber)?.doubleValue
        let genreTitle = (dict["genreTitle"] as? String) ?? (dict["genres"] as? String) ?? ""
        let genres = genreTitle.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let posterPath = (dict["posterPath"] as? String) ?? (dict["poster_path"] as? String)
        let backdropPath = (dict["backdropPath"] as? String) ?? (dict["backdrop_path"] as? String)
        let tmdbID: Int?
        if let t = dict["tmdbID"] as? Int { tmdbID = t }
        else if let idInt = dict["id"] as? Int, (dict["type"] as? String) == "tmdb" { tmdbID = idInt }
        else { tmdbID = nil }

        return MediaItem(
            id: "module:\(moduleID):\(mediaType):\(idValue)",
            libraryID: "module:\(moduleID)",
            kind: mediaType == "tv" ? .series : .movie,
            title: title,
            overview: overview,
            posterPath: posterPath,
            backdropPath: backdropPath,
            rating: ratingValue,
            year: year,
            genres: genres,
            tmdbID: tmdbID,
            metadataSource: moduleID,
            airDate: TMDBClient.date(from: releaseDate)
        )
    }
}
