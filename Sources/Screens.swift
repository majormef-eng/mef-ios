import SwiftUI

/// The picture of a person in the corner of a page opens the profile.
struct Corner: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            let store = Store.shared
            Button { Router.shared.open(.settings) } label: {
                if let u = store.user { Avatar(url: u.avatar, name: u.name, side: 36, hat: true) }
                else { Image(systemName: "person.crop.circle.fill").font(.system(size: 32)).foregroundStyle(.white, .white.opacity(0.22)) }
            }.buttonStyle(Press()).accessibilityLabel("Профиль и настройки")
        }.sharedBackgroundVisibility(.hidden)
    }
}

/// The face of a list that has no cover of its own: its newest cover, darkened, under the sign of the list.
struct Shelfmark: View {
    let icon: String, cover: String
    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit).background { if cover.isEmpty { Look.raised } else { Cover(url: cover, corner: 0).scaleEffect(1.3).blur(radius: 5) } }
            .overlay { Color.black.opacity(0.42) }.clipped()
            .overlay { Image(systemName: icon).font(.system(size: 21, weight: .bold)).foregroundStyle(Store.shared.accent) }
    }
}

struct HomeView: View {
    private let store = Store.shared
    private let player = Player.shared
    @State private var period = "week"
    @State private var charts: [String: [Track]] = [:]
    @State private var tuning = false
    @State private var room = false
    /// the lists have come over the ocean
    @State private var over = false
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                #if targetEnvironment(simulator)
                if !Tour.words.low { hero }
                #else
                hero
                #endif
                if store.winter { NewYear() }
                if let new = store.release { NewVersion(release: new).padding(.horizontal, Look.side).padding(.top, 14) }
                quick
                if store.homeFailed && store.forYou.isEmpty && store.chart.isEmpty {
                    Notice(icon: "wifi.slash", title: "Нет связи с сервером", text: "Скачанная музыка есть в медиатеке.") { Task { await store.loadHome() } }
                } else {
                    if store.user != nil, !store.forYou.isEmpty { Heading("Для тебя", page: .picks).cascade(2); Columns(tracks: store.forYou).cascade(3) }
                    if !store.history.isEmpty {
                        Heading("Недавно слушал", page: .history)
                        Shelf(items: Array(store.history.prefix(15))) { t in
                            Button { player.play(store.history, at: store.history.firstIndex(of: t) ?? 0) } label: { Card(title: t.title, note: t.artist, cover: t.cover, side: 140) }.buttonStyle(Press())
                        }
                    }
                    chart
                    if !store.albums.isEmpty {
                        Heading("Популярные альбомы")
                        Shelf(items: store.albums) { a in NavigationLink(value: Page.album(a.id, a.title, a.cover)) { Card(title: a.title, note: a.artist, cover: a.cover, side: 164) }.buttonStyle(Press()) }
                    }
                }
            }.padding(.bottom, 28)
        }
        .ignoresSafeArea(edges: .top).shade(store.scene ? .black.opacity(0.55) : .black, after: 330)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 170 } action: { _, v in withAnimation(.easeInOut(duration: 0.5)) { over = v } }
        .background { if store.scene { stage.ignoresSafeArea() } }
        .navigationTitle("Главная").toolbarTitleDisplayMode(.inlineLarge).toolbar { Corner() }
        .refreshable { await store.loadHome() }
        .sheet(isPresented: $tuning) { WaveSettings().presentationDetents([.medium, .large]).sheetBack() }
        .sheet(isPresented: $room) { RoomView().presentationDetents([.medium, .large]).sheetBack() }
    }
    private var on: Bool { player.isWave && player.playing }
    private var wave: some View { FieldView(mode: store.shownVisual, playing: player.playing, hero: true, snow: store.winter) }
    /// The ocean under the whole page. It stays where it is and grows darker as the lists come over it.
    private var stage: some View {
        wave.overlay { LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.35), location: 0.62), .init(color: .black.opacity(0.62), location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay { Color.black.opacity(over ? 0.62 : 0) }
    }
    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            if store.scene { Color.clear }
            else {
                // pulled down it grows, scrolled away it stays a little behind
                wave.visualEffect { v, g in
                    let y = g.frame(in: .scrollView).minY, h = max(1, g.size.height)
                    return v.scaleEffect((h + max(0, y)) / h, anchor: .bottom).offset(y: y < 0 ? -y * 0.35 : 0)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.55), .black], startPoint: .init(x: 0.5, y: 0.5), endPoint: .bottom).allowsHitTesting(false)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("Моя волна").font(.hero(40)).tracking(-1.2).foregroundStyle(.white).cascade(0)
                Text(like).font(.body(15)).foregroundStyle(Look.soft).lineLimit(1).padding(.top, 3).cascade(0)
                HStack(spacing: 10) {
                    PlayButton(title: on ? "Пауза" : "Слушать", icon: on ? "pause.fill" : "play.fill") { player.isWave ? player.toggle() : player.playWave() }.sensoryFeedback(.impact(weight: .medium), trigger: on)
                    Round(icon: "slider.horizontal.3", name: "Настроить волну") { tuning = true }
                    Round(icon: "person.2.fill", name: "Слушать вместе", on: Rooms.shared.room != nil) { room = true }
                }.padding(.top, 18).cascade(1)
            }.padding(.horizontal, Look.side).padding(.bottom, 10)
        }.frame(height: 490).frame(maxWidth: .infinity)
    }
    /// what the wave is made of: the names say more than "for you"
    private var like: String {
        if !store.style.isEmpty { return "В стиле: \(store.style)" }
        var names: [String] = []
        for t in store.forYou where !names.contains(t.artist) { names.append(t.artist); if names.count == 3 { break } }
        return names.isEmpty ? "Музыка, которая не кончается" : names.joined(separator: ", ") + " и похожие"
    }

    private struct Quick: Identifiable { var id: String, title: String, cover: String, icon: String, page: Page }
    @ViewBuilder private var quick: some View {
        let list = shortcuts
        if !list.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(list) { q in
                    NavigationLink(value: q.page) {
                        HStack(spacing: 10) {
                            if q.icon.isEmpty { Cover(url: q.cover, corner: 0).frame(width: 56) } else { Shelfmark(icon: q.icon, cover: q.cover).frame(width: 56) }
                            Text(q.title).font(.semi(13.5)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading).padding(.trailing, 6)
                            Spacer(minLength: 0)
                        }.frame(height: 56).background(store.scene ? AnyShapeStyle(Color(hex: 0x19191B).opacity(0.9)) : AnyShapeStyle(.white.opacity(0.1))).clipShape(.rect(cornerRadius: 6)).contentShape(.rect)
                    }.buttonStyle(Press())
                }
            }.padding(.horizontal, Look.side).padding(.top, 14).cascade(2)
        }
    }
    /// likes, downloads, your playlists and the albums you played last: an even number of them
    private var shortcuts: [Quick] {
        var out: [Quick] = []
        if !store.likes.isEmpty { out.append(Quick(id: "likes", title: "Любимые", cover: store.likes[0].cover, icon: "heart.fill", page: .likes)) }
        if !store.downloads.isEmpty { out.append(Quick(id: "downloads", title: "Загрузки", cover: store.downloads[0].cover, icon: "arrow.down", page: .downloads)) }
        for p in store.playlists.prefix(3) { out.append(Quick(id: p.id, title: p.title, cover: p.cover, icon: p.cover.isEmpty ? "music.note.list" : "", page: .playlist(p.id, p.title, p.cover))) }
        for t in store.history where !t.albumId.isEmpty && !out.contains(where: { $0.id == t.albumId }) { if out.count >= 6 { break }; out.append(Quick(id: t.albumId, title: t.albumTitle, cover: t.cover, icon: "", page: .album(t.albumId, t.albumTitle, t.cover))) }
        return Array(out.prefix(out.count >= 6 ? 6 : out.count / 2 * 2))
    }
    private static let periods = [("today", "Сегодня"), ("week", "Неделя"), ("month", "Месяц"), ("all", "Всё время")]
    @ViewBuilder private var chart: some View {
        let list = charts[period] ?? (period == "week" ? store.chart : [])
        Heading("Чарт", page: .chart)
            .overlay(alignment: .bottomTrailing) {
                Menu { Picker("Период", selection: $period) { ForEach(HomeView.periods, id: \.0) { Text($0.1).tag($0.0) } } } label: {
                    HStack(spacing: 4) { Text(HomeView.periods.first { $0.0 == period }!.1).font(.body(15)); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)) }.foregroundStyle(Look.dim).padding(.vertical, 12).contentShape(.rect)
                }.padding(.trailing, Look.side)
            }
        Group { if list.isEmpty { Waiting(rows: 4) } else { Columns(tracks: list, ranked: true).id(period) } }.transition(.opacity).animation(.easeOut(duration: 0.25), value: period)
            .task(id: period) {
                guard charts[period] == nil else { return }
                do { let new = try await ChartView.read(period); withAnimation(.easeOut(duration: 0.25)) { charts[period] = new } }
                catch is CancellationError {} catch { store.say(error.localizedDescription) }
            }
    }
}

struct ChartView: View {
    @State private var tracks: [Track]?
    static func read(_ period: String) async throws -> [Track] { try await API.shared.get("charts/month", ["period": period])["items"].list.compactMap { Track($0["track"]) } }
    var body: some View {
        TrackPage(title: "Чарт", icon: "chart.bar.fill", note: "Что слушают в MEF", tracks: tracks ?? Store.shared.chart, ranked: true)
            .task { if tracks == nil, let t = try? await ChartView.read("week") { tracks = t } }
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
                Section { Button("Собрать новую волну", systemImage: "arrow.clockwise") { keep(); Player.shared.playWave() } }
            }
            .task { if let o = try? await API.shared.get("wave/styles") { styles = o.list.map { $0["id"].str } } }
            .navigationTitle("Моя волна").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово", action: keep) } }
        }
    }
    private func keep() { store.style = style.trimmingCharacters(in: .whitespaces); dismiss() }
}

// ---------- search

struct SearchView: View {
    private enum Part: String, CaseIterable { case all = "Всё", tracks = "Треки", albums = "Альбомы", artists = "Исполнители" }
    @State private var query = ""
    @State private var tracks: [Track] = []
    @State private var albums: [Album] = []
    @State private var artists: [Album] = []
    @State private var part = Part.all
    @State private var busy = false
    @State private var error: String?
    @State private var run = 0
    @AppStorage("searches") private var saved = ""
    private var recent: [String] { saved.split(separator: "\n").map(String.init) }
    @State private var shown = ""
    private var asked: String { query.trimmingCharacters(in: .whitespaces) }
    /// one of the four faces of the page: they melt into each other
    private var face: Int { asked.isEmpty ? 0 : error != nil ? 2 : !tracks.isEmpty || !albums.isEmpty || !artists.isEmpty ? 3 : busy || shown != asked ? 1 : 4 }
    private func show(_ o: JSON) {
        withAnimation(.easeOut(duration: 0.25)) {
            tracks = Track.list(o["tracks"]); albums = o["albums"].list.compactMap { Album($0) }; artists = o["artists"].list.compactMap { Album($0) }
        }
        shown = asked
    }
    var body: some View {
        ScrollView {
            Group {
                switch face {
                case 0: start
                case 1: Waiting(rows: 9).padding(.top, 12)
                case 2: Notice(icon: "wifi.slash", title: "Поиск не ответил", text: error ?? "") { run += 1 }
                case 3: results
                default: Notice(icon: "magnifyingglass", title: "Ничего не нашлось", text: "Попробуй написать иначе.")
                }
            }.transition(.opacity).padding(.bottom, 28)
        }
        .animation(.easeOut(duration: 0.22), value: face)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Поиск").toolbarTitleDisplayMode(.inlineLarge).toolbar { Corner() }
        .searchable(text: $query, prompt: "Треки, альбомы, исполнители")
        #if targetEnvironment(simulator)
        .onChange(of: Tour.words.query) { query = Tour.words.query }
        #endif
        .task(id: "\(run) \(query)") {
            let q = asked
            error = nil
            guard !q.isEmpty else { tracks = []; albums = []; artists = []; part = .all; return }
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
    private var start: some View {
        VStack(spacing: 0) {
            if !recent.isEmpty {
                Heading("Недавние").overlay(alignment: .bottomTrailing) { Button("Очистить") { withAnimation(.easeOut(duration: 0.25)) { saved = "" } }.font(.body(15)).foregroundStyle(Look.dim).padding(.vertical, 12).padding(.trailing, Look.side) }
                ForEach(recent.prefix(6), id: \.self) { q in
                    Button { query = q } label: {
                        HStack(spacing: 14) { Image(systemName: "clock").font(.system(size: 16)).foregroundStyle(Look.dim).frame(width: 22); Text(q).font(.body(16)).foregroundStyle(.white).lineLimit(1); Spacer(); Image(systemName: "arrow.up.left").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim) }
                            .padding(.horizontal, Look.side).frame(height: 48).contentShape(.rect)
                    }.buttonStyle(RowPress())
                }
            }
            Heading("Жанры")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(Genre.all) { g in Button { query = g.name } label: { GenreTile(genre: g) }.buttonStyle(Press()) }
            }.padding(.horizontal, Look.side)
        }
    }
    @ViewBuilder private var results: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Part.allCases, id: \.self) { p in
                        Button { withAnimation(.easeOut(duration: 0.22)) { part = p } } label: { Text(p.rawValue).font(.medium(14.5)).padding(.horizontal, 15).frame(height: 34).chip(part == p) }.buttonStyle(Press())
                    }
                }.padding(.horizontal, Look.side)
            }.padding(.top, 8).padding(.bottom, 6).sensoryFeedback(.selection, trigger: part)
            Group {
                switch part {
                case .all:
                    top
                    if !tracks.isEmpty { Heading("Треки"); TrackList(tracks: Array(tracks.prefix(5))) }
                    if !albums.isEmpty { Heading("Альбомы"); Shelf(items: albums) { a in NavigationLink(value: Page.album(a.id, a.title, a.cover)) { Card(title: a.title, note: a.artist, cover: a.cover, side: 150) }.buttonStyle(Press()) } }
                    if artists.count > 1 { Heading("Исполнители"); Shelf(items: artists) { a in NavigationLink(value: Page.artist(a.id, a.title, a.cover)) { Card(title: a.title, note: "", cover: a.cover, side: 112, round: true) }.buttonStyle(Press()) } }
                    if tracks.count > 5 { Heading("Ещё треки"); TrackList(tracks: Array(tracks.dropFirst(5))) }
                case .tracks: TrackList(tracks: tracks)
                case .albums: ForEach(albums) { a in NavigationLink(value: Page.album(a.id, a.title, a.cover)) { line(a, a.artist) }.buttonStyle(RowPress()) }
                case .artists: ForEach(artists) { a in NavigationLink(value: Page.artist(a.id, a.title, a.cover)) { line(a, "Исполнитель", round: true) }.buttonStyle(RowPress()) }
                }
            }.transition(.opacity)
        }
    }
    private func line(_ a: Album, _ note: String, round: Bool = false) -> some View {
        HStack(spacing: 13) {
            Cover(url: a.cover, corner: round ? 28 : 6).frame(width: 56)
            VStack(alignment: .leading, spacing: 2) { Text(a.title).font(.body(16)).foregroundStyle(.white); Text(note).font(.body(13.5)).foregroundStyle(Look.dim) }.lineLimit(1)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim)
        }.padding(.horizontal, Look.side).padding(.vertical, 6).contentShape(.rect)
    }
    /// the best answer stands apart: the artist when the words are a name, the song otherwise
    @ViewBuilder private var top: some View {
        let q = asked.lowercased()
        if let a = artists.first, a.title.lowercased().hasPrefix(q) || q.hasPrefix(a.title.lowercased()) {
            NavigationLink(value: Page.artist(a.id, a.title, a.cover)) { best(a.cover, a.title, "Исполнитель", round: true, play: false) }.buttonStyle(Press())
        } else if let t = tracks.first {
            Button { Player.shared.play(tracks) } label: { best(t.cover, t.title, t.artist, round: false, play: true) }.buttonStyle(Press())
        }
    }
    private func best(_ cover: String, _ title: String, _ note: String, round: Bool, play: Bool) -> some View {
        HStack(spacing: 16) {
            Cover(url: cover, size: 400, corner: round ? 46 : 8).frame(width: 92)
            VStack(alignment: .leading, spacing: 4) { Text(title).font(.bold(22)).tracking(-0.3).foregroundStyle(.white).lineLimit(2); Text(note).font(.body(15)).foregroundStyle(Look.dim).lineLimit(1) }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: play ? "play.fill" : "chevron.right").font(.system(size: play ? 20 : 15, weight: .semibold)).foregroundStyle(play ? .white : Look.dim)
        }.padding(14).padding(.trailing, 6).pane(14).padding(.horizontal, Look.side).padding(.top, 8)
    }
}

struct Genre: Identifiable {
    var name: String, color: Int
    var id: String { name }
    static let all = [Genre(name: "Поп", color: 0xC2417C), Genre(name: "Хип-хоп", color: 0xB4531F), Genre(name: "Фонк", color: 0x5B3FA8), Genre(name: "Рок", color: 0x8E2A2A), Genre(name: "Электроника", color: 0x0E7C86),
        Genre(name: "Инди", color: 0x4C7A34), Genre(name: "R&B", color: 0x7A3E9D), Genre(name: "Метал", color: 0x45484F), Genre(name: "Lo-fi", color: 0x2F6690), Genre(name: "Джаз", color: 0x9A6A1C)]
}
private struct GenreTile: View {
    let genre: Genre
    @State private var cover = ""
    /// one question to the catalog at a time, and only once for each genre
    private static var line: Task<Void, Never>?
    var body: some View {
        Color(hex: genre.color).frame(height: 96)
            .overlay(alignment: .bottomTrailing) { if !cover.isEmpty { Cover(url: cover, corner: 5).frame(width: 74).rotationEffect(.degrees(24)).offset(x: 16, y: 10).shadow(color: .black.opacity(0.3), radius: 6, y: 2).transition(.opacity) } }
            .overlay(alignment: .topLeading) { Text(genre.name).font(.bold(17)).foregroundStyle(.white).padding(12) }
            .clipShape(.rect(cornerRadius: 8))
            .task {
                guard cover.isEmpty else { return }
                let key = "genre " + genre.name
                if let old = await Recall.read(key) { cover = old["cover"].str; return }
                let before = GenreTile.line
                let mine = Task { @MainActor in
                    await before?.value
                    guard let o = try? await Engine.shared.call("search", [genre.name + " хиты", true]), let c = (o["albums"].list + o["tracks"].list).first(where: { !$0["cover"].str.isEmpty })?["cover"].str else { return }
                    Recall.keep(key, JSON(["cover": c]))
                    withAnimation(.easeOut(duration: 0.3)) { cover = c }
                }
                GenreTile.line = mine
                await mine.value
            }
    }
}

// ---------- the library

struct LibraryView: View {
    private let store = Store.shared
    @State private var naming = false
    @State private var renaming: Playlist?
    @State private var name = ""
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                line("Любимые", "heart", count(store.likes.count), .likes, needsUser: true)
                line("Загрузки", "arrow.down.circle", count(store.downloads.count), .downloads)
                line("С телефона", "folder", count(store.locals.count), .locals)
                line("История", "clock", "", .history, needsUser: true, last: true)
            }.padding(.top, 4).cascade(0)
            Heading("Плейлисты").overlay(alignment: .bottomTrailing) {
                Button { store.user == nil ? (store.showAuth = true) : (naming = true) } label: { Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(store.accent).frame(width: 44, height: 44).contentShape(.rect) }.buttonStyle(Press()).padding(.trailing, 10).accessibilityLabel("Новый плейлист")
            }.cascade(1)
            if store.playlists.isEmpty { Text("Собери первый: нажми плюс, а потом добавляй треки через меню.").font(.body(15)).foregroundStyle(Look.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Look.side) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 20) {
                ForEach(store.playlists) { p in
                    NavigationLink(value: Page.playlist(p.id, p.title, p.cover)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Cover(url: p.cover, size: 400, corner: 8).padding(.bottom, 6)
                            Text(p.title).font(.body(15)).foregroundStyle(.white).lineLimit(1)
                            Text(plural(p.count, "трек", "трека", "треков")).font(.body(13.5)).foregroundStyle(Look.dim)
                        }
                    }.buttonStyle(Press())
                    .contextMenu { Button("Переименовать", systemImage: "pencil") { name = p.title; renaming = p }; Button("Удалить", systemImage: "trash", role: .destructive) { store.attempt { try await API.shared.call("DELETE", "playlists/\(p.id)"); await store.loadLibrary() } } }
                }
            }.padding(.horizontal, Look.side).padding(.bottom, 28).cascade(2)
        }
        .navigationTitle("Медиатека").toolbarTitleDisplayMode(.inlineLarge).toolbar { Corner() }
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
    private func count(_ n: Int) -> String { n == 0 ? "" : "\(n)" }
    private func line(_ title: String, _ icon: String, _ note: String, _ page: Page, needsUser: Bool = false, last: Bool = false) -> some View {
        Button { needsUser && store.user == nil ? (store.showAuth = true) : Router.shared.open(page) } label: {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.system(size: 21)).foregroundStyle(store.accent).frame(width: 28)
                Text(title).font(.body(19)).foregroundStyle(.white)
                Spacer()
                Text(note).font(.body(16)).monospacedDigit().foregroundStyle(Look.dim).contentTransition(.numericText())
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.dim.opacity(0.7))
            }.padding(.horizontal, Look.side).frame(height: 51).contentShape(.rect)
                .overlay(alignment: .bottom) { if !last { Rectangle().fill(Look.line).frame(height: 0.5).padding(.leading, 64) } }
        }.buttonStyle(RowPress())
    }
}

// ---------- a list with a face: albums, playlists, likes, history, downloads

/// The page takes the colour of its cover; the cover fills it from edge to edge and melts into the colour.
struct TrackPage: View {
    let title: String
    var icon = "music.note"
    var cover = ""
    var artist = ""
    var artistId = ""
    var note = ""
    /// nil while they are on their way
    let tracks: [Track]?
    var ranked = false
    var bare = false
    var failed: String?
    var retry: () -> Void = {}
    /// takes a track out of a playlist of yours
    var remove: ((Track) -> Void)?
    @State private var filter = ""
    @State private var finding = false
    @State private var picking = false
    @State private var tint: Color?
    @State private var passed = false
    @FocusState private var typing: Bool
    /// four covers stand in for one that is missing
    private var faces: [String] {
        if !cover.isEmpty { return [cover] }
        var out: [String] = []
        for t in tracks ?? [] where !t.cover.isEmpty && !out.contains(t.cover) { out.append(t.cover); if out.count == 4 { break } }
        return out.count == 4 ? out : Array(out.prefix(1))
    }
    var body: some View {
        let list = tracks ?? [], shown = filter.isEmpty ? list : list.filter { ($0.title + " " + $0.artist).localizedCaseInsensitiveContains(filter) }
        let faces = faces, base = tint ?? faces.first.flatMap { Images.shared.known($0) } ?? Look.canvas
        ScrollView {
            VStack(spacing: 0) {
                if faces.isEmpty && (tracks != nil || cover.isEmpty) { plain } else { Hero(faces: faces, base: base) { words(list) } }
                buttons(list, shown).padding(.horizontal, Look.side).padding(.top, 16).padding(.bottom, 10)
                if finding {
                    HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(Look.soft); TextField("Поиск по трекам", text: $filter).focused($typing).autocorrectionDisabled(); if !filter.isEmpty { Button { filter = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Look.soft) } } }
                        .font(.body(16)).padding(.horizontal, 12).frame(height: 40).background(.white.opacity(0.13), in: .rect(cornerRadius: 11)).padding(.horizontal, Look.side).padding(.vertical, 6).transition(.opacity)
                }
                Group {
                    if let failed, tracks == nil { Notice(icon: "wifi.slash", title: "Не загрузилось", text: failed, retry: retry) }
                    else if tracks == nil { Waiting(rows: 8, bare: bare) }
                    else if list.isEmpty { Notice(icon: icon, title: "Здесь пока пусто", text: title == LocalFiles.title ? "Добавь музыку из приложения «Файлы»: MP3, M4A, FLAC или WAV." : "Треки появятся, когда ты их добавишь.") }
                    else { TrackList(tracks: shown, ranked: ranked, bare: bare, album: bare ? artist : "", remove: remove) }
                }.transition(.opacity)
                if !list.isEmpty { Text(total(list)).font(.body(13.5)).foregroundStyle(Look.soft).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Look.side).padding(.top, 18) }
            }.padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: faces.isEmpty ? [] : .top).shade(base, after: faces.isEmpty ? 20 : 290)
        .background { base.ignoresSafeArea() }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > (faces.isEmpty ? 60 : 300) } action: { _, v in withAnimation(.easeOut(duration: 0.2)) { passed = v } }
        .task(id: faces.first) { if let c = faces.first { let t = await Images.shared.tint(c); if t != tint { withAnimation(.easeOut(duration: 0.35)) { tint = t } } } }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text(title).font(.semi(16)).lineLimit(1).opacity(passed ? 1 : 0) }
            if list.count > 12 { ToolbarItem(placement: .topBarTrailing) { Button("Найти в списке", systemImage: "magnifyingglass") { withAnimation(.easeOut(duration: 0.22)) { finding.toggle(); filter = "" }; typing = finding } } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { r in if let urls = try? r.get() { Task { await Store.shared.importFiles(urls) } } }
    }
    private func total(_ list: [Track]) -> String {
        guard !list.isEmpty else { return "" }
        let minutes = list.reduce(0) { $0 + $1.durationMs } / 60000
        let count = plural(list.count, "трек", "трека", "треков")
        if minutes == 0 { return count }
        return count + (minutes > 90 ? ", \(minutes / 60) ч \(minutes % 60) мин" : ", \(minutes) мин")
    }
    private func words(_ list: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.hero(32)).tracking(-0.8).lineLimit(3).minimumScaleFactor(0.7).shadow(color: .black.opacity(0.25), radius: 12)
            if !artist.isEmpty {
                Button { if !artistId.isEmpty { Router.shared.open(.artist(artistId, artist, "")) } } label: { Text(artist).font(.semi(18)).foregroundStyle(.white) }.buttonStyle(Press()).disabled(artistId.isEmpty)
            }
            if !note.isEmpty { Text(note).font(.body(14)).foregroundStyle(Look.soft) }
        }.foregroundStyle(.white)
    }
    private var plain: some View { words([]).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Look.side).padding(.top, 8) }
    @ViewBuilder private func buttons(_ list: [Track], _ shown: [Track]) -> some View {
        HStack(spacing: 10) {
            if title == LocalFiles.title && list.isEmpty { PlayButton(title: "Добавить файлы", icon: "plus", wide: true) { picking = true } }
            else {
                PlayButton(wide: true) { Player.shared.play(shown) }
                Round(icon: "shuffle", name: "Перемешать") { Player.shared.play(shown.shuffled()) }
                if title == LocalFiles.title { Round(icon: "plus", name: "Добавить файлы") { picking = true } }
                else {
                    let all = !list.isEmpty && list.allSatisfy { Store.shared.isSaved($0) }
                    Round(icon: all ? "checkmark" : "arrow.down", name: "Скачать всё") { if all { Store.shared.say("Всё уже скачано") } else { list.forEach { Store.shared.download($0) } } }
                }
            }
        }.disabled(list.isEmpty && title != LocalFiles.title).opacity(list.isEmpty && tracks != nil && title != LocalFiles.title ? 0 : 1)
    }
}

/// The picture of a page, from edge to edge under the clock. Pulled down it grows; it melts into `base`, the colour of the page.
struct Hero<Words: View>: View {
    let faces: [String]
    let base: Color
    var person = false
    @ViewBuilder let words: Words
    var body: some View {
        Color.clear.aspectRatio(1 / 1.04, contentMode: .fit)
            .background {
                Group {
                    if faces.count == 4 {
                        GeometryReader { g in
                            let w = g.size.width / 2 + 0.5, h = g.size.height / 2 + 0.5
                            ForEach(0..<4, id: \.self) { i in Cover(url: faces[i], size: 544, corner: 0).scaledToFill().frame(width: w, height: h).clipped().offset(x: i % 2 == 0 ? 0 : w - 1, y: i < 2 ? 0 : h - 1) }
                        }.clipped()
                    } else if let one = faces.first { Cover(url: one, size: 900, corner: 0).scaledToFill() }
                    else { Look.surface.overlay { if person { Image(systemName: "music.microphone").font(.system(size: 90, weight: .light)).foregroundStyle(.white.opacity(0.16)) } } }
                }.visualEffect { v, g in
                    let y = g.frame(in: .scrollView).minY, h = max(1, g.size.height)
                    return v.scaleEffect((h + max(0, y)) / h, anchor: .bottom)
                }
            }
            .overlay {
                LinearGradient(stops: [.init(color: base.opacity(0), location: 0.38), .init(color: base.opacity(0.5), location: 0.66), .init(color: base.opacity(0.9), location: 0.88), .init(color: base, location: 1)], startPoint: .top, endPoint: .bottom).padding(.bottom, -1).allowsHitTesting(false)
                LinearGradient(colors: [.black.opacity(0.32), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.26)).allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) { words.padding(.horizontal, Look.side) }
    }
}

struct AlbumView: View {
    let id: String, title: String, cover: String
    @State private var reader = Reader<Album>()
    @State private var run = 0
    var body: some View {
        let a = reader.value, artistId = a?.tracks.first?.artistId ?? ""
        TrackPage(title: a?.title ?? title, cover: cover.isEmpty ? a?.cover ?? "" : cover, artist: a?.artist ?? "", artistId: artistId, note: (a?.year ?? 0) > 0 ? "\(a!.year)" : "", tracks: a?.tracks, bare: true, failed: reader.error, retry: { run += 1 })
            .task(id: run) { await reader.read("album " + id, { guard let a = Album($0) else { throw APIError(message: "Альбом не найден") }; return a }) { try await Engine.shared.call("album", [id]) } }
    }
}

enum LocalFiles { static let title = "С телефона" }

struct PlaylistView: View {
    let id: String, title: String, cover: String
    @State private var reader = Reader<Playlist>()
    @State private var gone: Set<String> = []
    @State private var run = 0
    var body: some View {
        let p = reader.value
        TrackPage(title: p?.title ?? title, icon: "music.note.list", cover: cover.isEmpty ? p?.cover ?? "" : cover, tracks: p?.tracks.filter { !gone.contains($0.id) }, failed: reader.error, retry: { run += 1 }, remove: p?.mine == true ? { t in
            Store.shared.attempt { try await API.shared.call("DELETE", "playlists/\(id)/tracks", query: ["id": t.id]); withAnimation(.smooth(duration: 0.3)) { _ = gone.insert(t.id) }; await Store.shared.loadLibrary() }
        } : nil)
        .task(id: run) { await reader.read("playlist " + id, { guard let p = Playlist($0) else { throw APIError(message: "Плейлист не найден") }; return p }) { try await API.shared.get("playlists/\(id)") } }
    }
}

struct ArtistView: View {
    let id: String, name: String, cover: String
    @State private var reader = Reader<Artist>()
    @State private var full = false
    @State private var run = 0
    @State private var tint: Color?
    @State private var passed = false
    var body: some View {
        let a = reader.value, face = cover.isEmpty ? a?.cover ?? "" : cover, base = tint ?? Images.shared.known(face) ?? Look.canvas
        ScrollView {
            VStack(spacing: 0) {
                Hero(faces: face.isEmpty ? [] : [face], base: base, person: true) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a?.name ?? name).font(.hero(40)).tracking(-1.2).lineLimit(2).minimumScaleFactor(0.6)
                        if let l = a?.listeners, !l.isEmpty { Text(ArtistView.crowd(l)).font(.body(14.5)).foregroundStyle(Look.soft).transition(.opacity) }
                    }.foregroundStyle(.white)
                }
                HStack(spacing: 10) {
                    PlayButton(wide: true) { if let t = a?.tracks { Player.shared.play(t) } }
                    Round(icon: "shuffle", name: "Перемешать") { if let t = a?.tracks { Player.shared.play(t.shuffled()) } }
                    Round(icon: "dot.radiowaves.left.and.right", name: "Радио по исполнителю") { if let t = a?.tracks.first { Player.shared.playRadio(t) } }
                }.disabled(a?.tracks.isEmpty != false).padding(.horizontal, Look.side).padding(.top, 16)
                Group {
                    if let a {
                        VStack(spacing: 0) {
                            if !a.tracks.isEmpty { Heading("Популярное"); Columns(tracks: a.tracks, ranked: true) }
                            releases("Альбомы", a.albums)
                            releases("Синглы", a.singles)
                            if !a.bio.isEmpty {
                                Heading("Об исполнителе")
                                Text(a.bio).font(.body(15)).lineSpacing(3).foregroundStyle(Look.soft).lineLimit(full ? nil : 5).padding(.horizontal, Look.side).contentShape(.rect).onTapGesture { withAnimation(.smooth(duration: 0.35)) { full.toggle() } }
                            }
                        }
                    } else if let error = reader.error { Notice(icon: "wifi.slash", title: "Не загрузилось", text: error) { run += 1 } }
                    else { Waiting(rows: 5).padding(.top, 60) }
                }.transition(.opacity)
            }.padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top).shade(base, after: 290)
        .background { base.ignoresSafeArea() }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 300 } action: { _, v in withAnimation(.easeOut(duration: 0.2)) { passed = v } }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text(a?.name ?? name).font(.semi(16)).lineLimit(1).opacity(passed ? 1 : 0) } }
        .task(id: face) { if !face.isEmpty { let t = await Images.shared.tint(face); if t != tint { withAnimation(.easeOut(duration: 0.35)) { tint = t } } } }
        .task(id: run) {
            await reader.read("artist " + (id.isEmpty ? name : id), { Artist($0) }) {
                var id = id
                // the profile's favourites come with a name only
                if id.isEmpty { id = try await Engine.shared.call("search", [name, true])["artists"].list.first?["id"].str ?? "" }
                if id.isEmpty { throw APIError(message: "Исполнитель не нашёлся") }
                return try await Engine.shared.call("artist", [id])
            }
        }
    }
    /// "106M monthly audience" in the catalog's words
    private static func crowd(_ l: String) -> String {
        let n = l.split(separator: " ").first.map(String.init) ?? l
        let say = n.hasSuffix("M") ? n.dropLast() + " млн" : n.hasSuffix("K") ? n.dropLast() + " тыс." : n.hasSuffix("B") ? n.dropLast() + " млрд" : Substring(n)
        return say.replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: "тыс,", with: "тыс.") + " слушателей в месяц"
    }
    @ViewBuilder private func releases(_ title: String, _ list: [Album]) -> some View {
        if !list.isEmpty {
            Heading(title)
            Shelf(items: list) { a in NavigationLink(value: Page.album(a.id, a.title, a.cover)) { Card(title: a.title, note: a.year > 0 ? "\(a.year)" : "", cover: a.cover) }.buttonStyle(Press()) }
        }
    }
}
