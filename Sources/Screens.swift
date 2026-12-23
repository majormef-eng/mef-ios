import SwiftUI

struct HomeView: View {
    private let store = Store.shared
    private let player = Player.shared
    @State private var others = false
    @State private var period = "week"
    @State private var charts: [String: [Track]] = [:]
    @State private var tuning = false
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                Picker("Что показать", selection: $others) { Text("Для тебя").tag(false); Text("Слушают другие").tag(true) }
                    .pickerStyle(.segmented).padding(.horizontal, 20).padding(.vertical, 14)
                if store.homeFailed && store.forYou.isEmpty && store.chart.isEmpty {
                    Notice(icon: "wifi.slash", title: "Нет связи с сервером", text: "Скачанная музыка есть в медиатеке.") { Task { await store.loadHome() } }
                } else if others { chart } else { picks }
            }.padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .refreshable { await store.loadHome() }
        .sheet(isPresented: $tuning) { WaveSettings().presentationDetents([.medium, .large]) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { if store.user == nil { store.showAuth = true } else { Router.shared.open(.profile("me")) } } label: {
                    if let u = store.user, !u.avatar.isEmpty { Cover(url: u.avatar, size: 120, corner: 16).frame(width: 32, height: 32) }
                    else { Image(systemName: "person.fill") }
                }.accessibilityLabel(store.user == nil ? "Войти" : "Профиль")
            }
        }
    }
    private var hero: some View {
        let on = player.isWave && player.playing
        return ZStack(alignment: .bottomLeading) {
            RadialGradient(colors: [store.accent.opacity(0.24), .clear], center: .init(x: 0.85, y: 0.35), startRadius: 0, endRadius: 320)
            WaveView(mode: store.visual, playing: on).frame(width: 260, height: 220).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(.top, 100)
            VStack(alignment: .leading, spacing: 0) {
                Text("Моя").foregroundStyle(Look.text)
                Text("Волна").foregroundStyle(store.accent)
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button { player.isWave ? player.toggle() : player.playWave() } label: {
                            Label(on ? "Пауза" : "Слушать", systemImage: on ? "pause.fill" : "play.fill").font(.semi(16)).foregroundStyle(Look.onAccent).padding(.horizontal, 8).padding(.vertical, 5)
                        }.buttonStyle(.glassProminent)
                        Button { tuning = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 26, height: 30) }.buttonStyle(.glass).accessibilityLabel("Настроить волну")
                        Button { player.playWave() } label: { Image(systemName: "arrow.clockwise").frame(width: 26, height: 30) }.buttonStyle(.glass).accessibilityLabel("Новая волна")
                    }
                }.padding(.top, 20)
            }.font(.hero(54)).padding(20)
        }.frame(height: 440)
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
            Shelf(items: store.albums) { a in NavigationLink(value: Page.album(a.id, a.title)) { Card(title: a.title, note: a.artist, cover: a.cover) }.buttonStyle(Press()) }
        }
    }
}

struct WaveSettings: View {
    @Bindable private var store = Store.shared
    @State private var style = Store.shared.style
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("Какую музыку включать") {
                    Picker("Подбор", selection: $store.discovery) { Text("Баланс").tag("balanced"); Text("Больше открытий").tag("fresh"); Text("Знакомые треки").tag("familiar") }.pickerStyle(.inline).labelsHidden()
                }
                Section("Настроение") { TextField("Исполнитель или жанр", text: $style) }
                Section("Вид волны") { Picker("Вид волны", selection: $store.visual) { ForEach(Array(Look.visuals.enumerated()), id: \.offset) { Text($1).tag($0) } } }
            }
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
    var body: some View {
        ScrollView {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                if recent.isEmpty { Notice(icon: "magnifyingglass", title: "Найди музыку", text: "Треки, альбомы и исполнители.") }
                else {
                    HStack { Text("Ты искал").font(.bold(18)); Spacer(); Button("Очистить") { saved = "" }.font(.semi(14)) }.padding(20)
                    ForEach(recent, id: \.self) { q in
                        Button { query = q } label: { Label(q, systemImage: "clock").font(.semi(15)).foregroundStyle(Look.text).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 11) }
                    }
                }
            } else if busy && tracks.isEmpty { ProgressView().controlSize(.large).frame(height: 300) }
            else if let error { Notice(icon: "wifi.slash", title: "Поиск не ответил", text: error) { run += 1 } }
            else if tracks.isEmpty && albums.isEmpty { Notice(icon: "magnifyingglass", title: "Ничего не нашлось", text: "Попробуй написать иначе.") }
            else {
                if !artists.isEmpty { Heading("Исполнители"); Shelf(items: artists) { a in NavigationLink(value: Page.artist(a.id, a.title)) { Card(title: a.title, note: "Исполнитель", cover: a.cover, side: 104) }.buttonStyle(Press()) } }
                if !albums.isEmpty { Heading("Альбомы"); Shelf(items: albums) { a in NavigationLink(value: Page.album(a.id, a.title)) { Card(title: a.title, note: a.artist, cover: a.cover, side: 130) }.buttonStyle(Press()) } }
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
            do {
                try await Task.sleep(for: .milliseconds(450))
                busy = true
                let o = try await Engine.shared.call("search", [q, true])
                try Task.checkCancellation()
                tracks = Track.list(o["tracks"]); albums = o["albums"].list.compactMap { Album($0) }; artists = o["artists"].list.compactMap { Album($0) }
                busy = false
                saved = ([q] + recent.filter { $0.lowercased() != q.lowercased() }).prefix(12).joined(separator: "\n")
                _ = try? await API.shared.post("events/search", ["query": q])
            } catch is CancellationError {} catch { busy = false; tracks = []; albums = []; self.error = error.localizedDescription }
        }
    }
}

struct LibraryView: View {
    private let store = Store.shared
    @State private var naming = false
    @State private var name = ""
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                tile("Любимые", "heart.fill", store.accent, plural(store.likes.count, "трек", "трека", "треков"), .likes, needsUser: true)
                tile("Загрузки", "arrow.down.circle.fill", Color(hex: 0x81C6DA), plural(store.downloads.count, "трек", "трека", "треков"), .downloads)
                tile("История", "clock.fill", Color(hex: 0xEDA47D), "Что слушал", .history, needsUser: true)
                tile("Друзья", "person.2.fill", Color(hex: 0xC6A2FF), "Кто что слушает", .friends, needsUser: true)
            }.padding(.horizontal, 20).padding(.top, 8)
            HStack {
                Text("Плейлисты").font(.hero(20))
                Spacer()
                Button { store.user == nil ? (store.showAuth = true) : (naming = true) } label: { Image(systemName: "plus") }.buttonStyle(.glass).accessibilityLabel("Новый плейлист")
            }.padding(.horizontal, 20).padding(.top, 26)
            LazyVStack(spacing: 4) {
                ForEach(store.playlists) { p in
                    NavigationLink(value: Page.playlist(p.id, p.title)) {
                        HStack(spacing: 13) {
                            Cover(url: p.cover).frame(width: 56)
                            VStack(alignment: .leading, spacing: 3) { Text(p.title).font(.semi(15)).foregroundStyle(Look.text); Text(plural(p.count, "трек", "трека", "треков")).font(.body(13)).foregroundStyle(Look.dim) }
                            Spacer()
                        }.padding(.horizontal, 20).padding(.vertical, 5)
                    }
                    .contextMenu { Button("Удалить", systemImage: "trash", role: .destructive) { store.attempt { try await API.shared.call("DELETE", "playlists/\(p.id)"); await store.loadLibrary() } } }
                }
            }
            Button { store.user == nil ? (store.showAuth = true) : Router.shared.open(.importing) } label: { Label("Перенести музыку из другого сервиса", systemImage: "arrow.left.arrow.right").font(.semi(14)) }.buttonStyle(.glass).padding(24)
        }
        .navigationTitle("Медиатека")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { NavigationLink(value: Page.settings) { Image(systemName: "gearshape.fill") }.accessibilityLabel("Настройки") } }
        .refreshable { await store.loadLibrary() }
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
            .background(LinearGradient(colors: [color.opacity(0.3), Look.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 20))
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
    @State private var filter = ""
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
                Text(title).font(.hero(24)).multilineTextAlignment(.center)
                Text([note, plural(tracks.count, "трек", "трека", "треков")].filter { !$0.isEmpty }.joined(separator: ", ")).font(.body(14)).foregroundStyle(Look.dim)
                if !tracks.isEmpty {
                    HStack(spacing: 10) {
                        Button { Player.shared.play(shown) } label: { Label("Слушать", systemImage: "play.fill").font(.semi(16)).foregroundStyle(Look.onAccent).padding(.horizontal, 8).padding(.vertical, 5) }.buttonStyle(.glassProminent)
                        Button { Player.shared.play(shown.shuffled()) } label: { Image(systemName: "shuffle").frame(width: 26, height: 30) }.buttonStyle(.glass).accessibilityLabel("Перемешать")
                        Button { tracks.forEach { Store.shared.download($0) } } label: { Image(systemName: "arrow.down").frame(width: 26, height: 30) }.buttonStyle(.glass).accessibilityLabel("Скачать всё")
                    }
                }
            }.padding(20).frame(maxWidth: .infinity)
            if tracks.isEmpty { Notice(icon: icon, title: "Здесь пока пусто", text: "Треки появятся, когда ты их добавишь.") } else { TrackList(tracks: shown) }
        }
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: "Поиск по трекам")
    }
}

struct AlbumView: View {
    let id: String, title: String
    var body: some View {
        Loader(load: { () async throws -> Album in
            guard let a = Album(try await Engine.shared.call("album", [id])) else { throw APIError(message: "Альбом не найден") }
            return a
        }) { a in TrackPage(title: a.title, cover: a.cover, note: a.year > 0 ? "\(a.artist), \(a.year)" : a.artist, tracks: a.tracks) }
    }
}

struct PlaylistView: View {
    let id: String, title: String
    var body: some View {
        Loader(load: { () async throws -> Playlist in
            guard let p = Playlist(try await API.shared.get("playlists/\(id)")) else { throw APIError(message: "Плейлист не найден") }
            return p
        }) { p in TrackPage(title: p.title, icon: "music.note.list", cover: p.cover, tracks: p.tracks) }
    }
}

struct ArtistView: View {
    let id: String, name: String
    @State private var full = false
    var body: some View {
        Loader(load: { Artist(try await Engine.shared.call("artist", [id])) }) { a in
            ScrollView {
                VStack(spacing: 12) {
                    Cover(url: a.cover, size: 544, corner: 100).frame(width: 200)
                    Text(a.name).font(.hero(26)).multilineTextAlignment(.center)
                    if !a.listeners.isEmpty { Text("\(a.listeners) слушателей в месяц").font(.body(14)).foregroundStyle(Look.dim) }
                    if !a.tracks.isEmpty {
                        Button { Player.shared.play(a.tracks) } label: { Label("Слушать", systemImage: "play.fill").font(.semi(16)).foregroundStyle(Look.onAccent).padding(.horizontal, 8).padding(.vertical, 5) }.buttonStyle(.glassProminent)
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
            Shelf(items: list) { a in NavigationLink(value: Page.album(a.id, a.title)) { Card(title: a.title, note: a.year > 0 ? "\(a.year)" : "", cover: a.cover) }.buttonStyle(Press()) }
        }
    }
}

struct ProfileView: View {
    let ref: String
    private let store = Store.shared
    var body: some View {
        Loader(load: { try await API.shared.get("profiles/" + ref) }) { p in
            let u = p["user"]
            ScrollView {
                VStack(spacing: 8) {
                    Cover(url: u["avatar"].str, size: 400, corner: 60).frame(width: 120)
                    Text(u["displayName"].str.isEmpty ? u["username"].str : u["displayName"].str).font(.hero(26))
                    Text("@" + u["username"].str).font(.body(15)).foregroundStyle(Look.dim)
                    if !u["bio"].str.isEmpty { Text(u["bio"].str).font(.body(15)).foregroundStyle(Look.soft).multilineTextAlignment(.center) }
                }.padding(20)
                if p["stats"].exists {
                    HStack {
                        stat("\(p["stats"]["monthMs"].int / 3_600_000) ч", "за месяц")
                        stat("\(p["stats"]["monthTracks"].int)", "треков")
                        stat("\(p["stats"]["likes"].int)", "любимых")
                    }.padding(16).background(Look.surface, in: .rect(cornerRadius: 20)).padding(.horizontal, 20)
                }
                if let t = Track(p["nowPlaying"]) { Heading("Сейчас слушает"); TrackList(tracks: [t]) }
                ForEach(Array(p["modules"].list.enumerated()), id: \.offset) { _, m in
                    switch m["type"].str {
                    case "top_tracks": Heading("Топ треков за месяц"); TrackList(tracks: Track.list(m["tracks"]), ranked: true)
                    case "recent_tracks": Heading("Недавние"); TrackList(tracks: Track.list(m["tracks"]))
                    default: EmptyView()
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if ref == "me" { ToolbarItem(placement: .topBarTrailing) { NavigationLink(value: Page.settings) { Image(systemName: "gearshape.fill") }.accessibilityLabel("Настройки") } } }
    }
    private func stat(_ value: String, _ name: String) -> some View {
        VStack(spacing: 2) { Text(value).font(.bold(22)).foregroundStyle(store.accent); Text(name).font(.body(13)).foregroundStyle(Look.dim) }.frame(maxWidth: .infinity)
    }
}

struct FriendsView: View {
    @State private var query = ""
    @State private var friends: [Person] = []
    @State private var incoming: [Person] = []
    @State private var found: [Person] = []
    private let store = Store.shared
    var body: some View {
        List {
            if !query.isEmpty { Section("Нашлись") { ForEach(found) { row($0) } } }
            else {
                if !incoming.isEmpty { Section("Хотят дружить") { ForEach(incoming) { row($0) } } }
                Section("Друзья") {
                    if friends.isEmpty { Text("Найди друга по нику в поиске").font(.body(15)).foregroundStyle(Look.dim) }
                    ForEach(friends) { row($0) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Друзья")
        .searchable(text: $query, prompt: "Ник")
        .task(id: query) {
            if query.count >= 2 {
                try? await Task.sleep(for: .milliseconds(350))
                if Task.isCancelled { return }
                if let o = try? await API.shared.get("users/search", ["q": query]) { found = o.list.map { Person($0) } }
            } else { await load() }
        }
        .refreshable { await load() }
    }
    private func load() async {
        do {
            let o = try await API.shared.get("friends")
            friends = o["friends"].list.map { Person($0) }; incoming = o["incoming"].list.map { Person($0) }
        } catch is CancellationError {} catch { store.say(error.localizedDescription) }
    }
    private func row(_ p: Person) -> some View {
        HStack(spacing: 12) {
            Cover(url: p.avatar, size: 120, corner: 22).frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.semi(15))
                Text(p.playing.map { "♫ \($0.title), \($0.artist)" } ?? "@" + p.username).font(.body(13)).foregroundStyle(Look.dim).lineLimit(1)
            }
            Spacer()
            if p.relation == "incoming" { act("Принять") { try await API.shared.post("friends/requests/\(p.id)/accept") } }
            else if p.relation == "none" { act("Добавить") { try await API.shared.post("friends/requests", ["userId": p.id]); store.say("Заявка отправлена") } }
            else if let t = p.playing { Button("Слушать", systemImage: "play.fill") { Player.shared.play([t]) }.labelStyle(.iconOnly).buttonStyle(.glass) }
        }
        .contentShape(.rect).onTapGesture { Router.shared.open(.profile(p.id)) }
        .listRowBackground(Look.surface)
    }
    private func act(_ title: String, _ run: @escaping () async throws -> Void) -> some View {
        Button(title) { store.attempt { try await run(); await load() } }.font(.semi(13)).buttonStyle(.glass)
    }
}

struct ImportView: View {
    @State private var link = ""
    @State private var busy = false
    @State private var result = ""
    private let store = Store.shared
    var body: some View {
        Form {
            Section {
                TextField("Ссылка на плейлист", text: $link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button(busy ? "Ищу треки…" : "Перенести") { run() }.disabled(busy || link.isEmpty)
            } footer: { Text("Подойдут открытые плейлисты Spotify, Apple Music, SoundCloud, Deezer и YouTube. Не закрывай приложение, пока идёт перенос.") }
            if !result.isEmpty { Text(result) }
        }.scrollContentBackground(.hidden).navigationTitle("Перенос музыки")
    }
    private func run() {
        busy = true; result = ""
        Task {
            defer { busy = false }
            do {
                let o = try await Engine.shared.call("importLibrary", [link.trimmingCharacters(in: .whitespaces)], timeout: 1800)
                let tracks = Track.list(o["tracks"])
                if tracks.isEmpty { result = "В плейлисте не нашлось треков. Проверь, что он открытый."; return }
                try await API.shared.post("me/imports", ["title": o["title"].str, "source": o["source"].str, "tracks": tracks.map(\.body)])
                result = "Готово: перенесено \(plural(tracks.count, "трек", "трека", "треков"))."
                await store.loadLibrary()
            } catch { result = "Не получилось: \(error.localizedDescription)" }
        }
    }
}

struct SettingsView: View {
    @Bindable private var store = Store.shared
    private let player = Player.shared
    var body: some View {
        Form {
            Section("Цвет") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
                    ForEach(Look.accents, id: \.1) { name, hex in
                        Button { store.setAccent(hex) } label: {
                            Circle().fill(Color(hex: hex)).frame(width: 42, height: 42).overlay { if store.accent == Color(hex: hex) { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Look.onAccent) } }
                        }.buttonStyle(.plain).accessibilityLabel(name)
                    }
                }.padding(.vertical, 6)
                Picker("Вид волны", selection: $store.visual) { ForEach(Array(Look.visuals.enumerated()), id: \.offset) { Text($1).tag($0) } }
            }
            Section {
                Menu { ForEach([15, 30, 45, 60, 90], id: \.self) { m in Button("\(m) минут") { player.sleep(minutes: m) } }; Button("Выключить") { player.sleep(minutes: 0) } } label: {
                    HStack { Text("Таймер сна"); Spacer(); if let at = player.sleepAt { Text(at, style: .time) } else { Text("Выключен") } }
                }
            } header: { Text("Музыка") }
            Section("Аккаунт") {
                if let u = store.user { LabeledContent("Вход выполнен", value: "@" + u.username); Button("Выйти", role: .destructive) { store.logout() } }
                else { Button("Войти") { store.showAuth = true } }
            }
            Section { LabeledContent("Версия", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") }
        }.scrollContentBackground(.hidden).navigationTitle("Настройки")
    }
}
