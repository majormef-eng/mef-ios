import SwiftUI

enum Page: Hashable {
    /// what is known of it already: its name and its cover are on the page before it has moved in
    case album(String, String, String), artist(String, String, String), playlist(String, String, String), mix(String, String, String)
    case picks, chart, likes, history, downloads, locals, settings, friends, profile(String), importing, looks, visual, sound, storage, owner, economy, youtube
}

@MainActor @Observable final class Router {
    static let shared = Router()
    enum Tab: Hashable { case home, friends, library, search }
    var tab = Tab.home
    var home: [Page] = []
    var friends: [Page] = []
    var library: [Page] = []
    var search: [Page] = []
    var player = false
    /// how far a finger has drawn the player down, and with what speed it was let go
    var pull: CGFloat = 0
    /// the player stands still over the whole screen: the page under it is not drawn
    var covered = false
    @ObservationIgnored var fall = 0.0
    /// the next opening is not a movement: the player is simply there
    @ObservationIgnored var instant = false
    /// From the player the page is already there when the player slides away: two movements at once would tear.
    func open(_ p: Page) {
        guard player else { return push(p) }
        var now = Transaction()
        now.disablesAnimations = true
        withTransaction(now) { push(p) }
        player = false
    }
    /// when the sheet with the actions has gone
    func after(_ run: @escaping @MainActor (Router) -> Void) { Task { try? await Task.sleep(for: .milliseconds(player ? 420 : 160)); run(self) } }
    /// Songs brought over from another service know their artist and album only by name: the catalog is asked for the rest.
    func artist(of t: Track) {
        if !t.artistId.isEmpty { return open(.artist(t.artistId, t.artist, "")) }
        let name = Router.first(t.artist)
        if name.isEmpty || name == "Неизвестный исполнитель" { return Store.shared.say("Исполнитель не указан") }
        open(.artist("", name, ""))
    }
    func album(of t: Track) {
        if !t.albumId.isEmpty { return open(.album(t.albumId, t.albumTitle, t.cover)) }
        if t.isLocal { return Store.shared.say("Это файл с телефона, у него нет альбома в каталоге") }
        Store.shared.say("Ищу альбом…")
        Store.shared.attempt { [self] in
            let name = Router.first(t.artist).lowercased(), title = t.title.lowercased()
            let list = Track.list(try await Engine.shared.call("search", [t.title + " " + Router.first(t.artist), true])["tracks"]).filter { !$0.albumId.isEmpty }
            let same = list.filter { $0.artist.lowercased().contains(name) }
            guard let hit = same.first(where: { $0.title.lowercased() == title }) ?? same.first(where: { $0.title.lowercased().contains(title) || title.contains($0.title.lowercased()) }) else { throw APIError(message: "Альбом этого трека в каталоге не нашёлся") }
            open(.album(hit.albumId, hit.albumTitle, hit.cover))
        }
    }
    private static func first(_ artists: String) -> String {
        artists.components(separatedBy: CharacterSet(charactersIn: ",;&")).first?.components(separatedBy: " feat").first?.trimmingCharacters(in: .whitespaces) ?? artists
    }
    private func push(_ p: Page) {
        switch tab {
        case .home: home.append(p)
        case .friends: friends.append(p)
        case .library: library.append(p)
        case .search: search.append(p)
        }
    }
}

@main struct MEFApp: App {
    private let store = Store.shared
    @State private var opened = false
    init() {
        Engine.shared.start()
    }
    var body: some Scene {
        WindowGroup {
            ZStack {
                Root()
                #if targetEnvironment(simulator)
                if let t = Tour.words.track { LyricsView(track: t).background(Look.canvas) }
                if !Tour.words.quick.isEmpty { LyricStage(lines: Tour.words.quick, shift: 0, touch: {}).background(.black).zIndex(4) }
                if Tour.words.splash { Splash(hold: true) {}.zIndex(3) }
                #endif
                if !opened { Splash { opened = true }.zIndex(2) }
                if !store.onboarded { Onboarding().transition(.opacity) }
            }
            .animation(.easeInOut(duration: 0.45), value: store.onboarded)
            .tint(store.accent)
            .preferredColorScheme(.dark)
            .task { Images.shared.limit(store.cacheLimit); Player.shared.prepare(); await store.start() }
            #if targetEnvironment(simulator)
            .task { await Tour.run() }
            #endif
            .onOpenURL { url in if url.isFileURL { Task { await store.importFiles([url]) } } }
        }
    }
}

struct Root: View {
    @Bindable private var router = Router.shared
    @Bindable private var store = Store.shared
    @Environment(\.scenePhase) private var phase
    var body: some View {
        TabView(selection: $router.tab) {
            Tab("Главная", systemImage: "house.fill", value: Router.Tab.home) { Stack(path: $router.home) { HomeView() } }
            Tab("Друзья", systemImage: "person.2.fill", value: Router.Tab.friends) { Stack(path: $router.friends) { FriendsHome() } }.badge(store.unread)
            Tab("Медиатека", systemImage: "square.stack.fill", value: Router.Tab.library) { Stack(path: $router.library) { LibraryView() } }
            Tab("Поиск", systemImage: "magnifyingglass", value: Router.Tab.search, role: .search) { Stack(path: $router.search) { SearchView() } }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory { MiniPlayer() }
        .opacity(router.covered ? 0 : 1).accessibilityHidden(router.player)
        .overlay { Curtain().ignoresSafeArea(.keyboard) }
        .sheet(isPresented: $store.showAuth) { AuthView().presentationDetents([.large]).sheetBack() }
        .trackSheet()
        .toasts()
        .onChange(of: phase) { old, new in back(old, new); Pulse.watched = phase != .background; if phase == .active { Task { await store.resync() } } }
    }
}

private extension Root {
    /// A touch on the Dynamic Island only opens the app, iOS does not say more. So whoever comes back to playing music finds the player open.
    func back(_ old: ScenePhase, _ new: ScenePhase) {
        guard old == .background, new != .background, store.onboarded, Player.shared.playing, !router.player else { return }
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard window?.rootViewController?.presentedViewController == nil else { return }
        router.instant = true
        router.player = true
    }
}

struct Stack<Content: View>: View {
    @Binding var path: [Page]
    @ViewBuilder let content: () -> Content
    var body: some View {
        NavigationStack(path: $path) {
            Fresh { content() }.scrollContentBackground(.hidden).background(Look.canvas).navigationDestination(for: Page.self) { page in
                Group {
                    switch page {
                    case .album(let id, let title, let cover): AlbumView(id: id, title: title, cover: cover)
                    case .artist(let id, let name, let cover): ArtistView(id: id, name: name, cover: cover)
                    case .playlist(let id, let title, let cover): PlaylistView(id: id, title: title, cover: cover)
                    case .mix(let id, let title, let cover): MixView(id: id, title: title, cover: cover)
                    case .picks: TrackPage(title: "Для тебя", icon: "sparkles", tracks: Store.shared.forYou)
                    case .chart: ChartView()
                    case .likes: TrackPage(title: "Любимые", icon: "heart.fill", tracks: Store.shared.likes)
                    case .history: TrackPage(title: "История", icon: "clock.fill", tracks: Store.shared.history)
                    case .downloads: TrackPage(title: "Загрузки", icon: "arrow.down.circle.fill", tracks: Store.shared.downloads)
                    case .locals: TrackPage(title: LocalFiles.title, icon: "folder.fill", tracks: Store.shared.locals)
                    case .looks: LooksView()
                    case .visual, .economy: LooksView()
                    case .sound: SoundView()
                    case .storage: StorageView()
                    case .owner: OwnerView()
                    case .youtube: YouTubeView()
                    case .settings: SettingsView()
                    case .friends: FriendsView()
                    case .profile(let ref): ProfileView(ref: ref)
                    case .importing: ImportView()
                    }
                }.scrollContentBackground(.hidden).background(Look.canvas)
            }
        }
    }
}
