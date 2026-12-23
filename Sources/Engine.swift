import Foundation
import WebKit

/// The catalog, the search and the audio lookup: the same js as in the Android app, in a page that
/// is never shown. Its network goes through the phone, so everything is fetched from this device.
@MainActor final class Engine: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = Engine()
    private var web: WKWebView?
    private var ready = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var calls: [Int: CheckedContinuation<JSON, Error>] = [:]
    private var tasks: [Int: Task<Void, Never>] = [:]
    private var serial = 0
    private var chunks: [String: Data] = [:]
    private let agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        return URLSession(configuration: c)
    }()

    func start() {
        guard web == nil, let file = Bundle.main.url(forResource: "engine", withExtension: "js"),
              let code = try? String(contentsOf: file, encoding: .utf8) else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        config.userContentController.add(self, name: "mef")
        config.userContentController.addUserScript(WKUserScript(source: """
        (()=>{const post=m=>window.webkit.messageHandlers.mef.postMessage(m);
        window.Native={ready(){post({k:"ready"})},authChanged(){},importProgress(){},
        chunk(key,data){post({k:"chunk",key,data});return true},reply(id,json){post({k:"reply",id,json})},
        cancel(id){post({k:"cancel",id})},request(id,json){post({k:"request",id,json})}};
        window.addEventListener("error",e=>post({k:"log",text:String(e.message)}));})();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        web = view
        // an https origin: crypto.subtle works only in a secure context
        view.loadHTMLString("<!doctype html><meta charset=\"utf-8\"><script type=\"module\">"
            + code.replacingOccurrences(of: "</script", with: "<\\/script") + "</script>", baseURL: URL(string: "https://engine.mefmajor.win/"))
    }

    // iOS may end the page's process when memory runs low: open calls fail and a fresh page starts
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        web = nil
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        let open = calls
        calls = [:]
        open.values.forEach { $0.resume(throwing: APIError(message: "Каталог перезапускается, попробуй ещё раз")) }
        start()
    }

    func call(_ name: String, _ args: [Any], timeout: Double = 90) async throws -> JSON {
        start()
        if !ready { await withCheckedContinuation { waiting.append($0) } }
        serial += 1
        let id = serial
        let argv = String(data: try JSONSerialization.data(withJSONObject: args), encoding: .utf8)!
        let limit = Task { [weak self] in
            try await Task.sleep(for: .seconds(timeout))
            self?.finish(id, .failure(APIError(message: "Каталог не ответил, попробуй ещё раз")))
        }
        defer { limit.cancel() }
        return try await withCheckedThrowingContinuation { c in
            calls[id] = c
            run("window.engineCall(\(id),\(quote(name)),\(quote(argv)))")
        }
    }

    private func finish(_ id: Int, _ result: Result<JSON, Error>) { calls.removeValue(forKey: id)?.resume(with: result) }
    private func run(_ js: String) { web?.evaluateJavaScript(js + ";0", completionHandler: nil) }
    private func quote(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        return String(String(data: d, encoding: .utf8)!.dropFirst().dropLast())
    }
    /// audio the engine had to assemble itself
    func takeFile(_ key: String) -> Data? { chunks.removeValue(forKey: key) }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let m = JSON(message.body)
        let id = m["id"].int
        switch m["k"].str {
        case "ready":
            ready = true
            waiting.forEach { $0.resume() }
            waiting = []
        case "reply":
            let r = JSON.parse(Data(m["json"].str.utf8))
            finish(id, r["ok"].bool ? .success(r["data"]) : .failure(APIError(status: r["error"]["status"].int, message: r["error"]["message"].str)))
        case "chunk":
            if let d = Data(base64Encoded: m["data"].str) { chunks[m["key"].str, default: Data()].append(d) }
        case "cancel": tasks.removeValue(forKey: id)?.cancel()
        case "request":
            let raw = m["json"].str
            tasks[id] = Task { [weak self] in
                guard let self else { return }
                let answer = await self.fetch(JSON.parse(Data(raw.utf8)))
                self.tasks[id] = nil
                if let d = try? JSONSerialization.data(withJSONObject: answer), let s = String(data: d, encoding: .utf8) {
                    self.run("window.networkResult?.(\(id),\(s))")
                }
            }
        default: print("engine:", m["text"].str)
        }
    }

    private static let allowed = ["tryliner.fun", "youtube.com", "googlevideo.com", "googleapis.com", "soundcloud.com", "sndcdn.com", "ytimg.com",
        "google.com", "r2.cloudflarestorage.com", "r2.dev", "spotify.com", "spotify.link", "spotifycdn.com", "scdn.co", "apple.com", "mzstatic.com",
        "deezer.com", "dzcdn.net", "youtu.be"]
    private static let dropped: Set<String> = ["host", "cookie", "connection", "content-length", "accept-encoding", "origin", "referer"]

    private func fetch(_ r: JSON) async -> [String: Any] {
        guard let url = URL(string: r["url"].str), url.scheme == "https", let host = url.host(),
              Engine.allowed.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return ["error": "Запрос отклонён"] }
        var q = URLRequest(url: url)
        q.httpMethod = r["method"].str.isEmpty ? "GET" : r["method"].str
        q.setValue(agent, forHTTPHeaderField: "User-Agent")
        for (name, value) in (r["headers"].raw as? [String: Any]) ?? [:] {
            let low = name.lowercased()
            if Engine.dropped.contains(low) { continue }
            q.setValue("\(value)", forHTTPHeaderField: low == "x-liner-user-agent" ? "User-Agent" : name)
        }
        if let origin = Engine.origin(url) {
            q.setValue(origin, forHTTPHeaderField: "Origin")
            q.setValue(origin + "/", forHTTPHeaderField: "Referer")
        }
        if r["body"].exists, q.httpMethod != "GET", q.httpMethod != "HEAD" { q.httpBody = Data(base64Encoded: r["body"].str) }
        do {
            let (data, response) = try await session.data(for: q)
            let http = response as? HTTPURLResponse
            var headers: [String: String] = [:]
            for (k, v) in http?.allHeaderFields ?? [:] {
                let name = "\(k)".lowercased()
                if name != "set-cookie" { headers[name] = "\(v)" }
            }
            return ["status": http?.statusCode ?? 0, "url": response.url?.absoluteString ?? url.absoluteString, "headers": headers, "body": data.base64EncodedString()]
        } catch { return ["error": "Ошибка сети"] }
    }

    static func origin(_ url: URL) -> String? {
        guard let host = url.host(), host.hasSuffix("youtube.com") || host.hasSuffix("googlevideo.com") else { return nil }
        return host == "www.youtube.com" ? "https://www.youtube.com" : "https://music.youtube.com"
    }

    // ---------- audio

    /// Finds a track's audio and saves it whole. `folder` gets "<name>.m4a" or "<name>.mp3".
    func download(_ track: Track, to folder: URL, name: String, progress: @escaping (Double) -> Void) async throws -> URL {
        let r = try await call("resolve", [track.body])
        let codec = r["codec"].str
        if codec.contains("opus") { throw APIError(message: "У этого трека нет формата для iPhone") }
        let file = folder.appending(path: name + (codec == "mp3" || r["mime"].str.contains("mpeg") ? ".mp3" : ".m4a"))
        let data: Data
        if !r["file"].str.isEmpty {
            guard let d = takeFile(r["file"].str) else { throw APIError(message: "Аудио пришло пустым") }
            data = d
        } else {
            guard let url = URL(string: r["url"].str) else { throw APIError(message: "Нет аудио для этого трека") }
            data = try await bytes(url, progress)
        }
        guard data.count > 16_000 else { throw APIError(message: "Аудио пришло пустым") }
        try data.write(to: file, options: .atomic)
        return file
    }

    /// long requests are slowed down by the source, pieces of 1 MB are not (AudioRangeSource on Android)
    private func bytes(_ url: URL, _ progress: (Double) -> Void) async throws -> Data {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        let total = Int(parts.queryItems?.first { $0.name == "clen" }?.value ?? "") ?? 0
        guard url.host()?.hasSuffix("googlevideo.com") == true, total > 0 else { return try await piece(url) }
        let items = parts.queryItems ?? []
        var out = Data(capacity: total)
        while out.count < total {
            try Task.checkCancellation()
            parts.queryItems = items + [URLQueryItem(name: "range", value: "\(out.count)-\(min(out.count + 1_048_576, total) - 1)")]
            let d = try await piece(parts.url!)
            if d.isEmpty { throw APIError(message: "Загрузка оборвалась") }
            out.append(d)
            progress(Double(out.count) / Double(total))
        }
        return out
    }
    private func piece(_ url: URL) async throws -> Data {
        var r = URLRequest(url: url)
        r.setValue(agent, forHTTPHeaderField: "User-Agent")
        if let origin = Engine.origin(url) { r.setValue(origin, forHTTPHeaderField: "Origin"); r.setValue(origin + "/", forHTTPHeaderField: "Referer") }
        let (d, response) = try await session.data(for: r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw APIError(status: status, message: "Источник не отдал аудио (\(status))") }
        return d
    }
}
