import SwiftUI
import AuthenticationServices

/// Everything the screens share: the account, the likes, the downloads, the settings.
@MainActor @Observable final class Store {
    static let shared = Store()
    private let api = API.shared
    private let defaults = UserDefaults.standard

    var user: User?
    var likes: [Track] = [] { didSet { likedIds = Set(likes.map(\.id)) } }
    private(set) var likedIds: Set<String> = []
    var playlists: [Playlist] = []
    var history: [Track] = []
    var forYou: [Track] = []
    var chart: [Track] = []
    var albums: [Album] = []
    var homeFailed = false
    var toast: String?
    var showAuth = false
    var onboarded = UserDefaults.standard.bool(forKey: "onboarded") { didSet { defaults.set(onboarded, forKey: "onboarded") } }

    var accent = Color(hex: UserDefaults.standard.object(forKey: "accent") as? Int ?? 0xFF9ECF)
    var visual = UserDefaults.standard.integer(forKey: "visual") { didSet { defaults.set(visual, forKey: "visual") } }
    var discovery = UserDefaults.standard.string(forKey: "discovery") ?? "balanced" { didSet { defaults.set(discovery, forKey: "discovery") } }
    var style = UserDefaults.standard.string(forKey: "style") ?? "" { didSet { defaults.set(style, forKey: "style") } }
    func setAccent(_ hex: Int) { accent = Color(hex: hex); defaults.set(hex, forKey: "accent") }

    func say(_ text: String) {
        toast = text
        Task { try? await Task.sleep(for: .seconds(2.6)); if toast == text { toast = nil } }
    }
    /// runs a request and shows its error
    func attempt(_ work: @escaping () async throws -> Void) {
        Task { do { try await work() } catch is CancellationError {} catch { say(error.localizedDescription) } }
    }

    func start() async {
        loadDownloads()
        if api.token != nil {
            do { user = User(try await api.get("me")) }
            catch let e as APIError where e.status == 401 { api.token = nil }
            catch {}
        }
        async let home: () = loadHome()
        async let library: () = loadLibrary()
        _ = await (home, library)
    }

    func loadHome() async {
        do {
            let o = try await api.get("home")
            forYou = Track.list(o["forYou"])
            chart = o["chart"].list.compactMap { Track($0["track"]) }
            albums = o["albums"].list.compactMap { Album($0["album"]) }
            homeFailed = false
        } catch is CancellationError {} catch { homeFailed = true }
    }
    func loadLibrary() async {
        guard api.token != nil else { likes = []; playlists = []; history = []; return }
        if let o = try? await api.get("me/likes") { likes = Track.list(o) }
        if let o = try? await api.get("me/playlists") { playlists = o.list.compactMap { Playlist($0) } }
        if let o = try? await api.get("me/history") { history = Track.list(o) }
    }

    func toggleLike(_ t: Track) {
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
        else { throw APIError(message: "Google не подтвердил вход") }
        await signedIn(try await api.post("auth/exchange", ["code": code]))
    }
    func logout() {
        Task {
            _ = try? await api.post("auth/logout")
            api.token = nil; user = nil; likes = []; playlists = []; history = []
            await loadHome()
        }
    }

    // ---------- the wave: the server's picks, then radio from its seeds, as on Android

    func wave(excluding: [String]) async throws -> [Track] {
        let o = (try? await api.get("wave", ["exclude": excluding.suffix(150).joined(separator: ","), "style": style, "discovery": discovery])) ?? JSON(nil)
        let known = Set(excluding)
        var out = Track.list(o["tracks"]).filter { !known.contains($0.id) }
        if out.count < 12 {
            var seeds = Track.list(o["seeds"])
            if seeds.isEmpty { seeds = Array(chart.shuffled().prefix(2)) }
            for seed in seeds.prefix(2) {
                if let r = try? await Engine.shared.call("radio", [seed.id]) { out += [seed] + Track.list(r) }
            }
        }
        var seen = known
        out = out.filter { seen.insert($0.id).inserted }
        if out.isEmpty { throw APIError(message: "Волна пока пуста") }
        return Array(out.prefix(25))
    }

    // ---------- downloads

    private(set) var downloads: [Track] = []
    private(set) var loading: [String: Double] = [:]
    static let music: URL = {
        var u = URL.applicationSupportDirectory.appending(path: "music")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return u
    }()
    static func fileName(_ id: String) -> String { id.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? String($0) : "~\($0.unicodeScalars.first!.value)" }.joined() }
    static func file(_ id: String, in folder: URL) -> URL? {
        ["m4a", "mp3"].map { folder.appending(path: fileName(id) + "." + $0) }.first { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
    }
    private var index: URL { Store.music.appending(path: "index.json") }
    private func loadDownloads() {
        guard let d = try? Data(contentsOf: index), let saved = try? JSONDecoder().decode([Track].self, from: d) else { return }
        downloads = saved.filter { Store.file($0.id, in: Store.music) != nil }
    }
    private func saveDownloads() { try? JSONEncoder().encode(downloads).write(to: index, options: .atomic) }
    func isSaved(_ t: Track) -> Bool { downloads.contains { $0.id == t.id } }
    func download(_ t: Track) {
        guard !isSaved(t), loading[t.id] == nil else { return }
        loading[t.id] = 0
        Task {
            defer { loading[t.id] = nil }
            do {
                if let ready = Store.file(t.id, in: Player.cache) {
                    try FileManager.default.copyItem(at: ready, to: Store.music.appending(path: ready.lastPathComponent))
                } else {
                    _ = try await Engine.shared.download(t, to: Store.music, name: Store.fileName(t.id)) { [weak self] p in self?.loading[t.id] = p }
                }
                downloads.insert(t, at: 0)
                saveDownloads()
                say("Скачано: \(t.title)")
            } catch { say("Не удалось скачать «\(t.title)»") }
        }
    }
    func removeDownload(_ t: Track) {
        if let f = Store.file(t.id, in: Store.music) { try? FileManager.default.removeItem(at: f) }
        downloads.removeAll { $0.id == t.id }
        saveDownloads()
    }
}
