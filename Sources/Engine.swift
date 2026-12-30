import Foundation

/// The catalog, the search and the audio lookup: the same code as in the Android and Windows apps.
/// Its network goes through the phone, so everything is fetched from this device.
@MainActor final class Engine {
    static let shared = Engine()
    /// what the import of a playlist is doing
    var onProgress: (JSON) -> Void = { _ in }
    private(set) var build = 0
    private var script = Script()
    private var started = false
    private var ready = false
    private var calls: [Int: CheckedContinuation<JSON, Error>] = [:]
    private var serial = 0
    private var checked = Date.distantPast

    func start() {
        guard !started else { return }
        started = true
        run()
        Task {
            // YouTube's player and SoundCloud's key are ready before the first song asks for them
            if let took = try? await call("warm", []) { Log.add("warm: youtube \(took["youtube"].str), soundcloud \(took["soundcloud"].str)") }
            await update(swap: false)
        }
    }
    private func run() {
        let (code, build, own) = EngineUpdate.best(), born = Date.now, script = Script()
        self.build = build
        self.script.stop()
        self.script = script
        ready = false
        script.onReady = { Task { @MainActor in
            guard Engine.shared.script === script else { return }
            // a new engine knows nothing of the entrance to YouTube
            if let key = Keychain.youtube, let d = try? JSONSerialization.data(withJSONObject: [key]) { script.call(0, "youtubeSession", String(decoding: d, as: UTF8.self)) }
            Engine.shared.ready = true
            Log.add("engine \(build) ready in \(Int(Date.now.timeIntervalSince(born) * 1000)) ms")
        } }
        script.onReply = { id, json in
            let r = JSON.parse(Data(json.utf8))
            Task { @MainActor in
                if !r["ok"].bool { Log.add("catalog said: \(r["error"]["code"].str) \(r["error"]["message"].str)") }
                Engine.shared.finish(id, r["ok"].bool ? .success(r["data"]) : .failure(APIError.catalog(r["error"])))
            }
        }
        script.onProgress = { json in let p = JSON.parse(Data(json.utf8)); Task { @MainActor in Engine.shared.onProgress(p) } }
        script.start(code)
        if own { return }
        // downloaded code that does not start gives way to the code from the app
        Task {
            try? await Task.sleep(for: .seconds(12))
            if self.script === script, !ready { EngineUpdate.reject(build); run() }
        }
    }
    /// `swap`: something just failed, so new code starts at once, not on the next launch
    private func update(swap: Bool) async {
        guard Date.now.timeIntervalSince(checked) > 600 else { return }
        checked = .now
        if await EngineUpdate.fetch(newerThan: build), swap, calls.isEmpty { run() }
    }

    func call(_ name: String, _ args: [Any], timeout: Double = 90) async throws -> JSON {
        start()
        var waited = 0
        while !ready {
            if waited > 300 { throw APIError(message: tr("Каталог не запустился. Перезапусти приложение")) }
            waited += 1
            try await Task.sleep(for: .milliseconds(100))
        }
        serial += 1
        let id = serial
        let argv = String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        let limit = Task {
            try await Task.sleep(for: .seconds(timeout))
            finish(id, .failure(APIError(message: tr("Каталог не ответил, попробуй ещё раз"))))
        }
        defer { limit.cancel() }
        do {
            return try await withCheckedThrowingContinuation { c in
                calls[id] = c
                script.call(id, name, argv)
            }
        } catch {
            Log.add("\(name): \(error.localizedDescription)")
            Task { await update(swap: true) }
            throw error
        }
    }
    private func finish(_ id: Int, _ result: Result<JSON, Error>) { calls.removeValue(forKey: id)?.resume(with: result) }

    // ---------- audio

    enum Sound { case file(URL), stream(Stream) }
    /// The address of a track that came apart: a new one is asked for when the old one stops working,
    /// also after a change from Wi-Fi to the mobile network.
    private final class Address { var url: URL; var renewed = 0; init(_ url: URL) { self.url = url } }

    /// Finds the sound of a track. What can be played piece by piece comes as a stream.
    func open(_ track: Track, to folder: URL, name: String) async throws -> Sound {
        let born = Date.now
        let r = try await call("resolve", [track.body])
        Log.add("found \(track.id) in \(Int(Date.now.timeIntervalSince(born) * 1000)) ms, \(r["source"].str) \(r["codec"].str)")
        let codec = r["codec"].str
        if codec.contains("opus") { throw APIError(message: tr("У этого трека нет формата для iPhone")) }
        let mp3 = codec == "mp3" || r["mime"].str.contains("mpeg"), target = folder.appending(path: name + (mp3 ? ".mp3" : ".m4a"))
        if !r["file"].str.isEmpty {
            guard let d = script.takeFile(r["file"].str), d.count > 16_000 else { throw APIError(message: tr("Аудио пришло пустым")) }
            try await Engine.save(d, target)
            return .file(target)
        }
        guard let url = URL(string: r["url"].str) else { throw APIError(message: tr("Нет аудио для этого трека")) }
        let address = Address(url), size = Engine.length(url)
        if size > 0 {
            return .stream(try Stream(total: size, target: target) { range in try await Engine.shared.read(track, address, size, range) })
        }
        // other sources tell the size with the first piece
        var q = Net.request(url)
        q.setValue("bytes=0-\(Stream.first - 1)", forHTTPHeaderField: "Range")
        let (data, response) = try await Net.session.data(for: q)
        let http = response as? HTTPURLResponse
        guard let http, (200..<300).contains(http.statusCode) else { throw APIError(status: http?.statusCode ?? 0, message: tr("Источник не отдал аудио (\(http?.statusCode ?? 0))")) }
        let total = Int(http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last ?? "") ?? 0
        if http.statusCode == 206, total > data.count {
            return .stream(try Stream(total: total, target: target, seed: data) { range in try await Engine.shared.read(track, address, total, range) })
        }
        guard data.count > 16_000 else { throw APIError(message: tr("Аудио пришло пустым")) }
        try await Engine.save(data, target)
        return .file(target)
    }
    private static func save(_ d: Data, _ to: URL) async throws { try await Task.detached { try d.write(to: to, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }.value }
    private static func length(_ url: URL) -> Int {
        url.host()?.hasSuffix("googlevideo.com") == true ? Int(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "clen" }?.value ?? "") ?? 0 : 0
    }
    private func read(_ track: Track, _ address: Address, _ total: Int, _ range: Range<Int>) async throws -> Data {
        do { return try await part(address.url, range) }
        catch let e as APIError where [401, 403, 404, 410].contains(e.status) && address.renewed < 4 {
            address.renewed += 1
            Log.add("address of \(track.id) stopped working (\(e.status)), asking for a new one")
            let r = try await call("resolve", [track.body])
            guard let url = URL(string: r["url"].str), Engine.length(url) == total || Engine.length(url) == 0 else { throw e }
            address.url = url
            let data = try await part(url, range)
            address.renewed = 0
            return data
        }
    }
    private func part(_ url: URL, _ range: Range<Int>) async throws -> Data {
        var q = Net.request(url)
        if Engine.length(url) > 0 {
            // the signed address stays exactly as it came, only the range is added
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            parts.percentEncodedQuery = (parts.percentEncodedQuery ?? "") + "&range=\(range.lowerBound)-\(range.upperBound - 1)"
            q.url = parts.url
        } else { q.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range") }
        q.timeoutInterval = 15
        let (d, response) = try await Net.session.data(for: q)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw APIError(status: status, message: tr("Источник не отдал аудио (\(status))")) }
        guard status == 206 || d.count <= range.count else { return d.subdata(in: range.clamped(to: 0..<d.count)) }
        return d
    }

    /// Finds a track's audio and saves it whole. `folder` gets "<name>.m4a" or "<name>.mp3".
    func download(_ track: Track, to folder: URL, name: String, progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        do { return try await fetch(track, folder, name, progress) }
        catch let e as APIError where [403, 410].contains(e.status) {
            // the address went stale: a fresh one usually works
            try await Task.sleep(for: .seconds(1))
            return try await fetch(track, folder, name, progress)
        }
    }
    private func fetch(_ track: Track, _ folder: URL, _ name: String, _ progress: @MainActor (Double) -> Void) async throws -> URL {
        let r = try await call("resolve", [track.body])
        let codec = r["codec"].str
        if codec.contains("opus") { throw APIError(message: tr("У этого трека нет формата для iPhone")) }
        let file = folder.appending(path: name + (codec == "mp3" || r["mime"].str.contains("mpeg") ? ".mp3" : ".m4a"))
        let data: Data
        if !r["file"].str.isEmpty {
            guard let d = script.takeFile(r["file"].str) else { throw APIError(message: tr("Аудио пришло пустым")) }
            data = d
        } else {
            guard let url = URL(string: r["url"].str) else { throw APIError(message: tr("Нет аудио для этого трека")) }
            data = try await bytes(url, progress)
        }
        guard data.count > 16_000 else { throw APIError(message: tr("Аудио пришло пустым")) }
        try await Task.detached { try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }.value
        return file
    }

    /// long requests are slowed down by the source, pieces of 1 MB are not (AudioRangeSource on Android)
    private func bytes(_ url: URL, _ progress: @MainActor (Double) -> Void) async throws -> Data {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        let total = Int(parts.queryItems?.first { $0.name == "clen" }?.value ?? "") ?? 0
        guard url.host()?.hasSuffix("googlevideo.com") == true, total > 0 else { return try await piece(url) }
        // the signed address stays exactly as it came, only the range is added
        let signed = parts.percentEncodedQuery ?? ""
        var out = Data(capacity: total)
        while out.count < total {
            try Task.checkCancellation()
            parts.percentEncodedQuery = signed + "&range=\(out.count)-\(min(out.count + 1_048_576, total) - 1)"
            let d = try await piece(parts.url!)
            if d.isEmpty { throw APIError(message: tr("Загрузка оборвалась")) }
            out.append(d)
            progress(Double(out.count) / Double(total))
        }
        return out
    }
    private func piece(_ url: URL) async throws -> Data {
        var last: Error?
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(for: .seconds(attempt)) }
            do {
                let (d, response) = try await Net.session.data(for: Net.request(url))
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(status) else { throw APIError(status: status, message: tr("Источник не отдал аудио (\(status))")) }
                return d
            } catch let e as APIError where e.status < 500 { throw e }
            catch { try Task.checkCancellation(); last = error }
        }
        throw last ?? APIError(message: tr("Загрузка оборвалась"))
    }
}
