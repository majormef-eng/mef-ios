import SwiftUI

enum Page: Hashable {
    /// what is known of it already: its name and its cover are on the page before it has moved in
    case album(String, String, String), artist(String, String, String), playlist(String, String, String), mix(String, String, String)
    case picks, chart, likes, history, downloads, locals, settings, friends, profile(String), importing, looks, visual, sound, storage, owner, economy, youtube
    case language, requests, access, studio(String, String, String)
}

@MainActor @Observable final class Router {
    static let shared = Router()
    enum Tab: Hashable { case home, friends, library, search }
    var tab = Tab.home
    var home: [Page] = [] { didSet { if home.count > oldValue.count { hush() } } }
    /// Something large is on its way over the first page: the wave behind it stands still for this moment, all the strength
    /// of the phone belongs to the movement.
    private(set) var still = false
    @ObservationIgnored private var quiet: Task<Void, Never>?
    func hush(_ ms: Int = 520) {
        if !still { still = true }
        quiet?.cancel()
        quiet = Task { try? await Task.sleep(for: .milliseconds(ms)); if !Task.isCancelled { still = false } }
    }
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
        // several people: the window asks which of them
        if Router.names(t.artist).count > 1, !t.isLocal { Store.shared.people = t; return }
        if !t.artistId.isEmpty { return open(.artist(t.artistId, t.artist, "")) }
        let name = Router.first(t.artist)
        if name.isEmpty || name == tr("Неизвестный исполнитель") { return Store.shared.say(tr("Исполнитель не указан")) }
        open(.artist("", name, ""))
    }
    func album(of t: Track) {
        if !t.albumId.isEmpty { return open(.album(t.albumId, t.albumTitle, t.cover)) }
        if t.isLocal { return Store.shared.say(tr("Это файл с телефона, у него нет альбома в каталоге")) }
        Store.shared.say(tr("Ищу альбом…"))
        Store.shared.attempt { [self] in
            let name = Router.first(t.artist).lowercased(), title = t.title.lowercased()
            let list = Track.list(try await Engine.shared.call("search", [t.title + " " + Router.first(t.artist), true])["tracks"]).filter { !$0.albumId.isEmpty }
            let same = list.filter { $0.artist.lowercased().contains(name) }
            guard let hit = same.first(where: { $0.title.lowercased() == title }) ?? same.first(where: { $0.title.lowercased().contains(title) || title.contains($0.title.lowercased()) }) else { throw APIError(message: tr("Альбом этого трека в каталоге не нашёлся")) }
            open(.album(hit.albumId, hit.albumTitle, hit.cover))
        }
    }
    static func names(_ artists: String) -> [String] {
        artists.replacingOccurrences(of: " & ", with: ", ").replacingOccurrences(of: "; ", with: ", ").components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    private static func first(_ artists: String) -> String {
        artists.components(separatedBy: CharacterSet(charactersIn: ",;&")).first?.components(separatedBy: " feat").first?.trimmingCharacters(in: .whitespaces) ?? artists
    }
    /// back to the first page of the open part
    func root() { switch tab { case .home: home = []; case .friends: friends = []; case .library: library = []; case .search: search = [] } }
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
    @State private var updateDownloads = false
    @Environment(\.scenePhase) private var scenePhase
    init() {
        #if targetEnvironment(simulator)
        if Tour.studio { return }
        #endif
        Engine.shared.start()
    }
    var body: some Scene {
        WindowGroup {
            #if targetEnvironment(simulator)
            if Tour.studio {
                Tour.StudioScreens().preferredColorScheme(.dark).tint(store.accent)
                    .environment(\.locale, Lang.shared.locale).task { await Tour.run() }
            } else { liveApp }
            #else
            liveApp
            #endif
        }
    }
    private var liveApp: some View {
        Group {
            if let release = store.release, release.required {
                if updateDownloads {
                    NavigationStack {
                        ScrollView {
                            let tracks = store.downloads
                            if tracks.isEmpty { Text(tr("Загрузок нет")).padding() }
                            TrackList(tracks: tracks, tap: { index in
                                if Player.shared.track?.id == tracks[index].id && Player.shared.playing {
                                    Player.shared.pause()
                                } else { Player.shared.play(tracks, at: index) }
                            })
                        }
                        .navigationTitle(tr("Загрузки"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Обновить")) { updateDownloads = false }
                        } }
                    }.task {
                        store.loadDownloads()
                        Player.shared.prepare()
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 20) {
                            Image(systemName: "arrow.down.app")
                                .font(.system(size: 42, weight: .medium))
                                .frame(width: 84, height: 84)
                                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 24))
                                .accessibilityHidden(true)
                            VStack(spacing: 8) {
                                Text(tr("Требуется обновление")).font(.hero(30))
                                Text(tr("Вышла версия \(release.version)")).font(.semi(17)).foregroundStyle(Look.soft)
                            }
                            Text(tr("Скачай на компьютере с mef.mefmajor.win и поставь через Sideloadly."))
                                .font(.body(15)).foregroundStyle(Look.soft)
                            UpdateActions()
                            Button { updateDownloads = true } label: {
                                Label(tr("Загрузки"), systemImage: "arrow.down.circle")
                                    .font(.semi(16)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
                            }.buttonStyle(.plain)
                        }
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .frame(maxWidth: 390).padding(24)
                        .frame(maxWidth: .infinity)
                    }
                    .defaultScrollAnchor(.center, for: .alignment)
                    .background(Look.canvas.ignoresSafeArea())
                }
            } else {
                ZStack {
                    Root()
                    #if targetEnvironment(simulator)
                    if let t = Tour.words.track { LyricsView(track: t).background(Look.canvas) }
                    if !Tour.words.quick.isEmpty { LyricStage(lines: Tour.words.quick, shift: 0, touch: {}).background(.black).zIndex(4) }
                    if Tour.words.splash { Splash(hold: true) {}.zIndex(3) }
                    #endif
                    if !opened { Splash { opened = true }.zIndex(2) }
                    if !store.onboarded { Onboarding().transition(.opacity) }
                    else if !store.powerAsked, opened { PowerPage { store.powerAsked = true }.transition(.opacity).zIndex(1).onAppear { if UserDefaults.standard.object(forKey: "power") == nil, Power.fits != .high { Power.fits.use() } } }
                }
                .animation(.easeInOut(duration: 0.45), value: store.onboarded).animation(.easeInOut(duration: 0.45), value: store.powerAsked || !opened)
                .tint(store.accent)
                .preferredColorScheme(.dark)
                .overlay { LiveAccent() }
                .overlay { SwitcherMark().ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) }
                .task { Images.shared.limit(store.cacheLimit); Player.shared.prepare(); await store.start() }
                #if targetEnvironment(simulator)
                .task { await Tour.run() }
                #endif
                .environment(\.locale, Lang.shared.locale)
                .onOpenURL { url in
                    if url.isFileURL { Task { await store.importFiles([url]) } }
                    // mef://playlist/<id>, from the page of a shared playlist
                    else if url.scheme == "mef", url.host() == "track" { store.open(link: url.lastPathComponent) }
                    else if url.scheme == "mef", url.host() == "playlist", UUID(uuidString: url.lastPathComponent) != nil { Router.shared.open(.playlist(url.lastPathComponent.lowercased(), "", "")) }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: store.release?.required == true, initial: true) { _, required in
            if required { Player.shared.pause() } else { updateDownloads = false }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await store.checkRelease()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

/// The mark travels with the window. In portrait it sits underneath the camera
/// housing until the system moves the app away from the top of the screen.
private struct SwitcherMark: UIViewRepresentable {
    @Environment(\.scenePhase) private var phase

    final class Host: UIView {
        private let mark = UILabel()
        var inactive = false
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            mark.text = "MEF"
            mark.textAlignment = .center
            mark.textColor = .white
            mark.layer.shadowColor = UIColor.black.cgColor
            mark.layer.shadowOpacity = 0.55
            mark.layer.shadowOffset = CGSize(width: 0, height: 1)
            mark.layer.shadowRadius = 2
            addSubview(mark)
        }
        required init?(coder: NSCoder) { return nil }
        override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); setNeedsLayout() }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let window else { return }
            let top = window.safeAreaInsets.top
            let portrait = window.bounds.height > window.bounds.width
            let cutout = traitCollection.userInterfaceIdiom == .phone && window.safeAreaInsets.bottom > 0 && (44...66).contains(top)
            mark.isHidden = !portrait || (!cutout && !inactive)
            guard !mark.isHidden else { return }
            let island = cutout && top >= 51
            mark.font = .systemFont(ofSize: island ? 18 : 15, weight: .black)
            mark.sizeToFit()
            let y = island ? top * 0.5 : (cutout ? 15 : max(12, top * 0.5))
            mark.center = convert(CGPoint(x: window.bounds.midX, y: y), from: window)
        }
    }
    func makeUIView(context: Context) -> Host { Host(frame: .zero) }
    func updateUIView(_ view: Host, context: Context) {
        view.inactive = phase != .active
        view.setNeedsLayout()
    }
}

/// The pages under the player. They do not know whether it is open: opening it makes nothing here again.
private struct Pages: View {
    @Bindable private var router = Router.shared
    private let store = Store.shared
    var body: some View {
        let flat = store.glass == 0
        TabView(selection: $router.tab) {
            Tab(tr("Главная"), systemImage: "house.fill", value: Router.Tab.home) { Stack(path: $router.home) { HomeView() } }
            Tab(tr("Друзья"), systemImage: "person.2.fill", value: Router.Tab.friends) { Stack(path: $router.friends) { FriendsHome() } }.badge(store.unread)
            Tab(tr("Медиатека"), systemImage: "square.stack.fill", value: Router.Tab.library) { Stack(path: $router.library) { LibraryView() } }
            Tab(tr("Поиск"), systemImage: "magnifyingglass", value: Router.Tab.search, role: .search) { Stack(path: $router.search) { SearchView() } }
        }
        // a bar that folds up changes the height of every page by 49 points, and an opened page jumps by them
        .tabBarMinimizeBehavior(.never)
        .modifier(Mini(on: !flat))
        .overlay(alignment: .bottom) { if flat { FlatBar().transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .animation(.smooth(duration: 0.35), value: flat)
    }
}
private struct Mini: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) { content.tabViewBottomAccessory(isEnabled: on) { MiniPlayer() } } else { content.tabViewBottomAccessory { if on { MiniPlayer() } } }
    }
}
/// The bar of iOS is always glass. Whoever wants none gets this one: the same places, a plain ground.
private struct FlatBar: View {
    static let height: CGFloat = 116
    private let router = Router.shared, store = Store.shared
    var body: some View {
        VStack(spacing: 6) {
            MiniPlayer().frame(height: 54).background(Look.raised, in: .rect(cornerRadius: 14, style: .continuous)).padding(.horizontal, 8)
            HStack(spacing: 0) {
                tab(.home, tr("Главная"), "house.fill"); tab(.friends, tr("Друзья"), "person.2.fill", store.unread); tab(.library, tr("Медиатека"), "square.stack.fill"); tab(.search, tr("Поиск"), "magnifyingglass")
            }.frame(height: 50)
        }.padding(.top, 6).frame(height: FlatBar.height, alignment: .top)
            .background { Color(hex: 0x0E0E0F).overlay(alignment: .top) { Rectangle().fill(Look.line).frame(height: 0.5) }.ignoresSafeArea(edges: .bottom) }
            .ignoresSafeArea(.keyboard)
    }
    private func tab(_ t: Router.Tab, _ name: String, _ icon: String, _ count: Int = 0) -> some View {
        let on = router.tab == t
        return Button { on ? router.root() : (router.tab = t) } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 21, weight: .medium)).frame(height: 26)
                    .overlay(alignment: .topTrailing) { if count > 0 { Text("\(count)").font(.semi(11)).foregroundStyle(.white).padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17).background(.red, in: .capsule).offset(x: 11, y: -5) } }
                Text(name).font(.medium(10.5))
            }.foregroundStyle(on ? store.accent : .white.opacity(0.5)).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
        }.buttonStyle(Press(0.9)).accessibilityAddTraits(on ? .isSelected : [])
    }
    /// a page ends above the bar
    struct Floor: ViewModifier {
        func body(content: Content) -> some View {
            let flat = Store.shared.glass == 0
            content.toolbarVisibility(flat ? .hidden : .automatic, for: .tabBar).safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: flat ? FlatBar.height : 0).allowsHitTesting(false) }
        }
    }
}
/// What is wholly behind the player is not drawn.
private struct Veil: ViewModifier {
    private let router = Router.shared
    func body(content: Content) -> some View { content.opacity(router.covered ? 0 : 1).accessibilityHidden(router.player) }
}

struct Root: View {
    @Bindable private var store = Store.shared
    fileprivate var router: Router { Router.shared }
    @Environment(\.scenePhase) private var phase
    var body: some View {
        Pages().modifier(Veil())
        .overlay { Curtain().ignoresSafeArea(.keyboard) }
        .sheet(isPresented: $store.showAuth) { AuthView().presentationDetents([.tall]).sheetBack() }
        .trackSheet()
        .toasts()
        .alert(tr("Добавить в «Любимые» все песни: \(store.many?.tracks.count ?? 0)?"), isPresented: Binding(get: { store.many != nil }, set: { if !$0 { store.many = nil } }), presenting: store.many) { m in
            Button(tr("Добавить")) { store.likeMany(m.tracks) }
            Button(tr("Отмена"), role: .cancel) {}
        }
        .onChange(of: phase) { old, new in back(old, new); Pulse.watched = phase != .background; if phase == .active { Task { await store.resync(); await YouTube.shared.sync(); await Edits.shared.look() } } }
        .task(id: store.user?.id) { await YouTube.shared.sync() }
        .task { await Edits.shared.watch() }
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
            Fresh { content() }.modifier(FlatBar.Floor()).scrollContentBackground(.hidden).background(Look.canvas).navigationDestination(for: Page.self) { page in
                Group {
                    switch page {
                    case .album(let id, let title, let cover): AlbumView(id: id, title: title, cover: cover)
                    case .artist(let id, let name, let cover): ArtistView(id: id, name: name, cover: cover)
                    case .playlist(let id, let title, let cover): PlaylistView(id: id, title: title, cover: cover)
                    case .mix(let id, let title, let cover): MixView(id: id, title: title, cover: cover)
                    case .picks: TrackPage(title: tr("Для тебя"), icon: "sparkles", tracks: Store.shared.forYou)
                    case .chart: ChartView()
                    case .likes: TrackPage(title: tr("Любимые"), icon: "heart.fill", tracks: Store.shared.likes, categories: true)
                    case .history: ListeningHistory()
                    case .downloads: TrackPage(title: tr("Загрузки"), icon: "arrow.down.circle.fill", tracks: Store.shared.downloads)
                    case .locals: TrackPage(title: LocalFiles.title, icon: "folder.fill", tracks: Store.shared.locals)
                    case .looks: LooksView()
                    case .visual, .economy: LooksView()
                    case .sound: SoundView()
                    case .storage: StorageView()
                    case .owner: OwnerView()
                    case .youtube: YouTubeView()
                    case .language: LanguageView()
                    case .requests: RequestsView()
                    case .access: AccessView()
                    case .studio(let id, let name, let cover): StudioView(id: id, name: name, face: cover)
                    case .settings: SettingsView()
                    case .friends: FriendsView()
                    case .profile(let ref): ProfileView(ref: ref)
                    case .importing: ImportView()
                    }
                }.modifier(FlatBar.Floor()).scrollContentBackground(.hidden).background(Look.canvas)
            }
        }
    }
}
