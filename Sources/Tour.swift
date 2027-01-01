#if targetEnvironment(simulator)
import AVFoundation
import SwiftUI

/// Walks through the app in the cloud's simulator, which takes a picture at every "SHOT". Not in the phone's build.
@MainActor enum Tour {
    @Observable final class Words { var stage = 0; var track: Track?; var splash = false; var lyrics = false; var queue = false; var low = false; /* 1 half, 2 whole */ var tuning = 0; var choice = false; var query = ""; var quick: [LyricLine] = []; var friends: [Person] = [] }
    static let words = Words()
    /// what the server would say, for pages it does not know yet
    static var answers: [String: JSON] = [:]
    /// the pages of 31 December 2026
    private static func fresh(_ path: String) async {
        let store = Store.shared, router = Router.shared
        // the picture is taken before the next page comes
        let flags = ProcessInfo.processInfo.environment["MEF_FLAGS"] ?? ""
        func shot(_ name: String, _ wait: Double = 1.6) async { try? await Task.sleep(for: .seconds(wait)); print("SHOT \(name)"); fflush(stdout); for _ in 0..<150 where !FileManager.default.fileExists(atPath: flags + "/SHOT-" + name) { try? await Task.sleep(for: .milliseconds(100)) } }
        for _ in 0..<60 where store.chart.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        store.onboarded = false; UserDefaults.standard.removeObject(forKey: "language"); Lang.shared.use("en"); UserDefaults.standard.removeObject(forKey: "language"); await shot("n01-language", 4)
        Lang.shared.use("ru"); store.onboarded = true; store.powerAsked = true
        let chart = store.chart
        guard chart.count > 40 else { return }
        func person(_ n: String, _ i: Int) -> [String: Any] { ["id": "00000000-0000-0000-0000-00000000000\(i)", "username": n, "displayName": n.capitalized, "avatar": chart[i + 10].cover, "relation": "friend"] }
        let star = chart.first { !$0.artistId.isEmpty && !$0.artist.contains(",") } ?? chart[0], several = chart.first { $0.artist.contains(", ") && !$0.artist.contains(", The") } ?? chart[1], face = ["id": star.artistId, "name": star.artist, "cover": star.cover]
        store.user = User(JSON(["id": Person.projectOwner, "username": "mef", "displayName": "MEF", "avatar": chart[7].cover, "artists": [face]]))
        store.likes = Array(chart[3..<30]); store.history = Array(chart[8..<28]); store.requests = 3
        store.stars = chart.prefix(5).map { Star(id: $0.artistId, name: $0.artist, cover: $0.cover) }
        let lists: [[String: Any]] = [("В дорогу", "private", 4), ("Ночью", "link", 9), ("Зал", "public", 2)].map { ["id": "p\($0.2)", "title": $0.0, "visibility": $0.1, "cover": chart[$0.2].cover, "count": 12, "mine": true] } + [["id": "p7", "title": "Чужой", "visibility": "public", "cover": chart[7].cover, "count": 31, "owner": "Настя", "ownerId": "x", "ownerAvatar": chart[12].cover]]
        store.playlists = lists.compactMap { Playlist(JSON($0)) }
        answers = [
            "GET friends": JSON(["friends": [person("lesha", 1), person("nastya", 2)], "incoming": [], "outgoing": [], "shared": [["id": "p7", "title": "Для тебя", "cover": chart[15].cover, "count": 20, "from": person("nastya", 2)]]]),
            "GET playlists/p9": JSON(lists[1].merging(["tracks": chart[4..<16].map(\.body), "link": "x"]) { a, _ in a }), "GET playlists/p7": JSON(lists[3].merging(["mine": false, "saved": false, "tracks": chart[14..<26].map(\.body)]) { a, _ in a }),
            "GET playlists/search": JSON(lists.suffix(2).map { $0 }),
            "GET admin/requests": JSON(["waiting": 2, "auto": 1, "done": 0, "items": [
                ["id": "1", "state": "waiting", "note": "Запикали припев", "asked": 4, "people": [person("lesha", 1), person("nastya", 2)], "track": chart[5].body, "candidates": [["track": chart[6].body, "why": "канал артиста, без пометок, длина та же"], ["track": chart[9].body, "why": "чужой канал, в названии «без цензуры», длина отличается на 2 с"]]],
                ["id": "2", "state": "searching", "note": "", "asked": 1, "people": [person("dima", 3)], "track": chart[11].body, "candidates": []]]]),
            "POST songs/open": JSON(["owner": true, "hidden": false, "coverChanged": true, "text": "ready"]),
            "GET admin/hidden": JSON([chart[17].body, chart[22].body]),
            "POST admin/artists/open": JSON(["ok": true]),
            "GET admin/artists": JSON([["artist": face, "people": [person("lesha", 1), person("nastya", 2)]]]),
            "GET artists/\(star.artistId)/studio": JSON(["artist": ["id": star.artistId, "name": star.artist, "cover": star.cover, "avatar": chart[13].cover, "banner": chart[20].cover, "bio": "Пишу музыку дома."], "own": [chart[2].body, Track(local: "mef:11111111-1111-1111-1111-111111111111", title: "Новая песня", artist: star.artist, cover: chart[13].cover, durationMs: 150_000).body], "hidden": [chart[17].body], "stats": ["likes": 128, "plays": 54210, "listeners": 3120]]),
        ]
        await shot("n02-year", 2)
        pull(0)
        router.home = [.artist(star.artistId, star.artist, "")]; await shot("n03-artist", 6)
        store.many = Many(tracks: chart); await shot("n03b-many"); store.many = nil
        router.home = []; store.people = several; await shot("n04-people", 4); store.people = nil; try? await Task.sleep(for: .seconds(1))
        store.asked = Asked(track: several); await shot("n04b-actions"); store.asked = nil; try? await Task.sleep(for: .seconds(1))
        store.editing = chart[2]; await shot("n05a-song", 2); store.editing = nil; try? await Task.sleep(for: .seconds(1))
        store.cleaning = chart[5]; await shot("n05-clean"); store.cleaning = nil; try? await Task.sleep(for: .seconds(1))
        
        router.home = [.requests]; await shot("n06-requests", 2.5)
        router.home = [.access]; await shot("n07-access", 2.5)
        router.home = [.studio(star.artistId, star.artist, star.cover)]; await shot("n08-studio", 3); pull(420); await shot("n08b-studio-low")
        router.home = [.playlist("p9", "Ночью", "")]; await shot("n09-mine", 3)
        router.home = []; try? await Task.sleep(for: .seconds(0.8)); router.home = [.playlist("p7", "Чужой", "")]; await shot("n09b-other", 3)
        router.home = [.settings]; await shot("n10-settings"); router.home = [.language]; await shot("n10b-languages"); router.home = []
        router.tab = .friends; await shot("n11-friends", 3); router.tab = .library; await shot("n12-library", 2); pull(620); await shot("n12b-library-low"); pull(0)
        router.tab = .search; try? await Task.sleep(for: .seconds(2)); words.query = "arctic"; await shot("n13-search", 8); words.query = ""; try? await Task.sleep(for: .seconds(1))
        router.tab = .home
        for code in ["de", "zh", "kk", "fr"] {
            Lang.shared.use(code); router.home = []; await shot("n20-\(code)-home", 2); router.home = [.settings]; await shot("n21-\(code)-settings"); router.home = [.requests]; await shot("n22-\(code)-requests", 2)
            router.home = []; router.tab = .library; await shot("n23-\(code)-library", 1.5); router.tab = .home
        }
        Lang.shared.use("ru")
    }
    // [new] [studio] in a CI commit exercises the new views offline with synthetic metadata.
    static let holiday = ProcessInfo.processInfo.environment["MEF_TOUR"] == "holiday"
    static let studio = holiday || ProcessInfo.processInfo.environment["MEF_TOUR"] == "studio"
    struct StudioScreens: View {
        var body: some View {
            ZStack {
                Look.canvas.ignoresSafeArea()
                if Tour.holiday {
                    BuddyOverlay(festive: true)
                } else {
                    switch Tour.words.stage {
                    case 1: WaveSettings()
                    case 2, 3: NavigationStack { ExperimentalView() }
                    case 4: NavigationStack { ListeningHistory() }
                    case 5: ScrollView { VStack(spacing:20) { ExtraSettings(); ModelColor(); SupportPane() }.padding(Look.side) }
                    default: EmptyView()
                    }
                }
            }
        }
    }
    private static func checkStudio() async {
        Lang.shared.use("ru")
        let flags = ProcessInfo.processInfo.environment["MEF_FLAGS"] ?? ""
        func show(_ stage: Int, _ name: String) async {
            words.stage = stage
            try? await Task.sleep(for:.seconds(2))
            print("SHOT \(name)"); fflush(stdout)
            for _ in 0..<150 where !FileManager.default.fileExists(atPath: flags + "/SHOT-" + name) {
                try? await Task.sleep(for:.milliseconds(100))
            }
        }
        let a: [String:Any] = ["t":0,"e":500,"text":"альфа"], b: [String:Any] = ["t":600,"e":900,"text":"бета"]
        let good = Lyrics(JSON(["sync":"word","words":[a.merging(["words":[a]]) { x, _ in x },b.merging(["words":[b]]) { x, _ in x }]] as [String:Any]))
        let mixed = Lyrics(JSON(["sync":"word","words":[a.merging(["words":[a]]) { x, _ in x },b]] as [String:Any]))
        precondition(good.wordSync && !mixed.wordSync && mixed.lines.count == 2 && mixed.lines.allSatisfy { $0.words.isEmpty })
        let rows: [[String:Any]] = (1...6).map { i in
            ["id":"test\(i)", "title":"Проверка \(i)", "artist":"MEF", "day":i<4 ? "2026-12-30" : "2026-12-29", "plays": i]
        }
        answers = ["GET wave/styles":JSON([Any]()),"GET me/history/days":JSON(["tracks":rows]),
                   "GET support":JSON(["items":[["id":"boosty","url":"https://boosty.to/"],["id":"donationalerts","url":"https://www.donationalerts.com/"]]])]
        await show(1,"studio-wave")
        await show(2,"studio-fox")
        UserDefaults.standard.set("cat", forKey:"buddy")
        await show(3,"studio-cat")
        await show(4,"studio-history")
        await show(5,"studio-settings")
    }
    static func run() async {
        guard let kind = ProcessInfo.processInfo.environment["MEF_TOUR"] else { return }
        let path = ProcessInfo.processInfo.environment["MEF_STREAM"] ?? ""
        if kind == "holiday" {
            Store.shared.onboarded = true
            Store.shared.powerAsked = true
            Store.shared.winterOn = true
            UserDefaults.standard.set("fox", forKey: "buddy")
            Lang.shared.use("ru")
            Router.shared.tab = .home
            try? await Task.sleep(for: .seconds(5))
            print("SHOT holiday-home"); fflush(stdout)
        } else if studio { await checkStudio() } else if kind == "stream" { await stream(path) } else if kind == "note" { await sung(path) } else if kind == "move" { await move(path) } else if kind == "site" { await site(path) } else if kind == "new" { await fresh(path) } else { await look(path) }
        print("TOUR DONE"); fflush(stdout)
    }
    /// what moves, one thing after another, while the screen is filmed; every motion says how even its frames came
    private static func move(_ path: String) async {
        let store = Store.shared, router = Router.shared, player = Player.shared
        store.onboarded = true; store.powerAsked = true
        for _ in 0..<60 where store.chart.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        let chart = store.chart
        guard chart.count > 40, let data = try? Data(contentsOf: URL(filePath: path)) else { return }
        store.user = User(JSON(["id": Person.projectOwner, "username": "mef", "displayName": "MEF", "avatar": chart[7].cover]))
        store.forYou = Array(chart[20..<40]); store.likes = chart; store.history = Array(chart[8..<28]); store.visual = 2
        store.mixes = [9, 20, 26, 4, 28].map { i in Mix(id: chart[i].artist, title: chart[i].artist, cover: chart[i].cover, names: chart[i + 3].artist) }
        for t in chart.prefix(4) { if let s = try? Stream(total: data.count, target: Player.cache.appending(path: Store.fileName(t.id) + ".m4a"), read: { r in data.subdata(in: r) }) { player.inject(t, s) } }
        for _ in 0..<40 where store.albums.count < 6 { try? await Task.sleep(for: .milliseconds(250)) }
        player.play(chart)
        // somebody measures: he is told before every move
        let measured = ProcessInfo.processInfo.environment["MEF_WAIT"] == "1"
        // a finger touches only what is on the screen: its cover is here already
        for a in store.albums.prefix(6) { _ = await Images.shared.load(a.cover, 400) }
        try? await Task.sleep(for: .seconds(5))
        store.likes = chart; store.history = Array(chart[8..<28])
        func film(_ name: String, _ seconds: Double = 1.6, _ run: () -> Void) async {
            if measured { print("NEXT \(name)"); fflush(stdout); try? await Task.sleep(for: .seconds(1.6)) }
            let f = Frames(); f.start(); print("MOVE \(name) at \(Int(CACurrentMediaTime() * 1000) - began) ms, clock \(Int(Date.now.timeIntervalSince1970 * 1000))"); fflush(stdout); run()
            try? await Task.sleep(for: .seconds(seconds)); f.stop(); print("FRAMES \(name): \(f.report)"); fflush(stdout)
        }
        // pages nobody has seen yet: their songs and covers come while the page is moving in
        let fresh = store.albums.dropFirst(3).prefix(3)
        for (n, a) in fresh.enumerated() { Images.shared.foresee(a.cover); try? await Task.sleep(for: .milliseconds(90)); await film("album\(n)", 2.6) { router.open(.album(a.id, a.title, a.cover)) }; await film("back\(n)", 1.2) { router.home = [] } }
        if let a = fresh.first { await film("album-again", 1.8) { router.open(.album(a.id, a.title, a.cover)) }; await film("back-again", 1) { router.home = [] } }
        await film("artist", 3.4) { router.open(.artist(chart[0].artistId, chart[0].artist, "")) }
        await film("back-artist", 1) { router.home = [] }
        await film("likes", 1.8) { router.open(.likes) }
        await film("tap-row", 1.8) { player.play(store.likes, at: 2) }
        await film("scroll", 1.6) { glide(0, 620, 1.2) }
        await film("scroll-back", 1.6) { glide(620, 0, 1.2) }
        await film("actions", 1.8) { store.asked = Asked(track: chart[2]) }
        await film("actions-away", 1) { store.asked = nil }
        await film("settings", 1.6) { router.home = [.settings] }
        await film("looks", 1.8) { router.home = [.settings, .looks] }
        router.home = []; try? await Task.sleep(for: .seconds(1))
        await film("home-scroll", 1.8) { glide(0, 900, 1.4) }
        await film("home-scroll-back", 1.6) { glide(900, 0, 1.2) }
        await film("tab-search", 2) { router.tab = .search }
        await film("search", 6) { words.query = "arctic monkeys" }
        await film("search-more", 5) { words.query = "arctic monkeys am" }
        await film("search-album", 2.6) { if let a = store.albums.last { router.open(.album(a.id, a.title, a.cover)) } }
        router.search = []; words.query = ""; try? await Task.sleep(for: .seconds(1)); router.tab = .home; try? await Task.sleep(for: .seconds(1))
        await film("tab") { router.tab = .library }
        await film("tab2") { router.tab = .home }
        await film("player", 2) { router.player = true }
        await film("next", 1.4) { player.next() }
        await film("next2", 1.4) { player.next() }
        await film("back2", 1.4) { player.back() }
        await film("lyrics", 2) { words.lyrics = true }
        await film("cover") { words.lyrics = false }
        await film("queue") { words.queue = true }
        await film("cover2") { words.queue = false }
        await film("close", 1.4) { router.player = false }
        await film("again", 1.4) { router.player = true }
        // a finger draws it down a little and lets it go, then all the way
        await film("draw", 1.6) { Task { for i in 0..<30 { router.pull = CGFloat(i) * 9; try? await Task.sleep(for: .milliseconds(12)) }; router.fall = 2; router.player = false } }
    }
    /// The pictures and the short films for the page of the app. Whoever takes them answers with a file in MEF_FLAGS, so that
    /// nothing goes on before a picture is taken.
    private static func site(_ path: String) async {
        let store = Store.shared, router = Router.shared, player = Player.shared, flags = URL(filePath: ProcessInfo.processInfo.environment["MEF_FLAGS"] ?? "/tmp")
        func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func tell(_ word: String, _ name: String) async {
            print("\(word) \(name)"); fflush(stdout)
            let f = flags.appending(path: "\(word)-\(name)").path()
            for _ in 0..<150 where !FileManager.default.fileExists(atPath: f) { await pause(0.1) }
        }
        func shot(_ name: String, _ wait: Double = 1.6) async { await pause(wait); await tell("SHOT", name); await pause(0.2) }
        for _ in 0..<80 where store.chart.isEmpty || store.albums.count < 6 { await pause(0.25) }
        store.winterOn = false; store.powerAsked = true
        store.onboarded = false; await shot("welcome", 6)
        store.onboarded = true; await pause(3)
        let chart = store.chart, want = ["See You Again", "Duvet", "Dark Red", "No One Noticed", "Loser", "Bad Habit", "Fever", "My Love Mine All Mine", "back to friends", "Cigarettes out the Window", "Harvey", "Sweater Weather", "NIGHTS LIKE THIS", "Loverboy", "As It Was", "Notion", "nuts", "Do I Wanna Know?", "LEGACY", "End of Beginning", "Babydoll", "Superpowers"]
        let mine = want.compactMap { w in chart.first { $0.title == w } }
        guard mine.count > 12, let data = try? Data(contentsOf: URL(filePath: path)) else { print("SITE too few songs \(mine.count)"); return }
        store.user = User(JSON(["id": "nastya", "username": "nastya", "displayName": "Настя", "avatar": mine[1].cover]))
        store.forYou = mine; store.likes = mine; store.history = Array(mine.dropFirst(4)) + Array(mine.prefix(4)); store.unread = 0
        store.playlists = zip(["В дорогу", "Ночью", "На повторе", "Зал", "Дача", "Дождь"], [0, 4, 1, 6, 9, 3]).compactMap { n, i in Playlist(JSON(["id": "p\(i)", "title": n, "cover": mine[i].cover, "count": 18 + i * 7])) }
        store.mixes = [4, 1, 2, 5, 9].map { i in Mix(id: mine[i].artist, title: mine[i].artist, cover: mine[i].cover, names: [mine[i + 1].artist, mine[i + 2].artist].joined(separator: ", ")) }
        store.found = [mine[1], mine[5], mine[7], mine[3], mine[9]].enumerated().map { n, t in Found(kind: n % 2 == 0 ? .artist : .album, id: "f\(n)", title: n % 2 == 0 ? t.artist : t.albumTitle, cover: t.cover) }
        words.friends = zip(["Лёша", "Дима", "Соня", "Макс", "Аня"], [0, 5, 3, 7, 1]).map { n, i in Person(JSON(["id": n, "username": n.lowercased(), "displayName": n, "avatar": mine[(i + 9) % mine.count].cover, "relation": "friend", "nowPlaying": mine[i].body])) }
        // the test sound is one tone: the line shows a song as it usually looks
        for t in mine {
            let seed = Double(t.id.utf8.reduce(0) { ($0 * 31 + Int($1)) % 9973 }), at = URL.cachesDirectory.appending(path: "waves").appending(path: Store.fileName(t.id))
            try? FileManager.default.createDirectory(at: at.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data((0..<Waves.bars).map { i -> UInt8 in
                let x = Double(i) / Double(Waves.bars), part = 0.35 + 0.3 * sin(x * .pi) + (sin(x * 19 + seed) > 0.1 ? 0.24 : 0), grain = 0.62 + 0.38 * abs(sin(Double(i) * 12.9898 + seed))
                return UInt8(255 * max(0.08, min(1, part * grain * min(1, x * 12 + 0.2) * min(1, (1 - x) * 9 + 0.12))))
            }).write(to: at)
            if let s = try? Stream(total: data.count, target: Player.cache.appending(path: Store.fileName(t.id) + ".m4a"), read: { r in data.subdata(in: r) }) { player.inject(t, s) }
            _ = await Images.shared.melt(t.cover, .page)
        }
        player.play(mine); await pause(3); player.seek(71)
        for (v, n) in [(2, "home"), (1, "home-planet"), (3, "home-galaxy"), (0, "home-eye"), (4, "home-heart")] { store.visual = v; await shot(n, 3) }
        store.visual = 2
        router.home = [.likes]; await shot("likes", 3)
        for (n, a) in store.albums.prefix(6).enumerated() { router.home = [.album(a.id, a.title, a.cover)]; await shot("album\(n)", 4) }
        router.home = [.artist(mine[1].artistId, mine[1].artist, "")]; await shot("artist", 7)
        router.home = [.settings]; await shot("settings", 2.5); pull(330); await shot("settings-low", 1)
        router.home = [.looks]; await shot("looks", 3); pull(330); await shot("looks-low", 1.5)
        Sound.shared.now = SoundSettings(enabled: true, boost: 1.2, bass: 5, bands: [4, 3, 1, -1, -2, 0, 2, 3, 4, 4], preset: "rock")
        router.home = [.sound]; await shot("sound", 3); Sound.shared.now = SoundSettings()
        router.home = [.storage]; await shot("storage", 2); router.home = [.importing]; await shot("import", 2.5); router.home = []
        store.powerAsked = false; await shot("power", 3); store.powerAsked = true; await pause(1)
        router.tab = .friends; await shot("friends", 3); router.tab = .library; await shot("library", 3)
        router.tab = .search; await shot("search", 9); words.query = "tame impala"; await shot("results", 8); words.query = ""; router.search = []; router.tab = .home; await pause(1.5)
        store.asked = Asked(track: mine[0]); await shot("actions", 1.6); store.asked = nil; await pause(1)
        for (n, i) in [0, 1, 2, 4, 3].enumerated() { player.play(mine, at: i); await pause(2); player.seek(64); if n == 0 { router.player = true }; await shot("player\(n)", 3) }
        // the words of a song with a time for every letter, in the middle of a line
        var sung: [LyricLine] = []
        for i in [0, 6, 16, 18] {
            guard sung.isEmpty, let o = try? await API.shared.get("lyrics", Store.lyricsQuery(mine[i])), !o["words"].list.isEmpty else { continue }
            sung = LyricLine.staged(Lyrics(o).lines); player.play(mine, at: i); await pause(2)
        }
        if sung.count > 12, let line = sung.dropFirst(8).first(where: { $0.words.count > 4 && !$0.note }) {
            player.seek(Double(line.start) / 1000 - 3); words.lyrics = true; await pause(3 + Double(line.end - line.start) / 1000 * 0.55); player.pause(); await shot("words", 1.2)
            player.seek(Double(line.start) / 1000 - 2); await pause(1); player.resume(); await pause(1.2)
            await tell("FILM", "words"); await pause(10); await tell("CUT", "words")
        }
        words.lyrics = false; await pause(1); words.queue = true; await shot("queue", 2); words.queue = false; await pause(1)
        player.play(mine, at: 1); await pause(2); player.seek(42); router.player = false; await pause(2)
        await tell("FILM", "player"); await pause(0.7); router.player = true; await pause(2.6); player.next(); await pause(1.9); player.next(); await pause(1.9); player.next(); await pause(2.2); router.player = false; await pause(1); await tell("CUT", "player")
        for a in store.albums.prefix(3) { Images.shared.foresee(a.cover) }
        await tell("FILM", "browse"); await pause(1.2); glide(0, 760, 1.6); await pause(2.2); glide(760, 0, 1.4); await pause(1.7)
        if let a = store.albums.dropFirst(2).first { router.open(.album(a.id, a.title, a.cover)); await pause(2.4); glide(0, 330, 1.2); await pause(1.8); router.home = []; await pause(1.2) }
        await tell("CUT", "browse")
        await tell("FILM", "figures"); for v in [1, 3, 4, 0, 2] { await pause(1.1); store.visual = v; await pause(1.9) }; await tell("CUT", "figures")
    }
    /// the page in front goes from one place to another, evenly, like after a throw
    private static func glide(_ from: CGFloat, _ to: CGFloat, _ seconds: Double) {
        Task { let t0 = CACurrentMediaTime(); while true { let k = min(1, (CACurrentMediaTime() - t0) / seconds), e = 1 - pow(1 - k, 3); pull(from + (to - from) * e); if k >= 1 { break }; try? await Task.sleep(for: .milliseconds(8)) } }
    }
    private static let began = Int(CACurrentMediaTime() * 1000)
    @MainActor private final class Frames: NSObject {
        private var link: CADisplayLink?, seen: [Double] = []
        func start() { let l = CADisplayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l }
        func stop() { link?.invalidate(); link = nil }
        @objc private func tick() { seen.append(CACurrentMediaTime()) }
        var report: String {
            let gaps = zip(seen.dropFirst(), seen).map { ($0 - $1) * 1000 }
            return "\(seen.count) frames, longest gap \(Int(gaps.max() ?? 0)) ms, over 20 ms: \(gaps.filter { $0 > 20 }.count), over 34 ms: \(gaps.filter { $0 > 34 }.count), over 50 ms: \(gaps.filter { $0 > 50 }.count)"
        }
    }
    /// the page in front, held by a finger that is not there
    private static func pull(_ y: CGFloat) {
        func all(_ v: UIView) -> [UIScrollView] { (v as? UIScrollView).map { [$0] } ?? v.subviews.flatMap(all) }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let pages = windows.flatMap(all).filter { $0.window != nil && !$0.isHidden && $0.bounds.height > 500 && $0.contentSize.height > $0.contentSize.width }
        pages.last?.setContentOffset(CGPoint(x: 0, y: y), animated: false)
    }
    /// a song as a file: what is inside of it, and that only the owner gets one
    private static func gift(_ t: Track, _ path: String, _ shot: (String, Double) async -> Void) async {
        let store = Store.shared, cover = await Images.shared.load(t.cover, 900)?.jpegData(compressionQuality: 0.88)
        for source in [URL(filePath: path), URL(filePath: path).deletingLastPathComponent().appending(path: "tone.mp3")] {
            do {
                let f = try await Handout.make(t, from: source, cover: cover, in: Handout.place()), a = AVURLAsset(url: f), all = try await a.load(.commonMetadata)
                var seen: [String] = []
                for i in all { let v = try await i.load(.value); seen.append("\(i.commonKey?.rawValue ?? "?")=\((v as? Data).map { "\($0.count) bytes" } ?? "\(v ?? "" as NSString)")") }
                print("GIFT \(f.lastPathComponent) \((try? Data(contentsOf: f).count) ?? 0) bytes, \(try await a.load(.duration).seconds) s, playable \(try await a.load(.isPlayable)), \(seen.sorted())")
            } catch { print("GIFT failed \(source.lastPathComponent): \(error)") }
        }
        let put = Store.music.appending(path: Store.fileName(t.id) + ".m4a")
        try? FileManager.default.copyItem(at: URL(filePath: path), to: put)
        do {
            let whole = try Data(contentsOf: put), began = Date.now, f = try Vault.seal(put), took = Date.now.timeIntervalSince(began), raw = try Data(contentsOf: f), r = try Vault.Reader(f)
            let asset = Vault.asset(f), sound = try await asset.loadTracks(withMediaType: .audio).count, long = try await asset.load(.duration).seconds
            var spoiled = raw; spoiled[raw.count / 2] ^= 1
            let bad = f.deletingLastPathComponent().appending(path: "spoiled.m4a.mef"); try spoiled.write(to: bad)
            let refused = (try? Vault.Reader(bad).read(0..<r.total)) == nil; try? FileManager.default.removeItem(at: bad)
            let same = try r.read(0..<r.total) == whole, middle = try r.read(1_000_001..<1_200_003) == whole.subdata(in: 1_000_001..<1_200_003)
            let gone = !FileManager.default.fileExists(atPath: put.path()), names = raw.range(of: Data("ftyp".utf8)) != nil, wave = await Waves.shared.read(t) != nil, found = Store.file(t.id, in: Store.music)?.lastPathComponent ?? "no"
            print("VAULT same \(same), middle \(middle), plain gone \(gone), names seen \(names), tracks \(sound), \(long) s, spoiled refused \(refused), sealed in \(Int(took * 1000)) ms, wave \(wave), found \(found)")
        } catch { print("VAULT failed \(error)") }
        if let other = store.chart.last(where: { !store.isSaved($0) }) { store.asked = Asked(track: other); await shot("26a-actions-owner", 1.2); words.choice = true; await shot("26b-choice", 1); words.choice = false; store.asked = nil; try? await Task.sleep(for: .seconds(1)) }
        store.handOut(t); await shot("26-gift", 5)
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController?.dismiss(animated: false)
        let owner = store.user
        store.user = User(JSON(["id": "somebody", "username": "friend", "displayName": "Друг", "avatar": ""]))
        store.handOut(t); await shot("27-gift-refused", 0.6)
        store.asked = Asked(track: t); await shot("27b-actions-friend", 1.2); store.asked = nil; try? await Task.sleep(for: .seconds(1))
        store.user = owner
    }
    /// every screen as a person with some music sees it
    private static func look(_ path: String) async {
        let store = Store.shared, router = Router.shared, player = Player.shared
        func shot(_ name: String, _ wait: Double = 1.6) async { try? await Task.sleep(for: .seconds(wait)); print("SHOT \(name)"); fflush(stdout); try? await Task.sleep(for: .seconds(3)) }
        for _ in 0..<60 where store.chart.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        store.onboarded = false; await shot("01-welcome", 4)
        store.onboarded = true; store.powerAsked = false; await shot("01b-power-high", 3); Power.middle.use(); await shot("01c-power-middle", 2); Power.low.use(); await shot("01d-power-low", 2); Power.high.use(); store.powerAsked = true
        let chart = store.chart
        guard chart.count > 40 else { return }
        store.user = User(JSON(["id": Person.projectOwner, "username": "mef", "displayName": "MEF", "avatar": chart[7].cover]))
        store.forYou = Array(chart[20..<40]); store.likes = Array(chart[3..<30]); store.history = Array(chart[8..<28])
        store.playlists = zip(["В дорогу", "Ночью", "Зал", "Дача"], [4, 9, 2, 14]).compactMap { n, i in Playlist(JSON(["id": "p\(i)", "title": n, "cover": chart[i].cover, "count": i * 9])) }
        store.mixes = [9, 20, 26, 4, 28].map { i in Mix(id: chart[i].artist, title: chart[i].artist, cover: chart[i].cover, names: [chart[i + 3].artist, chart[i + 5].artist].joined(separator: ", ")) }
        store.found = [chart[9], chart[35], chart[8], chart[20], chart[26]].enumerated().map { n, t in Found(kind: n % 2 == 0 ? .artist : .album, id: "f\(n)", title: n % 2 == 0 ? t.artist : t.albumTitle, cover: t.cover) }
        words.friends = zip(["Лёша", "Настя", "Дима", "Соня"], [4, 35, 15, 0]).map { n, i in Person(JSON(["id": n, "username": n.lowercased(), "displayName": n, "avatar": chart[i + 10].cover, "relation": "friend", "nowPlaying": i == 0 ? [String: Any]() : chart[i].body])) }
        store.visual = 2
        await shot("02-home", 4)
        pull(170); await shot("02b-home-up", 1); pull(-110); await shot("02c-home-down", 1); pull(0)
        store.visual = 0; await shot("02d-home-eye", 3)
        store.glassSet = 2; words.tuning = 1; await shot("02e-sheet-half", 2); words.tuning = 2; await shot("02f-sheet-whole", 2); words.tuning = 0; try? await Task.sleep(for: .seconds(1))
        store.visual = 4; await shot("03b-home-heart", 3); store.visual = 5; await shot("03-home-tree", 3)
        router.home = [.likes]; await shot("04-likes", 2.5)
        pull(170); await shot("04b-likes-up", 1); pull(-110); await shot("04c-likes-down", 1)
        if let a = store.albums.dropFirst(5).first ?? store.albums.first { router.home = [.album(a.id, a.title, a.cover)]; await shot("05-album-soon", 0.5); await shot("06-album", 3) }
        if let t = chart.first { router.home = [.artist(t.artistId, t.artist, "")]; await shot("07-artist", 6) }
        for g in 0..<3 {
            store.glassSet = g
            router.home = [.settings]; await shot("08-settings-\(g)"); router.home = [.looks]; await shot("09-looks-\(g)", 1.2); pull(330); await shot("09b-looks-\(g)", 1)
            router.home = []; await shot("09c-home-\(g)", 1.2)
            store.asked = Asked(track: chart[2]); await shot("09d-actions-\(g)", 1.2); store.asked = nil; try? await Task.sleep(for: .seconds(1))
        }
        router.home = [.looks]
        store.visual = 2; await shot("10-looks-ocean", 2)
        router.home = [.youtube]; await shot("10a-youtube-off")
        YouTube.shared.picture(.init(text: "ABC-DEF-GHIJ", link: URL(string: "https://www.google.com/device")!), on: false); await shot("10b-youtube-code")
        YouTube.shared.picture(nil, on: true); await shot("10c-youtube-on"); YouTube.shared.picture(nil, on: false)
        router.home = [.storage]; await shot("10-storage")
        router.home = [.sound]; await shot("11-sound")
        store.sceneOn = true; store.visual = 2
        router.home = []; await shot("12-home-wide", 2); store.sceneOn = false
        router.home = [.likes]; Silence.shared.add(store.likes[1], APIError(code: "AGE_RESTRICTED", message: "")); await shot("10d-needs-youtube", 2); Silence.shared.asks = nil
        Silence.shared.add(store.likes[3], APIError(message: "")); pull(300); await shot("10e-pale", 1.5); router.home = []; for t in store.likes.prefix(5) { Silence.shared.plays(t) }
        router.tab = .friends; await shot("13a-friends")
        router.tab = .library; await shot("13-library", 2); pull(560); await shot("13b-library-low", 1); pull(0)
        router.tab = .search; await shot("14-search", 9)
        words.query = "arctic"; await shot("14b-results", 8); words.query = ""
        router.search = []; router.tab = .home
        words.low = true; await shot("12b-home-low"); words.low = false
        router.home = [.profile(Person.projectOwner)]; await shot("08b-profile", 5); router.home = []
        guard let data = try? Data(contentsOf: URL(filePath: path)) else { return }
        for t in chart.prefix(40) {
            guard let o = try? await API.shared.get("lyrics", Store.lyricsQuery(t)), !o["words"].list.isEmpty else { continue }
            let lines = LyricLine.staged(Lyrics(o).lines)
            guard lines.count > 14, let s = try? Stream(total: data.count, target: Player.cache.appending(path: Store.fileName(t.id) + ".m4a"), read: { r in data.subdata(in: r) }) else { continue }
            print("TOUR words of \(t.title), first line at \(lines[0].start), notes \(lines.filter(\.note).count)")
            player.inject(t, s)
            player.play([t] + chart.filter { $0.id != t.id })
            await shot("15-home-playing", 4)
            router.player = true; player.seek(110); await shot("16-player", 3)
            player.seek(max(0, Double(lines[1].start) / 1000 - 0.3)); words.lyrics = true
            await shot("17-words-start", 1.6)
            let at = Double(lines[9].start) / 1000
            player.seek(at - 1); await shot("18-words", 1.35)
            player.seek(at - 1); await shot("19-words-later", 1.9)
            player.seek(at - 2); try? await Task.sleep(for: .seconds(2))
            let meter = Meter(); meter.start(); try? await Task.sleep(for: .seconds(14)); meter.stop(); print(meter.report); fflush(stdout)
            if let n = lines.first(where: { $0.note }) { player.seek(Double(n.start) / 1000 + Double(n.end - n.start) / 1000 * 0.4); await shot("20-note", 1) }
            player.pause(); await shot("21-words-paused", 1.5); words.lyrics = false; words.queue = true; await shot("22-queue", 1.5)
            store.asked = Asked(track: t); await shot("22b-actions", 1.2); store.asked = nil; try? await Task.sleep(for: .seconds(1))
            words.queue = false; await shot("23-paused", 1.2)
            print("TOUR time \(player.time) playing \(player.playing)")
            await gift(t, path, shot)
            break
        }
        router.player = false; store.user = nil
        try? await Task.sleep(for: .seconds(1))
        store.showAuth = true; await shot("24-auth")
        store.showAuth = false; try? await Task.sleep(for: .seconds(1))
        words.splash = true; await shot("25-splash", 2)
    }
    /// the light on the words, stopped every 180 ms: on pause a picture shows exactly that moment
    private static func sung(_ path: String) async {
        let store = Store.shared, player = Player.shared
        store.onboarded = true; store.powerAsked = true
        for _ in 0..<60 where store.chart.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        guard let data = try? Data(contentsOf: URL(filePath: path)) else { return }
        for t in store.chart.prefix(40) {
            guard let o = try? await API.shared.get("lyrics", Store.lyricsQuery(t)), !o["words"].list.isEmpty else { continue }
            let lines = LyricLine.staged(Lyrics(o).lines)
            guard lines.count > 14, let line = lines.dropFirst(2).first(where: { $0.words.count > 5 }), let s = try? Stream(total: data.count, target: Player.cache.appending(path: Store.fileName(t.id) + ".m4a"), read: { r in data.subdata(in: r) }) else { continue }
            player.inject(t, s); player.play([t])
            try? await Task.sleep(for: .seconds(3))
            Router.shared.player = true
            try? await Task.sleep(for: .seconds(2)); words.lyrics = true
            try? await Task.sleep(for: .seconds(2)); player.pause()
            for i in 0..<4 {
                player.seek(Double(line.start) / 1000 + 0.2 + Double(i) * 0.3)
                try? await Task.sleep(for: .seconds(1.2)); print("SHOT sung-\(i)"); fflush(stdout); try? await Task.sleep(for: .seconds(1.4))
            }
            // how even the page moves while the song plays: its place on every frame, and the largest change of its speed
            player.seek(Double(line.start) / 1000 - 1); player.resume()
            try? await Task.sleep(for: .seconds(2))
            let meter = Meter(); meter.start(); try? await Task.sleep(for: .seconds(14)); meter.stop()
            print(meter.report); fflush(stdout)
            words.lyrics = false; Router.shared.player = false
            // a very quick song: a line every 0.7 s, three words a second and more
            let quick = (0..<60).map { i -> LyricLine in
                let from = 400 + i * 700, text = ["Раз два три четыре пять", "Быстро бежит строка", "Ещё быстрее слова летят вперёд", "Не отставай"][i % 4].split(separator: " ").map(String.init)
                return LyricLine(id: i, start: from, end: from + 680, text: text.joined(separator: " "), words: text.enumerated().map { LyricWord(start: from + $0.offset * 130 + ($0.offset % 2) * 45, end: from + $0.offset * 130 + 120, text: $0.element) })
            }
            words.quick = quick; player.seek(2)
            try? await Task.sleep(for: .seconds(3))
            let second = Meter(); second.start(); try? await Task.sleep(for: .seconds(12)); second.stop(); print("QUICK " + second.report); fflush(stdout)
            for i in 0..<3 { print("SHOT quick-\(i)"); fflush(stdout); try? await Task.sleep(for: .seconds(1.6)) }
            print("SHOT sung-9"); fflush(stdout); try? await Task.sleep(for: .seconds(2))
            return
        }
    }
    @MainActor private final class Meter: NSObject {
        private var link: CADisplayLink?, seen: [(t: Double, y: Double)] = []
        func start() { let l = CADisplayLink(target: self, selector: #selector(tick(_:))); l.add(to: .main, forMode: .common); link = l }
        func stop() { link?.invalidate(); link = nil }
        @objc private func tick(_ l: CADisplayLink) { if let p = LyricPage.now { let y = p.probe; seen.append((CACurrentMediaTime(), y)) } }
        var report: String {
            var speed: [Double] = [], change = 0.0, back = 0, slow = 0
            for i in seen.indices.dropFirst() where seen[i].t - seen[i - 1].t > 0.03 { slow += 1 }
            for i in seen.indices.dropFirst() where seen[i].t - seen[i - 1].t > 0.001 { speed.append((seen[i].y - seen[i - 1].y) / (seen[i].t - seen[i - 1].t)) }
            for i in speed.indices.dropFirst() { change = max(change, abs(speed[i] - speed[i - 1])); if speed[i] > 2 { back += 1 } }
            return "SMOOTH frames=\(seen.count) way=\(Int((seen.first?.y ?? 0) - (seen.last?.y ?? 0))) fastest=\(Int(speed.map(abs).max() ?? 0)) pt/s largest change between frames=\(Int(change)) pt/s backwards=\(back) rough=\(zip(speed, speed.dropFirst()).filter { abs($0 - $1) > 40 }.count) late frames=\(slow) clock moved=\(LyricPage.now?.moved ?? 0)"
        }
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
        // half a second behind the others is caught up without a leap
        let r1 = Rooms.shared.off; player.roomSeek(player.time - 0.5); try? await Task.sleep(for: .seconds(1.6))
        let r2 = Rooms.shared.off; try? await Task.sleep(for: .seconds(8)); say("room: off by \(r1) s, pushed to \(r2) s, after 8 s \(Rooms.shared.off) s")
        Rooms.shared.leave(); player.pause()
        for t in tracks { try? FileManager.default.removeItem(at: Player.cache.appending(path: Store.fileName(t.id) + ".m4a")) }
        fflush(stdout)
    }
}
#endif
