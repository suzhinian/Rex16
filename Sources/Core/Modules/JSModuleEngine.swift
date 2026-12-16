import Foundation
import JavaScriptCore

private final class LogBox {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        if lines.count < 200 { lines.append(String(line.prefix(600))) }
    }

    func snapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        lines.removeAll()
    }
}

enum ModuleEngineError: LocalizedError {
    case metadataMissing
    case metadataInvalid(String)
    case functionMissing(String)
    case scriptException(String)
    case timeout
    case invalidResult

    var errorDescription: String? {
        switch self {
        case .metadataMissing: return "脚本缺少 WidgetMetadata 定义"
        case .metadataInvalid(let message): return "模块元数据解析失败：\(message)"
        case .functionMissing(let name): return "模块缺少函数：\(name)"
        case .scriptException(let message): return "脚本执行出错：\(message)"
        case .timeout: return "模块执行超时或返回了未完成的异步结果"
        case .invalidResult: return "模块返回的数据无法解析"
        }
    }
}

/// 基于 JavaScriptCore 的模块执行引擎。
/// 模块脚本沿用原 App 的约定：全局 WidgetMetadata + Widget.http / Widget.tmdb，
/// 通过同步桥（后台线程阻塞等待 URLSession）实现 Promise，保证 await 正常解析。
final class JSModuleEngine {
    private let queue = DispatchQueue(label: "tv.rexnow.rebuild.module.engine", qos: .userInitiated)
    private let logBox = LogBox()
    private let apiKeyProvider: () -> String
    private let tmdbBaseProvider: () -> String

    init(apiKeyProvider: @escaping () -> String, tmdbBaseProvider: @escaping () -> String) {
        self.apiKeyProvider = apiKeyProvider
        self.tmdbBaseProvider = tmdbBaseProvider
    }

    // MARK: - 公共接口

    func loadMetadata(script: String) async throws -> ModuleMetadata {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let context = try self.makeContext()
                    self.evaluate(script, in: context)
                    let value = context.evaluateScript("typeof WidgetMetadata === 'undefined' ? null : JSON.stringify(WidgetMetadata)")
                    if let exception = context.exception {
                        throw ModuleEngineError.scriptException(exception.toString() ?? "unknown")
                    }
                    guard let json = value?.toString(), json != "null", let data = json.data(using: .utf8) else {
                        throw ModuleEngineError.metadataMissing
                    }
                    do {
                        let metadata = try JSONDecoder().decode(ModuleMetadata.self, from: data)
                        continuation.resume(returning: metadata)
                    } catch {
                        throw ModuleEngineError.metadataInvalid(error.localizedDescription)
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func call(script: String, functionName: String, params: [String: Any]) async throws -> (value: Any?, logs: [String]) {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.logBox.clear()
                do {
                    let context = try self.makeContext()
                    self.evaluate(script, in: context)
                    let paramsData = try JSONSerialization.data(withJSONObject: params, options: [.fragmentsAllowed])
                    let paramsJSON = String(data: paramsData, encoding: .utf8) ?? "{}"
                    let nameData = try JSONSerialization.data(withJSONObject: [functionName], options: [])
                    let nameArray = String(data: nameData, encoding: .utf8) ?? "[\"\"]"
                    let nameJSON = String(nameArray.dropFirst().dropLast())

                    let prelude = """
                    globalThis.__rexResult = undefined;
                    globalThis.__rexError = undefined;
                    (function () {
                      try {
                        var __rexName = \(nameJSON);
                        var __rexParams = \(paramsJSON);
                        var __rexFn = globalThis[__rexName];
                        if (typeof __rexFn !== 'function') {
                          throw new Error('模块缺少函数: ' + __rexName);
                        }
                        Promise.resolve(__rexFn(__rexParams)).then(function (r) {
                          globalThis.__rexResult = JSON.stringify(r === undefined ? null : r);
                        }).catch(function (e) {
                          globalThis.__rexError = String((e && (e.stack || e.message)) || e);
                        });
                      } catch (e) {
                        globalThis.__rexError = String((e && (e.stack || e.message)) || e);
                      }
                    })();
                    """
                    self.evaluate(prelude, in: context)
                    // 再执行一次空脚本，驱动 JSCore 清空微任务队列
                    self.evaluate("void 0", in: context)

                    if let exception = context.exception {
                        throw ModuleEngineError.scriptException(exception.toString() ?? "unknown")
                    }

                    let errorValue = context.evaluateScript("globalThis.__rexError")
                    if let errorString = errorValue?.toString(), !(errorValue?.isUndefined ?? true), errorString != "undefined" {
                        throw ModuleEngineError.scriptException(errorString)
                    }
                    let resultValue = context.evaluateScript("globalThis.__rexResult")
                    guard let resultValue, !resultValue.isUndefined, !resultValue.isNull else {
                        throw ModuleEngineError.timeout
                    }
                    let resultString = resultValue.toString() ?? "null"
                    let parsed: Any?
                    if let data = resultString.data(using: .utf8) {
                        parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                    } else {
                        parsed = nil
                    }
                    let logs = self.logBox.snapshot()
                    continuation.resume(returning: (parsed ?? resultString, logs))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - 上下文

    private func evaluate(_ script: String, in context: JSContext) {
        context.evaluateScript(script)
    }

    private func makeContext() throws -> JSContext {
        guard let context = JSContext() else {
            throw ModuleEngineError.scriptException("无法创建 JavaScript 上下文")
        }
        context.exceptionHandler = { _, exception in
            if let exception {
                NSLog("[RexModule] JS exception: \(exception.toString() ?? "")")
            }
        }

        let logBox = self.logBox
        let logBlock: @convention(block) (String) -> Void = { line in
            logBox.append(line)
        }
        context.setObject(unsafeBitCast(logBlock, to: AnyObject.self), forKeyedSubscript: "__rexLog" as NSString)

        let httpBlock: @convention(block) (String, String, String) -> String = { method, url, options in
            return JSModuleEngine.handleHTTP(method: method, urlString: url, optionsJSON: options)
        }
        context.setObject(unsafeBitCast(httpBlock, to: AnyObject.self), forKeyedSubscript: "__rexHTTP" as NSString)

        let apiKeyProvider = self.apiKeyProvider
        let tmdbBaseProvider = self.tmdbBaseProvider
        let tmdbBlock: @convention(block) (String, String) -> String = { api, options in
            return JSModuleEngine.handleTMDB(
                api: api,
                optionsJSON: options,
                apiKey: apiKeyProvider(),
                baseURL: tmdbBaseProvider()
            )
        }
        context.setObject(unsafeBitCast(tmdbBlock, to: AnyObject.self), forKeyedSubscript: "__rexTMDB" as NSString)

        context.evaluateScript(Self.shimScript)
        return context
    }

    // MARK: - JS 垫片

    private static let shimScript = """
    function __rexParse(text) {
      try { return JSON.parse(text); } catch (e) { return text; }
    }
    var __rexLogs = [];
    var console = {
      log: function () {
        var parts = [];
        for (var i = 0; i < arguments.length; i++) {
          var a = arguments[i];
          try { parts.push(typeof a === 'string' ? a : JSON.stringify(a)); }
          catch (e) { parts.push(String(a)); }
        }
        __rexLog(String(parts.join(' ')));
      },
      error: function () { console.log.apply(console, arguments); },
      warn: function () { console.log.apply(console, arguments); }
    };
    function __rexNormRequest(url, options) {
      if (url && typeof url === 'object') {
        options = url;
        url = options.url || options.uri || '';
      } else {
        options = options || {};
      }
      return { url: String(url || ''), options: options };
    }
    var Widget = {
      http: {
        get: function (url, options) {
          var n = __rexNormRequest(url, options);
          var raw = __rexHTTP('GET', n.url, JSON.stringify(n.options));
          var r = JSON.parse(raw);
          if (r.error) { return Promise.reject(new Error(r.error)); }
          return Promise.resolve({ status: r.status, data: __rexParse(r.body), headers: r.headers || {} });
        },
        post: function (url, body, options) {
          var n = __rexNormRequest(url, options);
          if (arguments.length >= 2 && body !== undefined) { n.options.body = body; }
          var raw = __rexHTTP('POST', n.url, JSON.stringify(n.options));
          var r = JSON.parse(raw);
          if (r.error) { return Promise.reject(new Error(r.error)); }
          return Promise.resolve({ status: r.status, data: __rexParse(r.body), headers: r.headers || {} });
        },
        request: function (url, options) {
          var n = __rexNormRequest(url, options);
          var method = String(n.options.method || 'GET').toUpperCase();
          var raw = __rexHTTP(method, n.url, JSON.stringify(n.options));
          var r = JSON.parse(raw);
          if (r.error) { return Promise.reject(new Error(r.error)); }
          return Promise.resolve({ status: r.status, data: __rexParse(r.body), headers: r.headers || {} });
        },
        load: function (url, options) {
          var n = __rexNormRequest(url, options);
          var raw = __rexHTTP('GET', n.url, JSON.stringify(n.options));
          var r = JSON.parse(raw);
          if (r.error) { return Promise.reject(new Error(r.error)); }
          return Promise.resolve(__rexParse(r.body));
        }
      },
      tmdb: {
        get: function (api, options) {
          var raw = __rexTMDB(String(api), JSON.stringify(options || {}));
          var r = JSON.parse(raw);
          if (r.error) { return Promise.reject(new Error(r.error)); }
          return Promise.resolve(r.data);
        }
      }
    };
    """

    // MARK: - 同步网络桥

    private static func jsonString(_ object: Any) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: object, options: []),
           let string = String(data: data, encoding: .utf8) {
            return string
        }
        return "{\"error\":\"结果序列化失败\"}"
    }

    private static func errorString(_ message: String) -> String {
        jsonString(["error": message])
    }

    private static func syncRequest(method: String, url: URL, headers: [String: String], body: Data?) -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 25
        request.setValue("Rex/\(RexStore.appVersion) (iOS 16; Rewrite)", forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = body

        let semaphore = DispatchSemaphore(value: 0)
        var result: [String: Any] = ["error": "网络请求失败"]
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                result = ["error": error.localizedDescription]
                return
            }
            guard let http = response as? HTTPURLResponse else {
                result = ["error": "无效的 HTTP 响应"]
                return
            }
            var responseHeaders: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                responseHeaders["\(key)"] = "\(value)"
            }
            result = [
                "status": http.statusCode,
                "body": String(data: data ?? Data(), encoding: .utf8) ?? "",
                "headers": responseHeaders
            ]
        }
        task.resume()
        let waitResult = semaphore.wait(timeout: .now() + 40)
        if waitResult == .timedOut {
            task.cancel()
            return ["error": "请求超时"]
        }
        return result
    }

    private static func handleHTTP(method: String, urlString: String, optionsJSON: String) -> String {
        guard let url = URL(string: urlString) else { return errorString("URL 无效：\(urlString)") }
        var options: [String: Any] = [:]
        if let data = optionsJSON.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            options = parsed
        }

        var finalURL = url
        if let params = options["params"] as? [String: Any] {
            finalURL = url.appendingQueryItems(params.map { key, value -> (String, String?) in (key, "\(value)") })
        }
        if let query = options["query"] as? [String: Any] {
            finalURL = finalURL.appendingQueryItems(query.map { key, value -> (String, String?) in (key, "\(value)") })
        }

        var headers: [String: String] = [:]
        if let rawHeaders = options["headers"] as? [String: Any] {
            for (key, value) in rawHeaders { headers[key] = "\(value)" }
        }

        var bodyValue: Any?
        if let body = options["body"] {
            bodyValue = body
        } else if let dataValue = options["data"] {
            bodyValue = dataValue
        }
        var bodyData: Data?
        if let body = bodyValue {
            if let string = body as? String {
                bodyData = string.data(using: .utf8)
                if headers.keys.contains(where: { $0.lowercased() == "content-type" }) == false {
                    headers["Content-Type"] = "application/x-www-form-urlencoded"
                }
            } else if let data = try? JSONSerialization.data(withJSONObject: body, options: [.fragmentsAllowed]) {
                bodyData = data
                if headers.keys.contains(where: { $0.lowercased() == "content-type" }) == false {
                    headers["Content-Type"] = "application/json"
                }
            }
        }

        let result = syncRequest(method: method, url: finalURL, headers: headers, body: bodyData)
        return jsonString(result)
    }

    private static func handleTMDB(api: String, optionsJSON: String, apiKey: String, baseURL: String) -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return errorString("未配置 TMDB 密钥") }
        var options: [String: Any] = [:]
        if let data = optionsJSON.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            options = parsed
        }
        let base = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let apiPath = api.hasPrefix("/") ? String(api.dropFirst()) : api
        guard let url = URL(string: "\(base)/\(apiPath)") else { return errorString("TMDB 地址无效") }
        var finalURL = url
        if let params = options["params"] as? [String: Any] {
            var pairs: [(String, String?)] = params.map { (key, value) -> (String, String?) in (key, "\(value)") }
            if !key.hasPrefix("eyJ") {
                pairs.append(("api_key", key))
            }
            finalURL = url.appendingQueryItems(pairs)
        } else if !key.hasPrefix("eyJ") {
            finalURL = url.appendingQueryItems([("api_key", key)])
        }

        var headers = ["Accept": "application/json"]
        if key.hasPrefix("eyJ") { headers["Authorization"] = "Bearer \(key)" }

        let result = syncRequest(method: "GET", url: finalURL, headers: headers, body: nil)
        if let error = result["error"] as? String { return errorString(error) }
        guard let status = result["status"] as? Int else { return errorString("TMDB 请求失败") }
        let bodyString = result["body"] as? String ?? ""
        guard (200..<300).contains(status) else {
            return errorString("TMDB 请求失败（HTTP \(status)）")
        }
        if let data = bodyString.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            return jsonString(["data": parsed])
        }
        return errorString("TMDB 返回了无法解析的数据")
    }
}
