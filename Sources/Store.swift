import AVFoundation
import AuthenticationServices
import SwiftUI

/// Everything the screens share: the account, the likes, the downloads, the settings.
@MainActor @Observable final class Store {
    static let shared = Store()
    private let api = API.shared
    private let defaults = UserDefaults.standard

    var blockRevision = 0
    var silenced: [QuietItem] = []
    var homeLikes = UserDefaults.standard.bool(forKey: "homeLikes") { didSet { defaults.set(homeLikes, forKey:"homeLikes") } }
    var homeLists = UserDefaults.standard.bool(forKey: "homeLists") { didSet { defaults.set(homeLists, forKey:"homeLists") } }
    var activity = UserDefaults.standard.string(forKey: "waveActivity") ?? "" { didSet { defaults.set(activity, forKey:"waveActivity") } }
    var mood = UserDefaults.standard.string(forKey: "waveMood") ?? "" { didSet { defaults.set(mood, forKey:"waveMood") } }
    var waveGenre = UserDefaults.standard.string(forKey: "waveGenre") ?? "" { didSet { defaults.set(waveGenre, forKey:"waveGenre") } }
    var waveLanguage = UserDefaults.standard.string(forKey: "waveLanguage") ?? "" { didSet { defaults.set(waveLanguage, forKey:"waveLanguage") } }
    var user: User?
    var likes: [Track] = [] { didSet { likedIds = Set(likes.map(\.id)) } }
    private(set) var likedIds: Set<String> = []
    /// artists with a heart
    var stars: [Star] = []
    /// a question before many songs are liked, the people of a song, the song that has bleeps: each opens its window
    var many: Many?
    var people: Track?
    var cleaning: Track?
    /// the song that is changed for everybody
    var editing: Track?
    /// a link that is given away in the window of iOS
    var shared: URL?
    /// songs with bleeps that wait for the owner
    var canSwap = false
    var requests = 0
    var playlists: [Playlist] = []
    var history: [Track] = []
    var forYou: [Track] = []
    var chart: [Track] = []
    var albums: [Album] = []
    var homeFailed = false
    var toast: String?
    /// what the message offers to do
    var toastAct: (name: String, run: () -> Void)?
    /// the song whose actions are on the screen
    var asked: Asked?
    /// mixes around the artists you listen to most
    var mixes: [Mix] = []
    /// what was opened from the search, the last one first
    var found = Found.read() { didSet { Found.keep(found) } }
    var showAuth = false
    var onboarded = UserDefaults.standard.bool(forKey: "onboarded") { didSet { defaults.set(onboarded, forKey: "onboarded") } }

    var accent = Color(hex: UserDefaults.standard.object(forKey: "accent") as? Int ?? 0xFFFFFF)
    var visual = UserDefaults.standard.integer(forKey: "visual") { didSet { defaults.set(visual, forKey: "visual") } }
    var discovery = UserDefaults.standard.string(forKey: "discovery") ?? "balanced" { didSet { defaults.set(discovery, forKey: "discovery") } }
    var style = UserDefaults.standard.string(forKey: "style") ?? "" { didSet { defaults.set(style, forKey: "style") } }
    /// snow and the holiday look: on in December and January until you decide
    var winterOn = UserDefaults.standard.object(forKey: "winter") as? Bool ?? [12, 1].contains(Calendar.current.component(.month, from: .now)) { didSet { defaults.set(winterOn, forKey: "winter") } }
    var winter: Bool { winterOn }
    /// how much the phone is asked to do (Power.swift)
    var power = Power(rawValue: UserDefaults.standard.object(forKey: "power") as? Int ?? 2) ?? .high { didSet { defaults.set(power.rawValue, forKey: "power") } }
    var powerAsked = UserDefaults.standard.bool(forKey: "powerAsked") { didSet { defaults.set(powerAsked, forKey: "powerAsked") } }
    /// 0 none, 1 as iOS does it, 2 clear and everywhere (Glass.swift)
    var glassSet = UserDefaults.standard.object(forKey: "glass") as? Int ?? 2 { didSet { defaults.set(glassSet, forKey: "glass") } }
    /// the same after the saving mode
    var glass: Int { Economy.shared.lessGlass ? min(1, glassSet) : glassSet }
    /// 3D to the music
    var sceneOn = UserDefaults.standard.bool(forKey: "scene") { didSet { defaults.set(sceneOn, forKey: "scene") } }
    /// only the ocean fills the page: a figure that follows the lists would be in their way
    var scene: Bool { sceneOn && shownVisual == 2 && !Economy.shared.noScene }
    /// the player: folds of silk in the colours of the cover, and a cover that stands in space
    var silk = UserDefaults.standard.object(forKey: "silk") as? Bool ?? true { didSet { defaults.set(silk, forKey: "silk") } }
    var depth = UserDefaults.standard.object(forKey: "depth") as? Bool ?? true { didSet { defaults.set(depth, forKey: "depth") } }
    var cacheLimit = UserDefaults.standard.object(forKey: "cacheLimit") as? Int ?? 1000 { didSet { defaults.set(cacheLimit, forKey: "cacheLimit") } }
    var autoLiked = UserDefaults.standard.bool(forKey: "autoLiked") { didSet { defaults.set(autoLiked, forKey: "autoLiked"); syncLiked() } }
    var wifiOnly = UserDefaults.standard.object(forKey: "wifiOnly") as? Bool ?? true { didSet { defaults.set(wifiOnly, forKey: "wifiOnly"); syncLiked() } }
    /// the look of the wave: in winter the tree stands in until you choose something yourself
    var shownVisual: Int { let v = visual; return defaults.object(forKey: "visual") == nil && winter ? 5 : v }
    var unread = 0
    var isOwner: Bool { user?.id == Person.projectOwner }
    var figureTint = UserDefaults.standard.integer(forKey:"figureTint") { didSet { defaults.set(figureTint,forKey:"figureTint") } }
    var figureHex = UserDefaults.standard.object(forKey:"figureHex") as? Int ?? 0xFF9ADE { didSet { defaults.set(figureHex,forKey:"figureHex") } }
    var rgb = UserDefaults.standard.bool(forKey:"rgb") { didSet { defaults.set(rgb,forKey:"rgb"); if !rgb { resetHue() } } }
    func resetHue() { accent = Color(hex:defaults.object(forKey:"accent") as? Int ?? 0xFFFFFF) }
    func setAccent(_ hex: Int) { rgb = false; accent = Color(hex: hex); defaults.set(hex, forKey: "accent") }

    /// `keep`: it stays until something else is said
    func say(_ text: String, keep: Bool = false, act: (name: String, run: () -> Void)? = nil) {
        toastAct = act
        toast = text
        if keep { return }
        Task { try? await Task.sleep(for: .seconds(act == nil ? 2.6 : 6)); if toast == text { toast = nil } }
    }
    /// runs a request and shows its error
    func attempt(_ work: @escaping () async throws -> Void) {
        Task { do { try await work() } catch is CancellationError {} catch { say(error.localizedDescription) } }
    }

    func start() async {
        loadDownloads()
        // what was here last time shows at once, also without internet
        let homePage = recall("home")
        if homePage["source"].str == "mef" { chart = homePage["chart"].list.compactMap { Track($0["track"]) } }
        if api.token != nil {
            user = User(recall("me")); likes = Track.list(recall("likes")); history = Track.list(recall("history"))
            stars = recall("stars").list.compactMap { Star($0) }
            playlists = recall("playlists").list.compactMap { Playlist($0) }
            if homePage["source"].str == "mef" { forYou = Track.list(homePage["forYou"]) }
            mixes = defaults.data(forKey: "mixes.v2").flatMap { try? JSONDecoder().decode([Mix].self, from: $0) } ?? []
            do { let me = try await api.get("me"); user = User(me); keep("me", me) }
            catch let e as APIError where e.status == 401 { forget() }
            catch {}
        }
        Task { await Edits.shared.look() }
        async let home: () = loadHome()
        async let library: () = loadLibrary()
        _ = await (home, library)
    }

    func loadHome() async {
        do {
            let generation = blockRevision, identity = api.token
            let o = try await api.get("home")
            guard generation == blockRevision, identity == api.token, o["source"].str == "mef" else { return }
            let new = (Track.list(o["forYou"]), o["chart"].list.compactMap { Track($0["track"]) })
            if new.0 != forYou { forYou = new.0 }
            if new.1 != chart { chart = new.1 }
            albums = o["albums"].list.compactMap { Album($0["album"]) }
            homeFailed = false
            keep("home", o)
            if api.token != nil, let m = try? await api.get("wave/styles", ["v":"2"]) {
                guard generation == blockRevision, identity == api.token else { return }
                let ready = m.list.compactMap { Mix($0) }
                if ready != mixes { mixes = ready; defaults.set(try? JSONEncoder().encode(ready), forKey: "mixes.v2") }
            }
        } catch is CancellationError {} catch { homeFailed = true }
    }
    func loadLibrary() async {
        guard api.token != nil else { likes = []; playlists = []; history = []; stars = []; return }
        synced = .now
        if let o = try? await api.get("me/likes") {
            let new = await Task.detached(priority: .userInitiated) { Track.list(o) }.value
            // the same list again would redraw every row for nothing
            if new != likes { likes = new; keep("likes", o) }
        }
        if let o = try? await api.get("me/artist-likes") { let new = o.list.compactMap { Star($0) }; if new != stars { stars = new }; keep("stars", o) }
        if let o = try? await api.get("me/playlists") { let new = o.list.compactMap { Playlist($0) }; if new != playlists { playlists = new; keep("playlists", o) } }
        if let o = try? await api.get("me/history") { let new = Track.list(o); if new != history { history = new; keep("history", o) } }
        if let o = try? await api.get("notifications") { unread = o["unread"].int; canSwap = o["canSwap"].bool; requests = o["requests"].int; tell(o["news"].list) }
        syncLiked()
    }
    @ObservationIgnored private var synced = Date.distantPast
    /// on every return to the app, but not more often than once in two minutes
    func resync() async { if Date.now.timeIntervalSince(synced) > 120 { await loadLibrary() } }
    /// a newer version of the app, if there is one
    var release = EngineUpdate.cachedRelease()
    func checkRelease() async {
        do { release = try await EngineUpdate.release() }
        catch { }
    }
    func refreshUser() async { if let me = try? await api.get("me") { user = User(me); keep("me", me) } }

    func keepStars() { keep("stars", JSON(stars.map(\.body))) }
    private func page(_ name: String) -> URL { URL.applicationSupportDirectory.appending(path: "page-\(name).json") }
    private func keep(_ name: String, _ o: JSON) {
        let file = page(name)
        Task.detached(priority: .utility) {
            guard let raw = o.raw, let d = try? JSONSerialization.data(withJSONObject: raw) else { return }
            try? d.write(to: file, options: .atomic)
        }
    }
    private func recall(_ name: String) -> JSON { (try? Data(contentsOf: page(name))).map(JSON.parse) ?? JSON(nil) }
    private func forget() {
        api.token = nil; user = nil; likes = []; playlists = []; history = []; mixes = []; silenced = []; chart = []; albums = []; forYou = []; blockRevision += 1; unread = 0; stars = []; canSwap = false; requests = 0
        defaults.removeObject(forKey: "mixes.v2")
        for name in ["home", "me", "likes", "playlists", "history", "stars"] { try? FileManager.default.removeItem(at: page(name)) }
    }

    func toggleLike(_ t: Track) {
        if t.isLocal { return say(tr("Файлы с телефона в «Любимые» не добавить")) }
        guard user != nil else { showAuth = true; return }
        let add = !likedIds.contains(t.id), before = likes
        likes = add ? [t] + likes : likes.filter { $0.id != t.id }
        Task {
            do {
                if add { try await api.call("PUT", "me/likes", body: ["track": t.body]) }
                else { try await api.call("DELETE", "me/likes", query: ["id": t.id]) }
            } catch { likes = before; say(error.localizedDescription) }
        }
    }

    // ---------- account

    private func signedIn(_ r: JSON) async {
        api.token = r["token"].str
        user = User(r["user"])
        showAuth = false
        onboarded = true
        await loadLibrary()
        await loadHome()
    }
    func login(_ login: String, _ password: String) async throws {
        await signedIn(try await api.post("auth/login", ["login": login, "password": password]))
    }
    func register(email: String, username: String, password: String, name: String) async throws {
        await signedIn(try await api.post("auth/register", ["email": email, "username": username, "password": password, "displayName": name]))
    }
    func google(_ session: WebAuthenticationSession) async throws {
        let back = try await session.authenticate(using: URL(string: API.base + "/v1/auth/google/start?app=mef")!, callbackURLScheme: "mef")
        guard let code = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value
        else { throw APIError(message: tr("Google не подтвердил вход")) }
        await signedIn(try await api.post("auth/exchange", ["code": code]))
    }
    func logout() {
        Task {
            _ = try? await api.post("auth/logout")
            forget()
            await loadHome()
        }
    }

    // ---------- the wave: the server's picks, then radio from its seeds, as on Android

    func wave(excluding: [String], style own: String? = nil, continuation: Bool = false) async throws -> [Track] {
        let style = own ?? self.style
        let revision = blockRevision
        let o = try await api.get("wave", ["mix": continuation ? "2" : (own == nil ? "0" : "1"), "exclude": excluding.suffix(150).joined(separator: ","), "style": style, "discovery": discovery, "mood": mood, "activity": activity, "genre":waveGenre, "language": waveLanguage])
        let known = Set(excluding)
        var out = Track.list(o["tracks"]).filter { !known.contains($0.id) }
        if out.count < 12 && !o["strict"].bool {
            var seeds = Track.list(o["seeds"])
            if seeds.isEmpty, !style.isEmpty, let found = try? await Engine.shared.call("search", [style]) { seeds = Array(Track.list(found["tracks"]).prefix(2)) }
            if seeds.isEmpty { seeds = Array(chart.shuffled().prefix(2)) }
            var radio: [Track] = []
            for seed in seeds.prefix(2) {
                if let r = try? await Engine.shared.call("radio", [seed.id]) { let list = Track.list(r); shareVibe(seed, list); radio += [seed] + list }
            }
            // one from the server, one from the radio, and so on
            radio = (try? await allowed(radio)) ?? []
            let picks = out
            let mixed = (0..<max(picks.count, radio.count)).flatMap { i in [i < picks.count ? picks[i] : nil, i < radio.count ? radio[i] : nil].compactMap { $0 } }
            out = (try? await allowed(mixed, ranked:true)) ?? picks
        }
        guard revision == blockRevision else { throw CancellationError() }
        var seen = known
        out = out.filter { seen.insert($0.id).inserted }
        if out.isEmpty { throw APIError(message: tr("Волна пока пуста")) }
        return Array(out.prefix(25))
    }

    /// YouTube's radio for a track is its "same vibe" list: the server keeps it for everyone
    func shareVibe(_ seed: Track, _ list: [Track]) {
        guard !seed.isLocal, list.count >= 5 else { return }
        Task { _ = try? await api.post("related", ["seed": seed.body, "items": list.prefix(50).map(\.body)]) }
    }

    // ---------- downloads

    private(set) var downloads: [Track] = [] { didSet { savedIds = Set((downloads + locals).map(\.id)) } }
    /// audio files from this phone
    private(set) var locals: [Track] = [] { didSet { savedIds = Set((downloads + locals).map(\.id)) } }
    @ObservationIgnored private var savedIds: Set<String> = []
    var loading: [String: Double] = [:] { didSet { Mark.parts(oldValue, loading) } }
    /// a file to give away is being made
    @ObservationIgnored var handing = false
    static let music: URL = {
        var u = URL.applicationSupportDirectory.appending(path: "music")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return u
    }()
    static func fileName(_ id: String) -> String { id.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? String($0) : "~\($0.unicodeScalars.first!.value)" }.joined() }
    static func file(_ id: String, in folder: URL) -> URL? {
        ["m4a.mef", "mp3.mef", "m4a", "mp3", "aac", "wav", "flac", "aif", "aiff", "caf", "m4b", "mp4"].map { folder.appending(path: fileName(id) + "." + $0) }.first { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
    }
    private var index: URL { Store.music.appending(path: "index.json") }
    func loadDownloads() {
        if let d = try? Data(contentsOf: localIndex), let saved = try? JSONDecoder().decode([Track].self, from: d) { locals = saved.filter { Store.file($0.id, in: Store.music) != nil } }
        guard let d = try? Data(contentsOf: index), let saved = try? JSONDecoder().decode([Track].self, from: d) else { return }
        downloads = saved.filter { Store.file($0.id, in: Store.music) != nil }
        // what was saved before songs were sealed, once and quietly
        let plain = downloads.compactMap { Store.file($0.id, in: Store.music) }.filter { !Vault.sealed($0) }
        if !plain.isEmpty { Task.detached(priority: .utility) { for f in plain { do { try Vault.seal(f) } catch { Log.add("seal \(f.lastPathComponent): \(error.localizedDescription)") } } } }
    }
    private var localIndex: URL { Store.music.appending(path: "local.json") }
    private func saveDownloads() { try? JSONEncoder().encode(downloads).write(to: index, options: .atomic) }
    func isSaved(_ t: Track) -> Bool { _ = downloads.count + locals.count; return savedIds.contains(t.id) }
    func download(_ t: Track) {
        guard !isSaved(t), loading[t.id] == nil else { return }
        loading[t.id] = 0
        waiting.append(t)
        guard !working else { return }
        working = true
        // one at a time: the sources slow down whoever takes too much at once
        Task {
            let pass = Pass()
            var done = 0
            while let next = waiting.first {
                pass.renew()
                do { try await fetch(next); done += 1; if done == 1 && waiting.count == 1 { say(tr("Скачано: \(next.title)")) } }
                catch { Log.add("download \(next.id): \(error.localizedDescription)"); Silence.shared.add(next, error, quiet: done > 0); if Silence.shared.asks == nil { say((error as? APIError)?.code == "full" ? error.localizedDescription : tr("«\(next.title)» сейчас не скачать")) } }
                loading[next.id] = nil
                waiting.removeAll { $0.id == next.id }
            }
            if done > 1 { say(tr("Скачано: \(plural(done, "трек", "трека", "треков"))")) }
            working = false
            pass.end()
        }
    }
    @ObservationIgnored private var waiting: [Track] = []
    @ObservationIgnored private var working = false
    private func fetch(_ t: Track) async throws {
        let free = (try? Store.music.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? .max
        guard free > 300 << 20 else { throw APIError(code: "full", message: tr("Память телефона почти заполнена")) }
        if let ready = Store.file(t.id, in: Player.cache) { try FileManager.default.copyItem(at: ready, to: Store.music.appending(path: ready.lastPathComponent)) }
        else if let s = Player.shared.arriving(t), let f = await rest(s, t) { try FileManager.default.copyItem(at: f, to: Store.music.appending(path: f.lastPathComponent)) }
        else { _ = try await Engine.shared.download(t, to: Store.music, name: Store.fileName(t.id)) { [weak self] p in self?.loading[t.id] = p } }
        if let f = Store.file(t.id, in: Store.music), !Vault.sealed(f) { try await Task.detached(priority: .userInitiated) { try Vault.seal(f) }.value }
        // the cover and the words come along, for the time without internet
        if !t.cover.isEmpty, let image = await Images.shared.load(t.cover, 900) { try? image.jpegData(compressionQuality: 0.85)?.write(to: Covers.saved(t.cover)) }
        if let o = try? await api.get("lyrics", Store.lyricsQuery(t)), let raw = o.raw { try? JSONSerialization.data(withJSONObject: raw).write(to: Store.lyricsFile(t)) }
        downloads.insert(t, at: 0)
        saveDownloads()
    }
    /// a track that plays right now is already on its way: its rest is taken without a pause; if that fails, the file is taken anew
    private func rest(_ s: Stream, _ t: Track) async -> URL? {
        let watch = Task { while !Task.isCancelled { loading[t.id] = await s.share(); try? await Task.sleep(for: .milliseconds(200)) } }
        defer { watch.cancel() }
        do { return try await s.file() } catch { Log.add("rest of \(t.id): \(error.localizedDescription)"); return nil }
    }
    static func lyricsQuery(_ t: Track) -> [String: String] { ["id": t.id, "title": t.title, "artist": t.artist, "album": t.albumTitle, "duration": "\(t.durationMs)"] }
    static func lyricsFile(_ t: Track) -> URL { music.appending(path: fileName(t.id) + ".lyrics") }
    @ObservationIgnored private var texts: [String: Lyrics] = [:]
    /// the words of a song that are here already
    private func textKey(_ t: Track) -> String {
        UserDefaults.standard.bool(forKey:"translateLyrics") ? t.id + ":" + Lang.shared.code : t.id
    }
    func text(_ t: Track) -> Lyrics? { texts[textKey(t)] }
    func dropText(_ id: String) { texts = texts.filter { $0.key != id && !$0.key.hasPrefix(id + ":") } }
    func keep(_ l: Lyrics, for t: Track) { if texts.count > 40 { texts = [:] }; texts[textKey(t)] = l }
    /// asked for when a song begins: the page opens with them
    func prepareText(_ t: Track) {
        guard texts[textKey(t)] == nil, !t.isLocal else { return }
        Task { if let o = try? await lyrics(t) { keep(Lyrics(o), for: t) } }
    }
    func lyrics(_ t: Track) async throws -> JSON {
        if t.isLocal { return JSON(nil) }
        var query = Store.lyricsQuery(t)
        if UserDefaults.standard.bool(forKey:"translateLyrics") { query["translate"] = Lang.shared.code }
        do { return try await api.get("lyrics",query) }
        catch let e as APIError { if let d = try? Data(contentsOf: Store.lyricsFile(t)) { return JSON.parse(d) }; throw e }
    }

    /// liked tracks download themselves while the app is open or plays
    private func syncLiked() {
        guard autoLiked, user != nil else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            guard autoLiked, !working, !wifiOnly || !Economy.shared.mobile else { return }
            for t in likes.filter({ !isSaved($0) }).prefix(40) { download(t) }
        }
    }

    /// audio files picked in the Files app are copied into the app
    func replacementKey(_ t: Track) -> String { "replacement." + (user?.id ?? "") + "." + t.id }
    func importFiles(_ urls: [URL], replacing: Track? = nil) async {
        let key = replacing.map { replacementKey($0) }
        var added = 0
        for url in urls {
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            let id = "local-" + UUID().uuidString.lowercased(), to = Store.music.appending(path: id + "." + url.pathExtension.lowercased())
            do {
                try FileManager.default.copyItem(at: url, to: to)
                let asset = AVURLAsset(url: to)
                let seconds = try await asset.load(.duration).seconds
                guard Store.file(id, in: Store.music) != nil, try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw APIError(message: tr("Не аудио")) }
                var title = url.deletingPathExtension().lastPathComponent, artist = tr("Неизвестный исполнитель"), cover = ""
                for item in try await asset.load(.commonMetadata) {
                    if item.commonKey == .commonKeyTitle, let v = try? await item.load(.stringValue), !v.isEmpty { title = v }
                    if item.commonKey == .commonKeyArtist, let v = try? await item.load(.stringValue), !v.isEmpty { artist = v }
                    if item.commonKey == .commonKeyArtwork, let v = try? await item.load(.dataValue) { try? v.write(to: Covers.folder.appending(path: id)); cover = "saved:" + id }
                }
                if let key { defaults.set(id,forKey:key) }
                locals.insert(Track(local: id, title: title, artist: artist, cover: cover, durationMs: seconds.isFinite ? Int(seconds * 1000) : 0), at: 0)
                added += 1
            } catch { try? FileManager.default.removeItem(at: to) }
        }
        try? JSONEncoder().encode(locals).write(to: localIndex, options: .atomic)
        say(added == urls.count ? tr("Добавлено: \(plural(added, "файл", "файла", "файлов"))") : tr("Не получилось добавить \(urls.count - added) из \(urls.count)"))
    }
    nonisolated static func size(_ folder: URL) -> Int {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []).reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
    func clearCache() {
        let playing = Player.shared.track.map { Store.fileName($0.id) }
        for f in (try? FileManager.default.contentsOfDirectory(at: Player.cache, includingPropertiesForKeys: nil)) ?? [] where f.deletingPathExtension().lastPathComponent != playing { try? FileManager.default.removeItem(at: f) }
        Images.shared.clear()
        Recall.clear()
        say(tr("Кэш очищен"))
    }
    func removeDownload(_ t: Track) {
        if let f = Store.file(t.id, in: Store.music) { try? FileManager.default.removeItem(at: f) }
        try? FileManager.default.removeItem(at: Store.lyricsFile(t))
        if t.isLocal {
            try? FileManager.default.removeItem(at: Covers.folder.appending(path: t.id))
            locals.removeAll { $0.id == t.id }
            try? JSONEncoder().encode(locals).write(to: localIndex, options: .atomic)
            return
        }
        try? FileManager.default.removeItem(at: Covers.saved(t.cover))
        downloads.removeAll { $0.id == t.id }
        saveDownloads()
    }
}
