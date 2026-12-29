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

struct HomeView: View {
    private let store = Store.shared
    private let player = Player.shared
    @State private var period = "week"
    @State private var charts: [String: [Track]] = [:]
    @State private var tuning = false
    @State private var height = PresentationDetent.medium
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
                if store.homeFailed && store.forYou.isEmpty && store.chart.isEmpty {
                    Notice(icon: "wifi.slash", title: "Нет связи с сервером", text: "Скачанная музыка есть в медиатеке.") { Task { await store.loadHome() } }
                } else {
                    picks
                    if !store.history.isEmpty {
                        Heading("Недавно", page: .history)
                        Shelf(items: Array(store.history.prefix(15))) { t in
                            Button { player.play(store.history, at: store.history.firstIndex(of: t) ?? 0) } label: { Card(title: t.title, note: t.artist, cover: t.cover, side: 148) }.buttonStyle(Press())
                        }
                    }
                    chart
                    if !store.albums.isEmpty {
                        Heading("Популярные альбомы")
                        Shelf(items: store.albums) { a in NavigationLink(value: Page.album(a.id, a.title, a.cover)) { Card(title: a.title, note: a.artist, cover: a.cover, side: 148) }.buttonStyle(Press()) }
                    }
                }
            }.padding(.bottom, 28)
        }
        .ignoresSafeArea(edges: .top).shade(store.scene ? .black.opacity(0.6) : .black, after: 290)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 150 } action: { _, v in withAnimation(.easeInOut(duration: 0.5)) { over = v } }
        .background { if store.scene { stage.ignoresSafeArea() } }
        .navigationTitle("Главная").toolbarTitleDisplayMode(.inlineLarge).toolbar { Corner() }
        .refreshable { await store.loadHome() }
        .sheet(isPresented: $tuning) { WaveSettings().presentationDetents([.medium, .large], selection: $height).sheetBack() }
        #if targetEnvironment(simulator)
        .onChange(of: Tour.words.tuning) { height = Tour.words.tuning == 2 ? .large : .medium; tuning = Tour.words.tuning > 0 }
        #endif
    }
    private var on: Bool { player.isWave && player.playing }
    private var wave: some View { FieldView(mode: store.shownVisual, playing: player.playing, hero: true, snow: store.winter) }
    /// The ocean under the whole page. It stays where it is and grows darker as the lists come over it.
    private var stage: some View {
        wave.overlay { LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.14), location: 0.62), .init(color: .black.opacity(0.3), location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay { Color.black.opacity(over ? 0.4 : 0) }
    }
    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            if store.scene { Color.clear }
            else {
                // pulled down it grows, scrolled away it stays a little behind
                wave.visualEffect { v, g in
                    let y = g.frame(in: .scrollView).minY, h = max(1, g.size.height)
                    return v.scaleEffect((h + max(0, y)) / h, anchor: .bottom).offset(y: y < 0 ? -y * 0.35 : 0)
                }.clipShape(Above())
                LinearGradient(stops: [.init(color: .clear, location: 0.62), .init(color: .black.opacity(0.6), location: 0.86), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            }
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Моя волна").font(.hero(32)).tracking(-1.1).foregroundStyle(.white)
                    Text(like).font(.body(15)).tracking(-0.2).foregroundStyle(.white.opacity(0.64)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Round(icon: "slider.horizontal.3", name: "Настроить волну", side: 46) { tuning = true }.padding(.bottom, 6)
                PlayRound(on: on) { player.isWave ? player.toggle() : player.playWave() }
            }.padding(.horizontal, Look.side).padding(.bottom, 8).cascade(0)
        }.frame(height: 420).frame(maxWidth: .infinity)
    }
    /// what the wave is made of: the names say more than "for you"
    private var like: String {
        if !store.style.isEmpty { return "В стиле: \(store.style)" }
        var names: [String] = []
        for t in store.forYou where !names.contains(t.artist) { names.append(t.artist); if names.count == 2 { break } }
        return names.isEmpty ? "Музыка, которая не кончается" : names.joined(separator: ", ") + " и похожие"
    }
    @ViewBuilder private var picks: some View {
        if store.user != nil, !store.mixes.isEmpty {
            Heading("Для тебя", page: .picks).cascade(1)
            Shelf(items: store.mixes) { m in
                NavigationLink(value: Page.mix(m.id, m.title, m.cover)) {
                    Pick(cover: m.cover) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Микс").font(.body(12.5)).foregroundStyle(.white.opacity(0.72))
                            Text(m.title).font(.bold(18)).tracking(-0.45).lineLimit(1)
                            if !m.names.isEmpty { Text(m.names).font(.body(12.5)).foregroundStyle(.white.opacity(0.72)).lineLimit(2).multilineTextAlignment(.leading) }
                        }
                    }
                }.buttonStyle(Press())
            }.cascade(2)
        } else if store.user != nil, !store.forYou.isEmpty { Heading("Для тебя", page: .picks).cascade(1); Columns(tracks: store.forYou).cascade(2) }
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

/// Open upwards, closed below: what stays behind the page does not look out from under its dark edge.
private struct Above: Shape { func path(in r: CGRect) -> Path { Path(CGRect(x: r.minX, y: r.minY - 1200, width: r.width, height: r.height + 1200)) } }

/// The wave in the style of one artist, as a list that can be looked through.
struct MixView: View {
    let id: String, title: String, cover: String
    @State private var tracks: [Track]?
    @State private var error: String?
    @State private var run = 0
    var body: some View {
        TrackPage(title: title, icon: "waveform", cover: cover, note: "Микс", tracks: tracks, failed: error, retry: { error = nil; run += 1 })
            .task(id: run) {
                guard tracks == nil else { return }
                do { let t = try await Store.shared.wave(excluding: [], style: id); withAnimation(.easeOut(duration: 0.25)) { tracks = t } }
                catch is CancellationError {} catch { self.error = error.localizedDescription }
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
                }.rowBack()
                Section("В стиле") {
                    if !styles.isEmpty { Picker("Твои исполнители", selection: $style) { Text("Любой").tag(""); ForEach(styles, id: \.self) { Text($0).tag($0) }; if !style.isEmpty, !styles.contains(style) { Text(style).tag(style) } } }
                    TextField("Исполнитель или жанр", text: $style)
                }.rowBack()
                Section { Button("Собрать новую волну", systemImage: "arrow.clockwise") { keep(); Player.shared.playWave() } }.rowBack()
            }.containerBackground(.clear, for: .navigation)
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
    private let store = Store.shared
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
        .safeAreaBar(edge: .top, spacing: 0) { Seeker(text: $query, hint: "Треки, альбомы, исполнители") }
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
            if !store.found.isEmpty {
                Heading("Недавние").overlay(alignment: .bottomTrailing) { Button("Очистить") { withAnimation(.easeOut(duration: 0.25)) { saved = ""; store.found = [] } }.font(.body(15)).foregroundStyle(Look.dim).padding(.vertical, 12).padding(.trailing, Look.side) }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(store.found) { f in
                            Button { again(f) } label: {
                                VStack(spacing: 7) { Cover(url: f.cover, size: 300, corner: f.kind == .artist ? 43 : 11).frame(width: 86); Text(f.title).font(.medium(12.5)).foregroundStyle(.white).lineLimit(1) }.frame(width: 86)
                            }.buttonStyle(Press())
                        }
                    }.padding(.horizontal, Look.side)
                }
                ForEach(recent.prefix(3), id: \.self) { q in askedRow(q) }
            } else if !recent.isEmpty {
                Heading("Недавние").overlay(alignment: .bottomTrailing) { Button("Очистить") { withAnimation(.easeOut(duration: 0.25)) { saved = "" } }.font(.body(15)).foregroundStyle(Look.dim).padding(.vertical, 12).padding(.trailing, Look.side) }
                ForEach(recent.prefix(6), id: \.self) { q in askedRow(q) }
            }
            Heading("Жанры")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(Genre.all) { g in Button { query = g.name } label: { GenreTile(genre: g) }.buttonStyle(Press()) }
            }.padding(.horizontal, Look.side)
        }
    }
    private func askedRow(_ q: String) -> some View {
        Button { query = q } label: {
            HStack(spacing: 14) { Image(systemName: "clock").font(.system(size: 16)).foregroundStyle(Look.dim).frame(width: 22); Text(q).font(.body(16)).foregroundStyle(.white).lineLimit(1); Spacer(); Image(systemName: "arrow.up.left").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim) }
                .padding(.horizontal, Look.side).frame(height: 48).contentShape(.rect)
        }.buttonStyle(RowPress())
    }
    private func keep(_ f: Found) { store.found = [f] + store.found.filter { $0.id != f.id }.prefix(13) }
    private func open(_ a: Album, artist: Bool) { keep(Found(kind: artist ? .artist : .album, id: a.id, title: a.title, cover: a.cover)); Router.shared.open(artist ? .artist(a.id, a.title, a.cover) : .album(a.id, a.title, a.cover)) }
    private func play(_ list: [Track], _ i: Int) { keep(Found(kind: .track, id: list[i].id, title: list[i].title, cover: list[i].cover, track: list[i])); Player.shared.play(list, at: i) }
    private func again(_ f: Found) {
        switch f.kind {
        case .artist: Router.shared.open(.artist(f.id, f.title, f.cover))
        case .album: Router.shared.open(.album(f.id, f.title, f.cover))
        case .track: if let t = f.track { Player.shared.play([t]) }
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
                    if !tracks.isEmpty { Heading("Треки"); TrackList(tracks: Array(tracks.prefix(5)), tap: { play(tracks, $0) }) }
                    if !albums.isEmpty { Heading("Альбомы"); Shelf(items: albums) { a in Button { open(a, artist: false) } label: { Card(title: a.title, note: a.artist, cover: a.cover, side: 148) }.buttonStyle(Press()) } }
                    if artists.count > 1 { Heading("Исполнители"); Shelf(items: artists) { a in Button { open(a, artist: true) } label: { Card(title: a.title, note: "", cover: a.cover, side: 112, round: true) }.buttonStyle(Press()) } }
                    if tracks.count > 5 { Heading("Ещё треки"); TrackList(tracks: Array(tracks.dropFirst(5)), tap: { play(tracks, $0 + 5) }) }
                case .tracks: TrackList(tracks: tracks, tap: { play(tracks, $0) })
                case .albums: ForEach(albums) { a in Button { open(a, artist: false) } label: { line(a, a.artist) }.buttonStyle(RowPress()) }
                case .artists: ForEach(artists) { a in Button { open(a, artist: true) } label: { line(a, "Исполнитель", round: true) }.buttonStyle(RowPress()) }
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
            Button { open(a, artist: true) } label: { best(a.cover, a.title, "Исполнитель", round: true, play: false) }.buttonStyle(Press())
        } else if let t = tracks.first {
            Button { play(tracks, 0) } label: { best(t.cover, t.title, t.artist, round: false, play: true) }.buttonStyle(Press())
        }
    }
    private func best(_ cover: String, _ title: String, _ note: String, round: Bool, play: Bool) -> some View {
        HStack(spacing: 16) {
            Cover(url: cover, size: 400, corner: round ? 46 : 8).frame(width: 92)
            VStack(alignment: .leading, spacing: 4) { Text(title).font(.bold(22)).tracking(-0.3).foregroundStyle(.white).lineLimit(2); Text(note).font(.body(15)).foregroundStyle(Look.dim).lineLimit(1) }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: play ? "play.fill" : "chevron.right").font(.system(size: play ? 20 : 15, weight: .semibold)).foregroundStyle(play ? .white : Look.dim)
        }.padding(14).padding(.trailing, 6).pane().padding(.horizontal, Look.side).padding(.top, 8)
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
    @State private var image: UIImage?
    /// one question to the catalog at a time, and only once for each genre
    private static var line: Task<Void, Never>?
    var body: some View {
        Color(hex: genre.color).mix(with: .black, by: 0.35).frame(height: 104)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .init(x: 0.5, y: 0.25), endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) { Text(genre.name).font(.bold(17)).tracking(-0.4).foregroundStyle(.white).padding(13) }
            .clipShape(.rect(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.1), lineWidth: 0.6) }
            .task(id: cover) { if !cover.isEmpty, image == nil { let i = await Images.shared.tile(cover, genre.color); withAnimation(.easeOut(duration: 0.3)) { image = i } } }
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
                            Cover(url: p.cover, size: 400, corner: 12).padding(.bottom, 7)
                            Text(p.title).font(.medium(15)).tracking(-0.15).foregroundStyle(.white).lineLimit(1)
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
                Text(title).font(.body(19)).tracking(-0.4).foregroundStyle(.white)
                Spacer()
                Text(note).font(.body(16)).monospacedDigit().foregroundStyle(Look.dim).contentTransition(.numericText())
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.dim.opacity(0.7))
            }.padding(.horizontal, Look.side).frame(height: 52).contentShape(.rect)
                .overlay(alignment: .bottom) { if !last { Rectangle().fill(Look.line).frame(height: 0.5).padding(.leading, Look.side) } }
        }.buttonStyle(RowPress())
    }
}

// ---------- a list with a face: albums, playlists, likes, history, downloads

/// The cover fills the top from edge to edge and melts into its own colours; the name stands on it.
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
    @State private var passed = false
    enum Order: String, CaseIterable { case own = "Как в списке", title = "По названию", artist = "По исполнителю", length = "По длительности" }
    @State private var order = Order.own
    @FocusState private var typing: Bool
    private let player = Player.shared
    private var local: Bool { title == LocalFiles.title }
    var body: some View {
        let list = tracks ?? [], shown = sorted(filter.isEmpty ? list : list.filter { ($0.title + " " + $0.artist).localizedCaseInsensitiveContains(filter) })
        let face = cover.isEmpty ? list.first { !$0.cover.isEmpty }?.cover ?? "" : cover
        ScrollView {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    Top(url: face, icon: tracks == nil ? "" : icon)
                    VStack(spacing: 0) {
                        Color.clear.aspectRatio(1 / (Melted.tall - 0.2), contentMode: .fit).allowsHitTesting(false)
                        words(list, shown).padding(.horizontal, Look.side)
                    }
                }
                if finding {
                    HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(Look.soft); TextField("Поиск по трекам", text: $filter).focused($typing).autocorrectionDisabled(); if !filter.isEmpty { Button { filter = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Look.soft) } } }
                        .font(.body(16)).padding(.horizontal, 14).frame(height: 42).background(.white.opacity(0.13), in: .capsule).padding(.horizontal, Look.side).padding(.top, 10).transition(.opacity)
                }
                Group {
                    if let failed, tracks == nil { Notice(icon: "wifi.slash", title: "Не загрузилось", text: failed, retry: retry) }
                    else if tracks == nil { Waiting(rows: 8, bare: bare) }
                    else if list.isEmpty { Notice(icon: "plus.circle", title: "Здесь пока пусто", text: local ? "Добавь музыку из приложения «Файлы»: MP3, M4A, FLAC или WAV." : "Треки появятся, когда ты их добавишь.") }
                    else { TrackList(tracks: shown, ranked: ranked, bare: bare, album: bare ? artist : "", remove: remove).id(order) }
                }.padding(.top, 10).transition(.opacity)
            }.padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top).shade(.black, after: 330, cover: face)
        .background { Glow(url: face).ignoresSafeArea() }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 365 } action: { _, v in withAnimation(.easeOut(duration: 0.2)) { passed = v } }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text(title).font(.semi(16)).lineLimit(1).opacity(passed ? 1 : 0) }
            if list.count > 12 { ToolbarItem(placement: .topBarTrailing) { Button("Найти в списке", systemImage: "magnifyingglass") { withAnimation(.easeOut(duration: 0.22)) { finding.toggle(); filter = "" }; typing = finding } } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { r in if let urls = try? r.get() { Task { await Store.shared.importFiles(urls) } } }
    }
    private func sorted(_ list: [Track]) -> [Track] {
        switch order {
        case .own: list
        case .title: list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: list.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .length: list.sorted { $0.durationMs < $1.durationMs }
        }
    }
    private func total(_ list: [Track]) -> String {
        guard !list.isEmpty else { return "" }
        let minutes = list.reduce(0) { $0 + $1.durationMs } / 60000
        let count = plural(list.count, "трек", "трека", "треков")
        if minutes == 0 { return count }
        return count + (minutes > 90 ? ", \(minutes / 60) ч \(minutes % 60) мин" : ", \(minutes) мин")
    }
    private func words(_ list: [Track], _ shown: [Track]) -> some View {
        let about = [note, total(list)].filter { !$0.isEmpty }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.hero(36)).tracking(-1.5).lineLimit(2).minimumScaleFactor(0.6).shadow(color: .black.opacity(0.35), radius: 14).fixedSize(horizontal: false, vertical: true)
            if !artist.isEmpty {
                Button { Router.shared.open(.artist(artistId, artist, "")) } label: { Text(artist).font(.semi(17)).tracking(-0.3) }.buttonStyle(Press()).padding(.top, 4)
            }
            Text(about.isEmpty ? " " : about).font(.body(14)).foregroundStyle(.white.opacity(0.78)).padding(.top, 3).contentTransition(.opacity)
            HStack(spacing: 2) {
                if local { Sign(icon: "plus.circle", name: "Добавить файлы") { picking = true } }
                else {
                    let all = !list.isEmpty && list.allSatisfy { Store.shared.isSaved($0) }
                    Sign(icon: all ? "checkmark.circle.fill" : "arrow.down.circle", name: "Скачать всё", on: all) { if all { Store.shared.say("Всё уже скачано") } else { list.forEach { Store.shared.download($0) } } }
                }
                Sign(icon: "text.badge.plus", name: "Добавить в очередь") { player.enqueue(shown) }
                if list.count > 3, !ranked {
                    Menu { Picker("Порядок", selection: $order.animation(.smooth(duration: 0.35))) { ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) } } } label: {
                        Image(systemName: "arrow.up.arrow.down").font(.system(size: 19)).foregroundStyle(order == .own ? .white.opacity(0.82) : Store.shared.accent).frame(width: 46, height: 48).contentShape(.rect)
                    }.accessibilityLabel("Порядок треков")
                }
                Spacer(minLength: 0)
                Sign(icon: "shuffle", name: "Перемешать") { player.play(shown.shuffled()) }
                PlayRound(on: mine(shown)) { mine(shown) || paused(shown) ? player.toggle() : player.play(shown) }.padding(.leading, 6)
            }.padding(.leading, -11).padding(.top, 6).disabled(list.isEmpty && !local).opacity(list.isEmpty && tracks != nil && !local ? 0 : 1)
        }.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
    }
    /// what plays now was started here
    private func here(_ shown: [Track]) -> Bool { !player.isWave && !shown.isEmpty && player.queue.first?.id == shown.first?.id && player.queue.count == shown.count }
    private func mine(_ shown: [Track]) -> Bool { player.playing && here(shown) }
    private func paused(_ shown: [Track]) -> Bool { !player.playing && here(shown) }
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
    @State private var passed = false
    var body: some View {
        let a = reader.value, face = a?.cover.isEmpty == false ? a!.cover : cover
        ScrollView {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    Top(url: face, icon: a == nil ? "" : "music.microphone")
                    VStack(spacing: 0) {
                        Color.clear.aspectRatio(1 / (Melted.tall - 0.24), contentMode: .fit).allowsHitTesting(false)
                        words(a).padding(.horizontal, Look.side)
                    }
                }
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
                        }.padding(.top, -10)
                    } else if let error = reader.error { Notice(icon: "wifi.slash", title: "Не загрузилось", text: error) { run += 1 } }
                    else { Waiting(rows: 5).padding(.top, 60) }
                }.transition(.opacity)
            }.padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top).shade(.black, after: 330, cover: face)
        .background { Glow(url: face).ignoresSafeArea() }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 365 } action: { _, v in withAnimation(.easeOut(duration: 0.2)) { passed = v } }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text(a?.name ?? name).font(.semi(16)).lineLimit(1).opacity(passed ? 1 : 0) } }
        .task(id: run) {
            await reader.read("artist " + (id.isEmpty ? name : id), { Artist($0) }) {
                var id = id
                // the profile's favourites come with a name only
                if id.isEmpty {
                    let all = try await Engine.shared.call("search", [name, true])["artists"].list, want = name.lowercased()
                    id = (all.first { ($0["title"].str + $0["name"].str).lowercased() == want } ?? all.first)?["id"].str ?? ""
                }
                if id.isEmpty { throw APIError(message: "Исполнитель не нашёлся") }
                return try await Engine.shared.call("artist", [id])
            }
        }
    }
    private func words(_ a: Artist?) -> some View {
        let l = a?.listeners ?? "", ready = a?.tracks.isEmpty == false
        return VStack(alignment: .leading, spacing: 0) {
            Text(a?.name ?? name).font(.hero(42)).tracking(-1.9).lineLimit(2).minimumScaleFactor(0.5).shadow(color: .black.opacity(0.35), radius: 14).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 2) {
                Text(l.isEmpty ? " " : ArtistView.crowd(l)).font(.body(15)).tracking(-0.2).foregroundStyle(.white.opacity(0.8)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Sign(icon: "dot.radiowaves.left.and.right", name: "Радио по исполнителю") { if let t = a?.tracks.first { Player.shared.playRadio(t) } }
                Sign(icon: "shuffle", name: "Перемешать") { if let t = a?.tracks { Player.shared.play(t.shuffled()) } }
                PlayRound { if let t = a?.tracks { Player.shared.play(t) } }.padding(.leading, 6)
            }.disabled(!ready)
        }.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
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
