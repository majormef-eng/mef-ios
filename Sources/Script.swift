import CryptoKit
import Foundation
import JavaScriptCore

/// JavaScript inside the app, on a thread of its own. iOS lets it run while music plays with the
/// screen locked; a hidden web page would be put to sleep. The browser parts are in web/web.js.
final class Script: NSObject, @unchecked Sendable {
    /// set once before the code starts, called on the script's thread
    var onReady: () -> Void = {}
    var onReply: (Int, String) -> Void = { _, _ in }
    var onProgress: (String) -> Void = { _ in }
    private var stopped = false
    private var loop: CFRunLoop!
    private var context: JSContext!
    private var tasks: [Int: Task<Void, Never>] = [:]
    private let lock = NSLock()
    private var files: [String: Data] = [:]

    func start(_ code: String) {
        let up = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            loop = CFRunLoopGetCurrent()
            RunLoop.current.add(NSMachPort(), forMode: .default)
            up.signal()
            context = JSContext()
            context.exceptionHandler = { _, e in Log.add("js: \(e?.toString() ?? "") \(e?.objectForKeyedSubscript("stack")?.toString().prefix(300) ?? "")") }
            install()
            context.evaluateScript(code, withSourceURL: URL(string: "engine.js"))
            while !stopped { autoreleasepool { _ = RunLoop.current.run(mode: .default, before: .distantFuture) } }
            context = nil
        }
        // the parser of YouTube's player code goes deep: the usual half a megabyte is not enough
        thread.stackSize = 16 << 20
        thread.qualityOfService = .userInitiated
        thread.name = "engine"
        thread.start()
        up.wait()
    }

    func stop() { guard loop != nil else { return }; perform { [self] in stopped = true; tasks.values.forEach { $0.cancel() } } }
    private func perform(_ run: @escaping () -> Void) {
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue, run)
        CFRunLoopWakeUp(loop)
    }
    func call(_ id: Int, _ name: String, _ args: String) {
        perform { [self] in _ = context.objectForKeyedSubscript("engineCall")?.call(withArguments: [id, name, args]) }
    }
    /// audio the engine had to assemble itself
    func takeFile(_ key: String) -> Data? { lock.withLock { files.removeValue(forKey: key) } }

    private func bytes(_ v: JSValue) -> Data {
        let c = v.context.jsGlobalContextRef
        guard v.isObject, let o = JSValueToObject(c, v.jsValueRef, nil) else { return Data() }
        let n = JSObjectGetTypedArrayByteLength(c, o, nil)
        guard n > 0, let p = JSObjectGetTypedArrayBytesPtr(c, o, nil) else { return Data() }
        return Data(bytes: p, count: n)
    }
    private func array(_ d: Data) -> JSValue {
        let p = UnsafeMutableRawPointer.allocate(byteCount: max(1, d.count), alignment: 16)
        d.withUnsafeBytes { if let from = $0.baseAddress { p.copyMemory(from: from, byteCount: d.count) } }
        let o = JSObjectMakeTypedArrayWithBytesNoCopy(context.jsGlobalContextRef, kJSTypedArrayTypeUint8Array, p, d.count, { p, _ in p?.deallocate() }, nil, nil)
        return JSValue(jsValueRef: o, in: context)
    }

    private func install() {
        let host = JSValue(newObjectIn: context)!, native = JSValue(newObjectIn: context)!
        let log: @convention(block) (String) -> Void = { Log.add("js: " + $0) }
        let timer: @convention(block) (Int, Double) -> Void = { [unowned self] id, ms in
            let t = Timer(timeInterval: ms / 1000, repeats: false) { [unowned self] _ in _ = context.objectForKeyedSubscript("runTimer")?.call(withArguments: [id]) }
            RunLoop.current.add(t, forMode: .default)
        }
        let random: @convention(block) (Int) -> JSValue = { [unowned self] n in
            var g = SystemRandomNumberGenerator()
            return array(Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &g) }))
        }
        let digest: @convention(block) (String, JSValue) -> JSValue = { [unowned self] name, v in
            let d = bytes(v)
            return array(name == "SHA-1" ? Data(Insecure.SHA1.hash(data: d)) : name == "SHA-512" ? Data(SHA512.hash(data: d)) : Data(SHA256.hash(data: d)))
        }
        let hmac: @convention(block) (String, JSValue, JSValue) -> JSValue = { [unowned self] name, k, v in
            let key = SymmetricKey(data: bytes(k)), d = bytes(v)
            return array(name == "SHA-1" ? Data(HMAC<Insecure.SHA1>.authenticationCode(for: d, using: key)) : Data(HMAC<SHA256>.authenticationCode(for: d, using: key)))
        }
        let encode: @convention(block) (String) -> JSValue = { [unowned self] in array(Data($0.utf8)) }
        let decode: @convention(block) (JSValue) -> String = { [unowned self] in String(decoding: bytes($0), as: UTF8.self) }
        // what the engine wants to find again on the next start
        let shelf = URL.cachesDirectory.appending(path: "engine")
        try? FileManager.default.createDirectory(at: shelf, withIntermediateDirectories: true)
        func place(_ key: String) -> URL { shelf.appending(path: key.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? $0 : "_" }.map(String.init).joined()) }
        let load: @convention(block) (String) -> JSValue = { [unowned self] key in (try? Data(contentsOf: place(key))).map(array) ?? JSValue(nullIn: context) }
        let save: @convention(block) (String, JSValue) -> Void = { [unowned self] key, v in try? bytes(v).write(to: place(key), options: .atomic) }
        host.setObject(load, forKeyedSubscript: "load" as NSString)
        host.setObject(save, forKeyedSubscript: "save" as NSString)
        host.setObject(log, forKeyedSubscript: "log" as NSString)
        host.setObject(timer, forKeyedSubscript: "timer" as NSString)
        host.setObject(random, forKeyedSubscript: "random" as NSString)
        host.setObject(digest, forKeyedSubscript: "digest" as NSString)
        host.setObject(hmac, forKeyedSubscript: "hmac" as NSString)
        host.setObject(encode, forKeyedSubscript: "encode" as NSString)
        host.setObject(decode, forKeyedSubscript: "decode" as NSString)

        let ready: @convention(block) (JSValue) -> Void = { [unowned self] _ in onReady() }
        let nothing: @convention(block) (JSValue) -> Void = { _ in }
        let progress: @convention(block) (String) -> Void = { [unowned self] in onProgress($0) }
        let reply: @convention(block) (Int, String) -> Void = { [unowned self] in onReply($0, $1) }
        let chunk: @convention(block) (String, String) -> Bool = { [unowned self] key, text in
            guard let d = Data(base64Encoded: text) else { return false }
            lock.withLock { files[key, default: Data()].append(d) }
            return true
        }
        let cancel: @convention(block) (Int) -> Void = { [unowned self] in tasks.removeValue(forKey: $0)?.cancel() }
        let request: @convention(block) (Int, String, String, JSValue, JSValue) -> Void = { [unowned self] id, url, method, headers, body in
            let h = (headers.toDictionary() as? [String: Any] ?? [:]).mapValues { "\($0)" }
            let b = body.isObject ? bytes(body) : nil
            tasks[id] = Task { [self] in
                let r = await Net.fetch(url, method, h, b)
                perform { [self] in
                    guard !stopped else { return }
                    tasks[id] = nil
                    let result = context.objectForKeyedSubscript("networkResult")
                    if let error = r.error { result?.call(withArguments: [id, error]) }
                    else { result?.call(withArguments: [id, NSNull(), r.status, r.url, r.headers, array(r.body)]) }
                }
            }
        }
        native.setObject(ready, forKeyedSubscript: "ready" as NSString)
        native.setObject(nothing, forKeyedSubscript: "authChanged" as NSString)
        native.setObject(progress, forKeyedSubscript: "importProgress" as NSString)
        native.setObject(reply, forKeyedSubscript: "reply" as NSString)
        native.setObject(chunk, forKeyedSubscript: "chunk" as NSString)
        native.setObject(cancel, forKeyedSubscript: "cancel" as NSString)
        native.setObject(request, forKeyedSubscript: "request" as NSString)
        context.setObject(host, forKeyedSubscript: "host" as NSString)
        context.setObject(native, forKeyedSubscript: "Native" as NSString)
    }
}

/// The engine's requests, made by the phone itself.
enum Net {
    struct Answer { var error: String?, status = 0, url = "", headers: [String: String] = [:], body = Data() }
    static let phone = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
    /// SoundCloud's mobile page lacks what its api asks for
    static let computer = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15"
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()
    private static let allowed = ["mefmajor.win", "yandex.net", "tryliner.fun", "youtube.com", "googlevideo.com", "googleapis.com", "soundcloud.com", "soundcloud.cloud", "sndcdn.com", "ytimg.com",
        "google.com", "r2.cloudflarestorage.com", "r2.dev", "spotify.com", "spotify.link", "spotifycdn.com", "scdn.co", "apple.com", "mzstatic.com",
        "deezer.com", "dzcdn.net", "youtu.be"]
    private static let dropped: Set<String> = ["host", "cookie", "connection", "content-length", "accept-encoding", "origin", "referer"]

    static func fetch(_ address: String, _ method: String, _ headers: [String: String], _ body: Data?) async -> Answer {
        guard let url = URL(string: address), url.scheme == "https", let host = url.host(),
              allowed.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { Log.add("not allowed: \(address.prefix(80))"); return Answer(error: tr("Запрос отклонён")) }
        var q = request(url)
        q.httpMethod = method
        q.httpBody = body
        for (name, value) in headers {
            let low = name.lowercased()
            if !dropped.contains(low) { q.setValue(value, forHTTPHeaderField: low == "x-liner-user-agent" ? "User-Agent" : name) }
        }
        do {
            let (data, response) = try await session.data(for: q)
            guard let http = response as? HTTPURLResponse else { return Answer(error: tr("Ошибка сети")) }
            var out: [String: String] = [:]
            for (k, v) in http.allHeaderFields { let n = "\(k)".lowercased(); if n != "set-cookie" { out[n] = "\(v)" } }
            if http.statusCode >= 400 { Log.add("\(http.statusCode) \(host)\(url.path().prefix(60))") }
            return Answer(status: http.statusCode, url: http.url?.absoluteString ?? address, headers: out, body: data)
        } catch {
            if (error as? URLError)?.code != .cancelled { Log.add("net \(host): \(error.localizedDescription)") }
            return Answer(error: tr("Ошибка сети"))
        }
    }
    static func request(_ url: URL) -> URLRequest {
        var q = URLRequest(url: url)
        let host = url.host() ?? ""
        q.setValue(host.hasSuffix("soundcloud.com") || host.hasSuffix("soundcloud.cloud") || host.hasSuffix("sndcdn.com") ? computer : phone, forHTTPHeaderField: "User-Agent")
        if host.hasSuffix("youtube.com") || host.hasSuffix("googlevideo.com") {
            let origin = host == "www.youtube.com" ? "https://www.youtube.com" : "https://music.youtube.com"
            q.setValue(origin, forHTTPHeaderField: "Origin")
            q.setValue(origin + "/", forHTTPHeaderField: "Referer")
        }
        return q
    }
}

/// The last events, to send when something goes wrong (Настройки → Отчёт об ошибках).
enum Log {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var lines: [String] = []
    static func add(_ text: String) {
        let line = Date.now.formatted(date: .omitted, time: .standard) + " " + text.prefix(600)
        print("[mef]", line)
        lock.withLock { lines.append(line); if lines.count > 300 { lines.removeFirst(60) } }
    }
    static var text: String { lock.withLock { lines.joined(separator: "\n") } }
}
