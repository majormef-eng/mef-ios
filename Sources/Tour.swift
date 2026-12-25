#if targetEnvironment(simulator)
import AVFoundation
import SwiftUI

/// Walks through the app in the cloud's simulator, which takes a picture at every "SHOT". Not in the phone's build.
@MainActor enum Tour {
    @Observable final class Words { var track: Track?; var splash = false; var lyrics = false }
    static let words = Words()
    static func run() async {
        if ProcessInfo.processInfo.environment["MEF_TOUR"] == "note" { return await note() }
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
        store.glassSet = 0; await shot("02c-flat", 1); store.glassSet = 1; await shot("02d-middle", 1); store.glassSet = 2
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
            await shot("18-words", 2)
            player.seek(min(7, Double(Lyrics(o).lines[0].start) / 1600)); await shot("19-note", 0.6); print("TOUR words of \(t.title) at \(player.time)")
            words.track = nil
            break
        }
        player.play(store.locals)
        router.player = true; await shot("04-player")
        router.player = false
        try? await Task.sleep(for: .seconds(1))
        store.sceneOn = true; await shot("05-scene", 3); store.sceneOn = false
        for (name, page) in [("06-settings", Page.settings), ("07-looks", .looks), ("08-visual", .visual), ("09-sound", .sound), ("10-storage", .storage), ("10b-economy", .economy), ("11-import", .importing), ("12-locals", .locals)] {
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
    /// what changed last: the splash, the ocean, the player and its words, with a song that has them
    private static func note() async {
        func shot(_ name: String, _ wait: Double) async { try? await Task.sleep(for: .seconds(wait)); print("SHOT \(name)"); fflush(stdout); try? await Task.sleep(for: .seconds(3.5)) }
        let store = Store.shared, player = Player.shared
        store.onboarded = true
        words.splash = true; await shot("20-splash", 2.5); words.splash = false
        for _ in 0..<60 where store.chart.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        guard let path = ProcessInfo.processInfo.environment["MEF_STREAM"], let data = try? Data(contentsOf: URL(filePath: path)) else { return }
        for t in store.chart.prefix(40) {
            guard let o = try? await API.shared.get("lyrics", Store.lyricsQuery(t)), !o["words"].list.isEmpty else { continue }
            let lines = LyricLine.staged(Lyrics(o).lines)
            guard lines.count > 14, let s = try? Stream(total: data.count, target: Player.cache.appending(path: Store.fileName(t.id) + ".m4a"), read: { r in data.subdata(in: r) }) else { continue }
            print("TOUR words of \(t.title), first line at \(lines[0].start), notes \(lines.filter(\.note).count)")
            player.inject(t, s)
            player.play([t])
            store.visual = 2
            await shot("21-ocean", 4)
            store.visual = 5; Router.shared.player = true
            player.seek(110); await shot("22-player", 3)
            player.seek(max(0, Double(lines[1].start) / 1000 - 0.3)); words.lyrics = true
            await shot("23-words-start", 1.6)
            player.seek(Double(lines[9].start) / 1000 - 1)
            await shot("24-words-middle", 2.5)
            if let n = lines.first(where: { $0.note }) { player.seek(Double(n.start) / 1000 + Double(n.end - n.start) / 1000 * 0.4); await shot("25-note", 1) }
            player.pause(); words.lyrics = false; await shot("26-paused", 1.5)
            print("TOUR time \(player.time) playing \(player.playing)")
            Router.shared.player = false
            Router.shared.home = [.looks]; await shot("27-looks", 1.5)
            break
        }
        print("TOUR DONE"); fflush(stdout)
    }
    private final class Net2: @unchecked Sendable { var down = false; var asked = 0 }
    /// the player itself with tracks like YouTube's over a slow network. (HLS out of the same file was tried on
    /// 2026-12-25: iOS gives no access to its sound, so no equalizer and no wave; jumps were slower too.)
    private static func stream(_ path: String) async {
        guard let whole = try? Data(contentsOf: URL(filePath: path)) else { print("TOUR no stream file"); return }
        func say(_ t: String) { print("STREAM \(t)"); fflush(stdout) }
        func until(_ limit: Double, _ ok: () -> Bool) async -> Int { let t = Date.now; while !ok(), Date.now.timeIntervalSince(t) < limit { try? await Task.sleep(for: .milliseconds(10)) }; return Int(Date.now.timeIntervalSince(t) * 1000) }
        let player = Player.shared, net = Net2()
        let tracks = (1...3).map { Track(local: "tour-\($0)", title: "Поток \($0)", artist: "Проверка", cover: "", durationMs: 240_000) }
        for (i, t) in tracks.enumerated() {
            // the third one is not in parts: it must be taken whole and still play
            let bytes = i == 2 ? Data("....free".utf8) + whole : whole
            var body = bytes; if i == 2 { body.replaceSubrange(0..<4, with: [0, 0, 0, 8]); body = Data(body.prefix(8)) + whole.dropFirst(0) }
            let data = body
            for f in ["m4a", "mp3"] { try? FileManager.default.removeItem(at: Player.cache.appending(path: Store.fileName(t.id) + "." + f)) }
            guard let s = try? Stream(total: data.count, target: Player.cache.appending(path: Store.fileName(t.id) + ".m4a"), read: { r in
                net.asked += 1
                try await Task.sleep(for: .milliseconds(120 + r.count / 400))
                if net.down { throw URLError(.notConnectedToInternet) }
                return data.subdata(in: r)
            }) else { return }
            player.inject(t, s)
        }
        player.play(tracks)
        say("first sounds after \(await until(12) { player.time > 0.1 }) ms, duration=\(player.duration)")
        let n = Pulse.count
        try? await Task.sleep(for: .seconds(2)); say("time=\(player.time) position=\(player.position) wave=\(Pulse.count - n > 20) playing=\(player.playing) buffering=\(player.buffering)")
        player.pause(); let still = player.time; try? await Task.sleep(for: .seconds(1)); say("pause holds=\(abs(player.time - still) < 0.05)")
        player.resume(); try? await Task.sleep(for: .seconds(1)); say("resume moved \(player.time - still)")
        player.seek(200); say("jump took \(await until(9) { player.time > 200.1 && player.time < 203 }) ms")
        Sound.shared.now.enabled = true; Sound.shared.now.bass = 8; let q = player.time
        try? await Task.sleep(for: .seconds(1.5)); say("equalizer on: moved \(player.time - q) in 1.5 s"); Sound.shared.now = SoundSettings()
        net.down = true; let t0 = player.time; try? await Task.sleep(for: .seconds(8)); net.down = false; say("network away 8 s: played \(player.time - t0)")
        say("whole in the cache after \(await until(20) { Store.file(tracks[0].id, in: Player.cache) != nil }) ms")
        try? await Task.sleep(for: .seconds(2))
        player.seek(238.5); _ = await until(9) { player.index == 1 }
        say("next track by itself sounds after \(await until(12) { player.index == 1 && player.time > 0.1 && player.time < 5 }) ms")
        player.next(); say("a file without parts sounds after \(await until(30) { player.index == 2 && player.time > 0.1 }) ms")
        // a room: the same clock for everyone
        player.pause()
        for f in ["tour-2"] { try? FileManager.default.removeItem(at: Player.cache.appending(path: Store.fileName(f) + ".m4a")) }
        Rooms.shared.enter(); _ = await until(6) { Rooms.shared.room != nil }
        player.jump(1); say("room: sounds after \(await until(15) { player.index == 1 && player.time > 0.3 }) ms, \(Rooms.shared.room?.status ?? "no room")")
        let r0 = player.time, w0 = Date.now
        try? await Task.sleep(for: .seconds(6)); say("room: \(player.time - r0) s of music in \(Date.now.timeIntervalSince(w0)) s, status \(Rooms.shared.room?.status ?? "none")")
        Rooms.shared.leave(); player.pause()
        for t in tracks { try? FileManager.default.removeItem(at: Player.cache.appending(path: Store.fileName(t.id) + ".m4a")) }
        fflush(stdout)
    }
}
#endif
