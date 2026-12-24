#if targetEnvironment(simulator)
import AVFoundation
import Network
import SwiftUI

/// Walks through the app in the cloud's simulator, which takes a picture at every "SHOT". Not in the phone's build.
@MainActor enum Tour {
    @Observable final class Words { var track: Track? }
    static let words = Words()
    static func run() async {
        guard ProcessInfo.processInfo.environment["MEF_TOUR"] != nil else { return }
        if let path = ProcessInfo.processInfo.environment["MEF_STREAM"] { await stream(path); if ProcessInfo.processInfo.environment["MEF_TOUR"] == "stream" { print("TOUR DONE"); fflush(stdout); return } }
        let store = Store.shared, router = Router.shared, player = Player.shared
        func shot(_ name: String, _ wait: Double = 2.5) async { try? await Task.sleep(for: .seconds(wait)); print("SHOT \(name)"); fflush(stdout); try? await Task.sleep(for: .seconds(4.5)) }
        store.onboarded = false
        await shot("01-welcome", 4)
        store.onboarded = true
        await shot("02-home", 5)
        store.user = User(JSON(["id": "tour", "username": "mef", "displayName": "MEF", "avatar": store.chart.first?.cover ?? ""]))
        await shot("02b-user", 2)
        store.glass = 0; await shot("02c-flat", 1); store.glass = 1; await shot("02d-middle", 1); store.glass = 2
        do {
            let born = Date.now
            let found = try await Engine.shared.call("search", ["queen", true])
            print("TOUR search \(found["tracks"].list.count) tracks in \(Int(Date.now.timeIntervalSince(born) * 1000)) ms")
            player.play(Track.list(found["tracks"]))
            for i in 0..<60 { if player.ready || !player.playing { print("TOUR ready=\(player.ready) after \(i) s"); break }; try? await Task.sleep(for: .seconds(1)) }
        } catch { print("TOUR search failed: \(error.localizedDescription)") }
        do {
            // YouTube refuses a data centre, SoundCloud does not: the whole way of a track, down to its file
            let list = try await Engine.shared.call("search", ["phonk remix soundcloud", true])["tracks"].list.compactMap { Track($0) }.filter { $0.id.hasPrefix("sc:") }
            print("TOUR soundcloud found \(list.count)")
            for t in list.prefix(6) {
                do { let f = try await Engine.shared.download(t, to: Player.cache, name: Store.fileName(t.id)) { _ in }; print("TOUR soundcloud file \(Store.size(Player.cache)) bytes \(f.pathExtension)"); player.play([t]); break }
                catch { print("TOUR soundcloud \(t.id): \(error.localizedDescription)") }
            }
            try? await Task.sleep(for: .seconds(4)); print("TOUR soundcloud time=\(player.time) of \(player.duration)")
        } catch { print("TOUR soundcloud failed: \(error.localizedDescription)") }
        await importTone()
        player.play(store.locals)
        await shot("03-playing", 4)
        print("TOUR local time=\(player.time) engine=\(Engine.shared.build) bass=\(Pulse.now.bass) bands=\(Pulse.now.bands.prefix(8))")
        for t in store.chart.prefix(25) {
            guard let o = try? await API.shared.get("lyrics", Store.lyricsQuery(t)), !o["words"].list.isEmpty else { continue }
            words.track = t
            player.seek(min(30, max(0, Double(Lyrics(o).lines[1].start) / 1000 - 1.5)))
            await shot("18-words", 2); print("TOUR words of \(t.title) at \(player.time)")
            words.track = nil
            break
        }
        player.play(store.locals)
        router.player = true; await shot("04-player")
        router.player = false
        try? await Task.sleep(for: .seconds(1))
        store.scene = true; await shot("05-scene", 3); store.scene = false
        for (name, page) in [("06-settings", Page.settings), ("07-looks", .looks), ("08-visual", .visual), ("09-sound", .sound), ("10-storage", .storage), ("11-import", .importing), ("12-locals", .locals)] {
            router.home = [page]
            if name == "09-sound" { Sound.shared.now.enabled = true; Sound.shared.now.bands = Sound.presets[3].bands; Sound.shared.now.preset = "rock" }
            await shot(name)
        }
        router.home = []
        store.user = nil
        router.tab = .library; await shot("13-library")
        router.tab = .search; await shot("14-search")
        router.tab = .home
        if let album = store.albums.first { router.home = [.album(album.id, album.title)]; await shot("15-album", 6) }
        router.home = []
        Rooms.shared.enter(); try? await Task.sleep(for: .seconds(3)); print("TOUR room=\(Rooms.shared.room?.status ?? "none") \(Rooms.shared.error)")
        if let t = store.chart.first { player.play([t]); try? await Task.sleep(for: .seconds(14)); print("TOUR room track ready=\(player.ready) time=\(player.time) \(Rooms.shared.room?.status ?? "")") }
        router.player = true; await shot("16-room"); router.player = false
        Rooms.shared.leave()
        store.showAuth = true; await shot("17-auth")
        print("TOUR DONE"); fflush(stdout)
    }
    /// a file of its own, so the sound works without YouTube
    private static func importTone() async {
        guard Store.shared.locals.isEmpty else { return }
        let rate = 44100, n = rate * 40
        var pcm = Data(capacity: n * 2)
        for i in 0..<n { let t = Double(i) / Double(rate), k = exp(-6 * t.truncatingRemainder(dividingBy: 0.5)); var v = Int16(9000 * k * sin(2 * .pi * 70 * t) + 3000 * sin(2 * .pi * 880 * t)); pcm.append(Data(bytes: &v, count: 2)) }
        var head = Data("RIFF".utf8)
        func u32(_ v: Int) { var x = UInt32(v); head.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: Int) { var x = UInt16(v); head.append(Data(bytes: &x, count: 2)) }
        u32(36 + pcm.count); head.append(Data("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16); head.append(Data("data".utf8)); u32(pcm.count)
        let url = URL.temporaryDirectory.appending(path: "Проверка звука.wav")
        try? (head + pcm).write(to: url)
        await Store.shared.importFiles([url])
    }
    /// a track like YouTube's over a slow network, played by our decoder and by HLS: the same trials for both
    @MainActor private struct Deck { var play: () -> Void, seek: (Double) -> Void, time: () -> Double, close: () -> Void }
    private final class Net2: @unchecked Sendable { var down = false; var asked = 0 }
    private static func stream(_ path: String) async {
        guard let whole = try? Data(contentsOf: URL(filePath: path)) else { print("TOUR no stream file"); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        for kind in ["own", "hls"] {
            do {
                let net = Net2(), born = Date.now
                let ms: @Sendable () -> Int = { Int(Date.now.timeIntervalSince(born) * 1000) }
                let s = try Stream(total: whole.count, target: Player.cache.appending(path: "tour-\(kind).m4a")) { r in
                    net.asked += 1
                    try await Task.sleep(for: .milliseconds(120 + r.count / 400))
                    if net.down { throw URLError(.notConnectedToInternet) }
                    return whole.subdata(in: r)
                }
                func say(_ t: String) { print("STREAM \(kind): \(t)"); fflush(stdout) }
                let deck: Deck
                var failed = ""
                if kind == "own" {
                    let f = try await Flow(s)
                    f.onFail = { failed = "\($0)" }
                    f.seek(0)
                    deck = Deck(play: f.play, seek: f.seek, time: { f.time }, close: f.close)
                } else {
                    let server = try await HlsServer(s), item = AVPlayerItem(url: server.url), av = AVPlayer(playerItem: item)
                    deck = Deck(play: { av.play() }, seek: { av.seek(to: CMTime(seconds: $0, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) },
                                time: { if item.status == .failed { failed = "\(item.error!)" }; return av.currentTime().seconds }, close: { av.pause(); av.replaceCurrentItem(with: nil); server.close() })
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        let tracks = (try? await item.asset.loadTracks(withMediaType: .audio)) ?? []
                        let live = item.tracks.compactMap(\.assetTrack)
                        if let t = tracks.first ?? live.first { item.audioMix = Processor.mix(for: t) }
                        let before = Pulse.count
                        try? await Task.sleep(for: .seconds(1.5))
                        say("equalizer: tracks=\(tracks.count) live=\(live.count) mix=\(item.audioMix != nil) samples through it=\(Pulse.count - before)")
                    }
                }
                func until(_ limit: Double, _ ok: () -> Bool) async { let t = Date.now; while !ok(), Date.now.timeIntervalSince(t) < limit { try? await Task.sleep(for: .milliseconds(10)) } }
                deck.play()
                await until(12) { deck.time() > 0.1 }
                say("sounds at \(ms()) ms after \(net.asked) requests")
                let before = Pulse.count
                try await Task.sleep(for: .seconds(4)); say("time=\(deck.time()) at \(ms()), analysed=\(Pulse.count - before)")
                for to in [120.0, 200, 30, 121] {
                    let j = ms(); deck.seek(to)
                    await until(9) { deck.time() > to + 0.1 && deck.time() < to + 3 }
                    say("jump to \(Int(to)) took \(ms() - j) ms, at \(deck.time())")
                }
                // the network goes away for eight seconds
                net.down = true; let t0 = deck.time(), d0 = ms()
                try await Task.sleep(for: .seconds(8)); net.down = false
                say("outage: played \(deck.time() - t0) s of 8")
                await until(25) { deck.time() - t0 > 13 }
                say("after the outage \(deck.time() - t0) s of music in \(Double(ms() - d0) / 1000) s \(failed)")
                // behind another app: every new piece comes from the network
                print("BACKGROUND"); fflush(stdout)
                try await Task.sleep(for: .seconds(4))
                let b0 = deck.time(), w0 = ProcessInfo.processInfo.systemUptime, asked = net.asked
                try await Task.sleep(for: .seconds(24))
                say("background: \(String(format: "%.1f", deck.time() - b0)) s of music in \(String(format: "%.1f", ProcessInfo.processInfo.systemUptime - w0)) s, state=\(UIApplication.shared.applicationState.rawValue), pieces=\(net.asked - asked) \(failed)")
                print("FOREGROUND"); fflush(stdout)
                try await Task.sleep(for: .seconds(3))
                deck.close(); s.close()
            } catch { print("STREAM \(kind) failed \(error)") }
        }
        fflush(stdout)
    }
}

/// HLS out of the same file: the index becomes a playlist of byte ranges, a small server on the phone gives the bytes.
final class HlsServer: @unchecked Sendable {
    let url: URL
    private let listener: NWListener, stream: Stream, list: Data
    init(_ stream: Stream) async throws {
        guard let p = Parts(head: try await stream.bytes(0..<8192)) else { throw APIError(message: "Другой формат") }
        self.stream = stream
        var text = "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:11\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXT-X-MAP:URI=\"t.m4a\",BYTERANGE=\"\(p.front)@0\"\n"
        for part in p.list { text += "#EXTINF:\(Double(part.frames) / p.rate),\n#EXT-X-BYTERANGE:\(part.size)@\(part.at)\nt.m4a\n" }
        list = Data((text + "#EXT-X-ENDLIST\n").utf8)
        let options = NWParameters.tcp
        options.requiredInterfaceType = .loopback
        let l = try NWListener(using: options)
        listener = l
        let port: UInt16 = try await withCheckedThrowingContinuation { c in
            var once = false
            l.stateUpdateHandler = { state in
                if once { return }
                if case .ready = state { once = true; c.resume(returning: l.port!.rawValue) }
                if case .failed(let e) = state { once = true; c.resume(throwing: e) }
            }
            l.newConnectionHandler = { $0.cancel() }
            l.start(queue: .global(qos: .userInitiated))
        }
        url = URL(string: "http://localhost:\(port)/t.m3u8")!
        l.newConnectionHandler = { [weak self] c in c.start(queue: .global(qos: .userInitiated)); self?.serve(c) }
    }
    func close() { listener.cancel() }
    private func serve(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [self] d, _, end, error in
            guard let d, error == nil, let text = String(data: d, encoding: .utf8) else { c.cancel(); return }
            Task {
                var status = "200 OK", type = "application/vnd.apple.mpegurl", body = list, extra = ""
                if text.hasPrefix("GET /t.m4a") || text.hasPrefix("HEAD /t.m4a") {
                    type = "audio/mp4"
                    let ends = text.range(of: "bytes=[0-9]+-[0-9]*", options: [.regularExpression, .caseInsensitive]).map { text[$0].dropFirst(6).split(separator: "-") } ?? []
                    let from = ends.first.flatMap { Int($0) } ?? 0, to = ends.count > 1 ? Int(ends[1])! + 1 : stream.total
                    do { body = try await stream.bytes(from..<to); status = "206 Partial Content"; extra = "Content-Range: bytes \(from)-\(from + body.count - 1)/\(stream.total)\r\nAccept-Ranges: bytes\r\n" }
                    catch { status = "503 Service Unavailable"; body = Data() }
                }
                let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n\(extra)Connection: keep-alive\r\n\r\n"
                c.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in self.serve(c) })
            }
            if end { c.cancel() }
        }
    }
}
#endif
