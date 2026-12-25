import SwiftUI

struct HomeView: View {
    private let store = Store.shared
    private let player = Player.shared
    @State private var others = false
    @State private var period = "week"
    @State private var charts: [String: [Track]] = [:]
    @State private var tuning = false
    @State private var room = false
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                if store.winter { NewYear().padding(.top, 10) }
                hero
                if let new = store.release { NewVersion(release: new).padding(.horizontal, 20).padding(.bottom, 6) }
                Picker("Что показать", selection: $others) { Text("Для тебя").tag(false); Text("Слушают другие").tag(true) }
                    .pickerStyle(.segmented).padding(.horizontal, 20).padding(.vertical, 14).cascade(3)
                if store.homeFailed && store.forYou.isEmpty && store.chart.isEmpty {
                    Notice(icon: "wifi.slash", title: "Нет связи с сервером", text: "Скачанная музыка есть в медиатеке.") { Task { await store.loadHome() } }
                } else {
                    Group { if others { VStack(spacing: 0) { chart } } else { VStack(spacing: 0) { picks } } }.transition(.opacity)
                }
            }.padding(.bottom, 24).animation(.smooth(duration: 0.3), value: others).animation(.smooth(duration: 0.3), value: period)
        }
        .toolbar(.hidden, for: .navigationBar)
        // the list melts away under the clock
        .overlay(alignment: .top) { LinearGradient(colors: [Look.canvas.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom).frame(height: 14).ignoresSafeArea(edges: .top).allowsHitTesting(false) }
        .refreshable { await store.loadHome() }
        .sheet(isPresented: $tuning) { WaveSettings().presentationDetents([.medium, .large]).sheetBack() }
        .sheet(isPresented: $room) { RoomView().presentationDetents([.medium, .large]).sheetBack() }
    }
    private var header: some View {
        HStack {
            BrandMark(icon: .mark(store.accent)).frame(width: 66, height: 66).frame(width: 34, height: 40).offset(x: -1).accessibilityHidden(true)
            Spacer()
            Button { if store.user == nil { store.showAuth = true } else { Router.shared.open(.profile("me")) } } label: {
                if let u = store.user { Avatar(url: u.avatar, name: u.name, side: 40, hat: true) }
                else { Image(systemName: "person.fill").font(.system(size: 17)).foregroundStyle(Look.text).frame(width: 40, height: 40).pane(20, touch: true) }
            }.buttonStyle(Press()).accessibilityLabel(store.user == nil ? "Войти" : "Профиль")
        }.padding(.horizontal, 20).padding(.top, 10).zIndex(1)
    }
    private var hero: some View {
        let on = player.isWave && player.playing
        return VStack(alignment: .leading, spacing: 0) {
            Text("Моя").font(.hero(54)).foregroundStyle(Look.text).thump(0.7).cascade(0)
            Text("Волна").font(.hero(54)).foregroundStyle(store.accent).thump(1.2).cascade(1)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button { player.isWave ? player.toggle() : player.playWave() } label: {
                        Label(on ? "Пауза" : "Слушать", systemImage: on ? "pause.fill" : "play.fill").font(.semi(16)).foregroundStyle(Look.onAccent).lineLimit(1).fixedSize().padding(.horizontal, 6).padding(.vertical, 5)
                            .contentTransition(.symbolEffect(.replace))
                    }.main()
                    Button { tuning = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 26, height: 30) }.soft().accessibilityLabel("Настроить волну")
                    Button { room = true } label: {
                        HStack(spacing: 6) { Image(systemName: "person.2.wave.2.fill"); if let r = Rooms.shared.room { Text("\(r.count)").font(.semi(15)).monospacedDigit().contentTransition(.numericText()) } }
                            .foregroundStyle(Rooms.shared.room == nil ? Look.text : store.accent).frame(minWidth: 26, minHeight: 30)
                    }.soft().accessibilityLabel("Слушать вместе")
                    Button { player.playWave() } label: { Image(systemName: "arrow.clockwise").frame(width: 26, height: 30) }.soft().accessibilityLabel("Новая волна")
                }
            }.padding(.top, 18).cascade(2)
        }
        .font(.system(size: 17, weight: .semibold)).padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // the ocean is the whole place, not a picture in its corner: from the top of the screen down to the list
            if store.shownVisual == 2, !store.scene {
                WaveView(mode: 2, playing: on).padding(.top, -124).padding(.bottom, -56)
                    .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2), .init(color: .black, location: 0.66), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom).padding(.top, -124).padding(.bottom, -56) }
                    .allowsHitTesting(false)
            }
        }
        .background(alignment: .topTrailing) {
            if store.shownVisual != 2 || store.scene { ZStack {
                RadialGradient(colors: [store.accent.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: 170).frame(width: 340, height: 340)
                if !store.scene || store.shownVisual == 5 { WaveView(mode: store.shownVisual, playing: on).frame(width: 236, height: 200) }
            }.frame(width: 236, height: 200).offset(x: 14, y: -32) }
        }
    }
    @ViewBuilder private var picks: some View {
        let list = store.forYou.isEmpty ? Array(store.chart.prefix(20)) : store.forYou
        if list.isEmpty { ProgressView().frame(height: 200) } else { TrackList(tracks: list) }
        if !store.history.isEmpty {
            Heading("Недавно слушал")
            Shelf(items: Array(store.history.prefix(15))) { t in
                Button { player.play(store.history, at: store.history.firstIndex(of: t) ?? 0) } label: { Card(title: t.title, note: t.artist, cover: t.cover, side: 124) }.buttonStyle(Press())
            }
        }
    }
    @ViewBuilder private var chart: some View {
        Picker("Период", selection: $period) { Text("Сегодня").tag("today"); Text("Неделя").tag("week"); Text("Месяц").tag("month"); Text("Всё время").tag("all") }
            .pickerStyle(.segmented).padding(.horizontal, 20).padding(.bottom, 10)
        let list = charts[period] ?? (period == "week" ? store.chart : [])
        Group { if list.isEmpty { ProgressView().frame(height: 200) } else { TrackList(tracks: list, ranked: true) } }
            .task(id: period) {
                guard charts[period] == nil else { return }
                do { charts[period] = try await API.shared.get("charts/month", ["period": period])["items"].list.compactMap { Track($0["track"]) } }
                catch is CancellationError {} catch { store.say(error.localizedDescription) }
            }
        if !store.albums.isEmpty {
            Heading("Популярные альбомы")
            Shelf(items: store.albums) { a in PageLink(value: Page.album(a.id, a.title)) { Card(title: a.title, note: a.artist, cover: a.cover) }.buttonStyle(Press()) }
        }
    }
}

struct WaveSettings: View {
    @Bindable private var store = Store.shared
    @State private var style = Store.shared.style
    @State private var styles: [String] = []
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("Какую музыку включать") {
                    Picker("Подбор", selection: $store.discovery) { Text("Баланс").tag("balanced"); Text("Больше открытий").tag("fresh"); Text("Знакомые треки").tag("familiar") }.pickerStyle(.inline).labelsHidden()
                }
                Section("В стиле") {
                    if !styles.isEmpty { Picker("Твои исполнители", selection: $style) { Text("Любой").tag(""); ForEach(styles, id: \.self) { Text($0).tag($0) }; if !style.isEmpty, !styles.contains(style) { Text(style).tag(style) } } }
                    TextField("Исполнитель или жанр", text: $style)
                }
            }
            .task { if let o = try? await API.shared.get("wave/styles") { styles = o.list.map { $0["id"].str } } }
            .navigationTitle("Моя волна").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { store.style = style.trimmingCharacters(in: .whitespaces); dismiss() } } }
        }
    }
}

struct SearchView: View {
    @State private var query = ""
    @State private var tracks: [Track] = []
    @State private var albums: [Album] = []
    @State private var artists: [Album] = []
    @State private var busy = false
    @State private var error: String?
    @State private var run = 0
    @AppStorage("searches") private var saved = ""
    private var recent: [String] { saved.split(separator: "\n").map(String.init) }
    @State private var shown = ""
    private func show(_ o: JSON) {
        withAnimation(.smooth(duration: 0.25)) {
            tracks = Track.list(o["tracks"]); albums = o["albums"].list.compactMap { Album($0) }; artists = o["artists"].list.compactMap { Album($0) }
        }
        shown = query.trimmingCharacters(in: .whitespaces)
    }
    var body: some View {
        ScrollView {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                if recent.isEmpty { Notice(icon: "magnifyingglass", title: "Найди музыку", text: "Треки, альбомы и исполнители.") }
                else {
                    HStack { Text("Ты искал").font(.bold(18)); Spacer(); Button("Очистить") { saved = "" }.font(.semi(14)) }.padding(20)
                    ForEach(recent, id: \.self) { q in
                        Button { query = q } label: { Label(q, systemImage: "clock").font(.semi(15)).foregroundStyle(Look.text).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 13).sheet(16).contentShape(.rect).rowEdge() }.buttonStyle(Press()).cascade(recent.firstIndex(of: q) ?? 0)
                    }
                }
            } else if busy && tracks.isEmpty { ProgressView().controlSize(.large).frame(height: 300) }
            else if let error { Notice(icon: "wifi.slash", title: "Поиск не ответил", text: error) { run += 1 } }
            else if tracks.isEmpty && albums.isEmpty { Notice(icon: "magnifyingglass", title: "Ничего не нашлось", text: "Попробуй написать иначе.") }
            else {
                if !artists.isEmpty { Heading("Исполнители"); Shelf(items: artists) { a in PageLink(value: Page.artist(a.id, a.title)) { Card(title: a.title, note: "Исполнитель", cover: a.cover, side: 104) }.buttonStyle(Press()) } }
                if !albums.isEmpty { Heading("Альбомы"); Shelf(items: albums) { a in PageLink(value: Page.album(a.id, a.title)) { Card(title: a.title, note: a.artist, cover: a.cover, side: 130) }.buttonStyle(Press()) } }
                Heading("Треки")
                TrackList(tracks: tracks)
            }
        }
        .navigationTitle("Поиск")
        .searchable(text: $query, prompt: "Треки, альбомы, исполнители")
        .task(id: "\(run) \(query)") {
            let q = query.trimmingCharacters(in: .whitespaces)
            error = nil
            guard !q.isEmpty else { tracks = []; albums = []; artists = []; return }
            if q != shown { shown = "" }
            do {
                // the same words as before: the old answer at once, the new one after it
                let key = "search " + q.lowercased()
                if let old = await Recall.read(key) { show(old) }
                try await Task.sleep(for: .milliseconds(350))
                busy = true
                let o = try await Engine.shared.call("search", [q, true])
                try Task.checkCancellation()
                show(o)
                Recall.keep(key, o)
                busy = false
                saved = ([q] + recent.filter { $0.lowercased() != q.lowercased() }).prefix(12).joined(separator: "\n")
                _ = try? await API.shared.post("events/search", ["query": q])
            } catch is CancellationError {} catch { busy = false; if tracks.isEmpty && albums.isEmpty { self.error = error.localizedDescription } }
        }
    }
}

struct LibraryView: View {
    private let store = Store.shared
    @State private var naming = false
    @State private var renaming: Playlist?
    @State private var name = ""
    var body: some View {
        ScrollView {
            HStack {
                Text("Медиатека").font(.hero(28)).foregroundStyle(Look.text).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { Router.shared.open(.settings) } label: { Image(systemName: "gearshape.fill").font(.system(size: 17)).foregroundStyle(Look.text).frame(width: 40, height: 40).pane(20, touch: true) }
                    .buttonStyle(Press()).accessibilityLabel("Настройки")
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                tile("Любимые", "heart.fill", store.accent, plural(store.likes.count, "трек", "трека", "треков"), .likes, needsUser: true).cascade(0)
                tile("Загрузки", "arrow.down.circle.fill", Color(hex: 0x81C6DA), plural(store.downloads.count, "трек", "трека", "треков"), .downloads).cascade(1)
                tile("С телефона", "folder.fill", Color(hex: 0x8BEFA6), plural(store.locals.count, "файл", "файла", "файлов"), .locals).cascade(2)
                tile("История", "clock.fill", Color(hex: 0xEDA47D), "Что слушал", .history, needsUser: true).cascade(3)
                tile("Друзья", "person.2.fill", Color(hex: 0xC6A2FF), store.unread > 0 ? "Новых: \(store.unread)" : "Кто что слушает", .friends, needsUser: true).cascade(4)
                tile("Перенести", "arrow.left.arrow.right", Color(hex: 0x8E9BFF), "Из других сервисов", .importing, needsUser: true).cascade(5)
            }.padding(.horizontal, 20).padding(.top, 8)
            if store.isOwner {
                Button { Router.shared.open(.owner) } label: {
                    HStack(spacing: 12) { Crown(side: 18); Text("Разметка по словам").font(.semi(16)); Spacer(); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)) }
                        .foregroundStyle(Crown.gold).padding(16).pane(20, tint: Crown.gold.opacity(0.12), touch: true)
                }.buttonStyle(Press()).padding(.horizontal, 20).padding(.top, 12).cascade(6)
            }
            HStack {
                Text("Плейлисты").font(.hero(20))
                Spacer()
                Button { store.user == nil ? (store.showAuth = true) : (naming = true) } label: { Image(systemName: "plus") }.soft().accessibilityLabel("Новый плейлист")
            }.padding(.horizontal, 20).padding(.top, 26)
            LazyVStack(spacing: 4) {
                ForEach(store.playlists) { p in
                    PageLink(value: Page.playlist(p.id, p.title)) {
                        HStack(spacing: 13) {
                            Cover(url: p.cover).frame(width: 56)
                            VStack(alignment: .leading, spacing: 3) { Text(p.title).font(.semi(15)).foregroundStyle(Look.text); Text(plural(p.count, "трек", "трека", "треков")).font(.body(13)).foregroundStyle(Look.dim) }
                            Spacer()
                        }.padding(8).sheet(18).rowEdge().cascade(7)
                    }.buttonStyle(Press())
                    .contextMenu { Button("Переименовать", systemImage: "pencil") { name = p.title; renaming = p }; Button("Удалить", systemImage: "trash", role: .destructive) { store.attempt { try await API.shared.call("DELETE", "playlists/\(p.id)"); await store.loadLibrary() } } }
                }
            }
            if store.playlists.isEmpty { Text("Здесь появятся твои плейлисты.").font(.body(15)).foregroundStyle(Look.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10) }
            Color.clear.frame(height: 24)
        }
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await store.loadLibrary() }
        .alert("Название плейлиста", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { p in
            TextField("Название", text: $name)
            Button("Сохранить") { let t = name; name = ""; store.attempt { try await API.shared.call("PATCH", "playlists/\(p.id)", body: ["title": t]); await store.loadLibrary() } }
            Button("Отмена", role: .cancel) { name = "" }
        }
        .alert("Новый плейлист", isPresented: $naming) {
            TextField("Название", text: $name)
            Button("Создать") { let t = name; name = ""; store.attempt { try await API.shared.post("me/playlists", ["title": t]); await store.loadLibrary() } }
            Button("Отмена", role: .cancel) {}
        }
    }
    private func tile(_ title: String, _ icon: String, _ color: Color, _ note: String, _ page: Page, needsUser: Bool = false) -> some View {
        Button { needsUser && store.user == nil ? (store.showAuth = true) : Router.shared.open(page) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: icon).font(.system(size: 30)).foregroundStyle(color).frame(height: 60, alignment: .top)
                Text(title).font(.semi(16)).foregroundStyle(Look.text)
                Text(note).font(.body(13)).foregroundStyle(Look.soft)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(LinearGradient(colors: [color.opacity(0.3), color.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 24))
            .pane(24, touch: true)
            .overlay(Frost().clipShape(.rect(cornerRadius: 24)))
        }.buttonStyle(Press())
    }
}

/// a list of tracks with its own search: likes, history, downloads, albums, playlists
struct TrackPage: View {
    let title: String
    var icon = "music.note"
    var cover = ""
    var note = ""
    let tracks: [Track]
    /// takes a track out of a playlist of yours
    var remove: ((Track) -> Void)?
    @State private var filter = ""
    @State private var picking = false
    var body: some View {
        let shown = filter.isEmpty ? tracks : tracks.filter { ($0.title + " " + $0.artist).localizedCaseInsensitiveContains(filter) }
        ScrollView {
            VStack(spacing: 14) {
                Group {
                    if cover.isEmpty {
                        RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: [Store.shared.accent, Look.raised], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(Image(systemName: icon).font(.system(size: 64)).foregroundStyle(.white)).frame(width: 170, height: 170)
                    } else { Cover(url: cover, size: 544, corner: 18).frame(width: 220) }
                }.shadow(color: .black.opacity(0.4), radius: 24, y: 10)
                if title == LocalFiles.title { Button { picking = true } label: { Label("Добавить файлы", systemImage: "plus").font(.semi(15)).padding(.vertical, 4) }.soft() }
                Text(title).font(.hero(24)).multilineTextAlignment(.center)
                Text([note, plural(tracks.count, "трек", "трека", "треков")].filter { !$0.isEmpty }.joined(separator: ", ")).font(.body(14)).foregroundStyle(Look.dim)
                if !tracks.isEmpty {
                    HStack(spacing: 10) {
                        Button { Player.shared.play(shown) } label: { Label("Слушать", systemImage: "play.fill").font(.semi(16)).foregroundStyle(Look.onAccent).padding(.horizontal, 8).padding(.vertical, 5) }.main()
                        Button { Player.shared.play(shown.shuffled()) } label: { Image(systemName: "shuffle").frame(width: 26, height: 30) }.soft().accessibilityLabel("Перемешать")
                        if title != LocalFiles.title { Button { tracks.forEach { Store.shared.download($0) } } label: { Image(systemName: "arrow.down").frame(width: 26, height: 30) }.soft().accessibilityLabel("Скачать всё") }
                    }
                }
            }.padding(20).frame(maxWidth: .infinity)
            if tracks.isEmpty { Notice(icon: icon, title: "Здесь пока пусто", text: title == LocalFiles.title ? "Добавь музыку из приложения «Файлы»: MP3, M4A, FLAC или WAV." : "Треки появятся, когда ты их добавишь.") } else { TrackList(tracks: shown, remove: remove) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { r in if let urls = try? r.get() { Task { await Store.shared.importFiles(urls) } } }
        .background {
            if !cover.isEmpty {
                VStack(spacing: 0) { Backdrop(url: cover, dim: 0.2).frame(height: 620); Spacer(minLength: 0) }.mask(LinearGradient(stops: [.init(color: .black, location: 0.16), .init(color: .clear, location: 0.66)], startPoint: .top, endPoint: .bottom)).ignoresSafeArea()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: "Поиск по трекам")
    }
}

struct AlbumView: View {
    let id: String, title: String
    var body: some View {
        Loader(key: "album " + id, load: { try await Engine.shared.call("album", [id]) }, make: {
            guard let a = Album($0) else { throw APIError(message: "Альбом не найден") }
            return a
        }) { a in TrackPage(title: a.title, cover: a.cover, note: a.year > 0 ? "\(a.artist), \(a.year)" : a.artist, tracks: a.tracks) }
    }
}

enum LocalFiles { static let title = "С телефона" }

struct PlaylistView: View {
    let id: String, title: String
    @State private var gone: Set<String> = []
    var body: some View {
        Loader(key: "playlist " + id, load: { try await API.shared.get("playlists/\(id)") }, make: {
            guard let p = Playlist($0) else { throw APIError(message: "Плейлист не найден") }
            return p
        }) { p in
            TrackPage(title: p.title, icon: "music.note.list", cover: p.cover, tracks: p.tracks.filter { !gone.contains($0.id) }, remove: p.mine ? { t in
                Store.shared.attempt { try await API.shared.call("DELETE", "playlists/\(id)/tracks", query: ["id": t.id]); gone.insert(t.id); await Store.shared.loadLibrary() }
            } : nil)
        }
    }
}

struct ArtistView: View {
    let id: String, name: String
    @State private var full = false
    var body: some View {
        Loader(key: "artist " + (id.isEmpty ? name : id), load: { () async throws -> JSON in
            var id = id
            // the profile's favourites come with a name only
            if id.isEmpty { id = try await Engine.shared.call("search", [name, true])["artists"].list.first?["id"].str ?? "" }
            if id.isEmpty { throw APIError(message: "Исполнитель не нашёлся") }
            return try await Engine.shared.call("artist", [id])
        }, make: { Artist($0) }) { a in
            ScrollView {
                VStack(spacing: 12) {
                    Cover(url: a.cover, size: 544, corner: 100).frame(width: 200)
                    Text(a.name).font(.hero(26)).multilineTextAlignment(.center)
                    if !a.listeners.isEmpty { Text("\(a.listeners) слушателей в месяц").font(.body(14)).foregroundStyle(Look.dim) }
                    if !a.tracks.isEmpty {
                        Button { Player.shared.play(a.tracks) } label: { Label("Слушать", systemImage: "play.fill").font(.semi(16)).foregroundStyle(Look.onAccent).padding(.horizontal, 8).padding(.vertical, 5) }.main()
                    }
                }.padding(20)
                if !a.tracks.isEmpty { Heading("Популярные треки"); TrackList(tracks: Array(a.tracks.prefix(10)), ranked: true) }
                releases("Альбомы", a.albums)
                releases("Синглы и EP", a.singles)
                if !a.bio.isEmpty {
                    Heading("Об исполнителе")
                    Text(a.bio).font(.body(15)).foregroundStyle(Look.soft).lineLimit(full ? nil : 5).padding(.horizontal, 20).onTapGesture { withAnimation { full.toggle() } }
                }
            }
        }.navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder private func releases(_ title: String, _ list: [Album]) -> some View {
        if !list.isEmpty {
            Heading(title)
            Shelf(items: list) { a in PageLink(value: Page.album(a.id, a.title)) { Card(title: a.title, note: a.year > 0 ? "\(a.year)" : "", cover: a.cover) }.buttonStyle(Press()) }
        }
    }
}
