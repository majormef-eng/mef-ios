#if targetEnvironment(simulator)
import SwiftUI

/// Walks through the app in the cloud's simulator, which takes a picture at every "SHOT". Not in the phone's build.
@MainActor enum Tour {
    @Observable final class Words { var track: Track? }
    static let words = Words()
    static func run() async {
        guard ProcessInfo.processInfo.environment["MEF_TOUR"] != nil else { return }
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
}
#endif
