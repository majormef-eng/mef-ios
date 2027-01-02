import SwiftUI

/// The picture of a person in the corner of a page opens the profile.
struct Corner: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            let store = Store.shared
            Button { Router.shared.open(.settings) } label: {
                if let u = store.user { Avatar(url: u.avatar, name: u.name, side: 36, hat: true) }
                else { Image(systemName: "person.crop.circle.fill").font(.system(size: 32)).foregroundStyle(.white, .white.opacity(0.22)) }
            }.buttonStyle(Press()).accessibilityLabel(tr("Профиль и настройки"))
        }.sharedBackgroundVisibility(.hidden)
    }
}

struct HomeView: View {
    @AppStorage("scrollHint") private var scrollHint = false
    private let store = Store.shared
    private let player = Player.shared
    @State private var period = "week"
    @State private var charts: [String: [Track]] = [:]
    @State private var place = Place()
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                #if targetEnvironment(simulator)
                if !Tour.words.low { Hero() }
                #else
                Hero()
                #endif
                if let new = store.release { NewVersion(release: new).padding(.horizontal, Look.side).padding(.top, 14) }
                if store.user != nil && store.homeLikes {
                    LikesCard().padding(.horizontal,Look.side).padding(.top,20)
                }
                if store.user != nil && store.homeLists && !store.playlists.isEmpty {
                    Heading(tr("Плейлисты"))
                    Shelf(items:store.playlists) { p in
                        NavigationLink(value:Page.playlist(p.id,p.title,p.cover)) {
                            Card(title:p.title,note:plural(p.count,"трек","трека","треков"),cover:p.cover,side:148)
                        }.buttonStyle(Press())
                    }
                }
                if store.homeFailed && store.forYou.isEmpty && store.chart.isEmpty {
                    Notice(icon: "wifi.slash", title: tr("Нет связи с сервером"), text: tr("Скачанная музыка есть в медиатеке.")) { Task { await store.loadHome() } }
                } else {
                    picks
                    if !store.history.isEmpty {
                        Heading(tr("Недавно"), page: .history)
                        Shelf(items: Array(store.history.prefix(15))) { t in
                            Button { player.play(store.history, at: store.history.firstIndex(of: t) ?? 0) } label: { Card(title: t.title, note: t.artist, cover: t.cover, side: 148).pale(t) }.buttonStyle(Press())
                        }
                    }
                    chart
                    if !store.albums.isEmpty {
                        Heading(tr("Популярные альбомы"))
                        Shelf(items: store.albums) { a in NavigationLink(value: Page.album(a.id, a.title, a.cover)) { Card(title: a.title, note: a.artist, cover: a.cover, side: 148) }.buttonStyle(Press()) }
                    }
                }
            }.padding(.bottom, 28)
        }
        .scrollIndicators(scrollHint ? .automatic : .hidden, axes:.vertical)
        .ignoresSafeArea(edges: .top).shade(store.scene ? .black.opacity(0.6) : .black, after: 290)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 150 } action: { _, v in withAnimation(.easeInOut(duration: 0.5)) { place.over = v } }
        .background { if store.scene { Stage(place: place).ignoresSafeArea() } }
        .navigationTitle(tr("Главная")).toolbarTitleDisplayMode(.inlineLarge).toolbar { Corner() }
        .refreshable { charts = [:]; await store.loadHome(); await store.loadLibrary() }
        .onChange(of:store.blockRevision) { charts = [:]; period = "week" }
    }
    @ViewBuilder private var picks: some View {
        if store.user != nil, !store.mixes.isEmpty {
            Heading(tr("Для тебя"), page: .picks).cascade(1)
            Shelf(items: store.mixes) { m in
                let number = (store.mixes.firstIndex { $0.id == m.id } ?? 0) + 1
                NavigationLink(value: Page.mix(m.id, m.title, m.cover)) {
                    Pick(cover: m.cover, mix: number) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Daily Mix \(number)").font(.bold(18)).tracking(-0.45).lineLimit(1)
                            Text([m.title, m.names].filter { !$0.isEmpty }.joined(separator: ", ")).font(.body(12.5)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                        }
                    }
                }.buttonStyle(Press())
            }.cascade(2)
        } else if store.user != nil, !store.forYou.isEmpty { Heading(tr("Для тебя"), page: .picks).cascade(1); Columns(tracks: store.forYou).cascade(2) }
    }
    private static var periods: [(String, String)] { [("today", tr("Сегодня")), ("week", tr("Неделя")), ("month", tr("Месяц")), ("all", tr("Всё время"))] }
    @ViewBuilder private var chart: some View {
        let list = period == "week" ? store.chart : charts[period] ?? []
        Heading(tr("Чарт"), page: .chart)
            .overlay(alignment: .bottomTrailing) {
                Menu { Picker(tr("Период"), selection: $period) { ForEach(HomeView.periods, id: \.0) { Text($0.1).tag($0.0) } } } label: {
                    HStack(spacing: 4) { Text(HomeView.periods.first { $0.0 == period }!.1).font(.body(15)); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)) }.foregroundStyle(Look.dim).padding(.vertical, 12).contentShape(.rect)
                }.padding(.trailing, Look.side)
            }
        ZStack(alignment: .top) { if list.isEmpty { Text(tr("Для чарта пока мало прослушиваний")).foregroundStyle(Look.dim).padding() } else { Columns(tracks: list, ranked: true).id(period).transition(.opacity) } }.animation(.easeOut(duration: 0.25), value: period)
            .task(id: period) {
                guard period != "week", charts[period] == nil else { return }
                do { let new = try await ChartView.read(period); withAnimation(.easeOut(duration: 0.25)) { charts[period] = new } }
                catch is CancellationError {} catch { store.say(error.localizedDescription) }
            }
    }
}

/// Whether the lists have come over the ocean.
@MainActor @Observable private final class Place { var over = false }
/// The ocean under the whole page. It stays where it is and grows darker as the lists come over it.
private struct Stage: View {
    let place: Place
    var body: some View {
        Sea(seen: true).overlay { LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.14), location: 0.62), .init(color: .black.opacity(0.3), location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay { Color.black.opacity(place.over ? 0.4 : 0) }
    }
}
/// The wave behind the title: it alone knows whether the music plays, the page around it is not made again for that.
private struct Sea: View {
    var seen: Bool
    var body: some View { FieldView(mode: Store.shared.shownVisual, playing: Player.shared.playing, hero: true, snow: Store.shared.winter, seen: seen && !Router.shared.player && !Router.shared.still) }
}
private struct Hero: View {
    private let store = Store.shared
    private let player = Player.shared
    @State private var tuning = false
    @State private var height = PresentationDetent.tall
    @State private var seen = true
    private var on: Bool { player.isWave && player.playing }
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if store.scene { Color.clear }
            else {
                // pulled down it grows, scrolled away it stays a little behind
                Sea(seen: seen).visualEffect { v, g in
                    let y = g.frame(in: .scrollView).minY, h = max(1, g.size.height)
                    return v.scaleEffect((h + max(0, y)) / h, anchor: .bottom).offset(y: y < 0 ? -y * 0.35 : 0)
                }.clipShape(Above())
                LinearGradient(stops: [.init(color: .clear, location: 0.62), .init(color: .black.opacity(0.6), location: 0.86), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            }
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Моя волна")).font(.hero(38)).tracking(-1.1).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.65)
                    Text(like).font(.body(15)).tracking(-0.2).foregroundStyle(.white.opacity(0.64)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Round(icon: "slider.horizontal.3", name: tr("Настроить волну"), side: 46) { tuning = true }.padding(.bottom, 6)
                PlayRound(on: on) { player.isWave ? player.toggle() : player.playWave() }
            }.padding(.horizontal, Look.side).padding(.bottom, 8).cascade(0)
        }.frame(height: 420).frame(maxWidth: .infinity)
        .onScrollVisibilityChange(threshold: 0.01) { seen = $0 }
        .sheet(isPresented: $tuning) { WaveSettings().presentationDetents([.medium, .tall], selection: $height).sheetBack() }
        #if targetEnvironment(simulator)
        .onChange(of: Tour.words.tuning) { height = Tour.words.tuning == 2 ? .tall : .medium; tuning = Tour.words.tuning > 0 }
        #endif
    }
    /// what the wave is made of: the names say more than "for you"
    private var like: String {
        if !store.style.isEmpty { return tr("В стиле: \(store.style)") }
        var names: [String] = []
        for t in store.forYou where !names.contains(t.artist) { names.append(t.artist); if names.count == 2 { break } }
        return names.isEmpty ? tr("Музыка, которая не кончается") : names.joined(separator: ", ") + tr(" и похожие")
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
        TrackPage(title: title, icon: "waveform", cover: cover, note: tr("Микс"), tracks: tracks, mixStyle: id, failed: error, retry: { error = nil; run += 1 })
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
        TrackPage(title: tr("Чарт"), icon: "chart.bar.fill", note: tr("Что слушают в MEF"), tracks: tracks ?? Store.shared.chart, ranked: true)
            .task { if tracks == nil, let t = try? await ChartView.read("week") { tracks = t } }
    }
}

// ---------- search

struct SearchView: View {
    private enum Part: String, CaseIterable { case all = "Всё", tracks = "Треки", albums = "Альбомы", artists = "Исполнители", playlists = "Плейлисты" }
    @State private var query = ""
    private struct Answer { var id = 0, tracks: [Track] = [], albums: [Album] = [], artists: [Album] = [], playlists: [Playlist] = []; var none: Bool { tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty } }
    @State private var answer = Answer()
    private var tracks: [Track] { answer.tracks }
    private var albums: [Album] { answer.albums }
    private var artists: [Album] { answer.artists }
    @State private var spot = ScrollPosition(edge: .top)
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
    private var face: Int { asked.isEmpty ? 0 : error != nil ? 2 : !answer.none ? 3 : busy || shown != asked ? 1 : 4 }
    private var playlists: [Playlist] { answer.playlists }
    private func show(_ o: JSON, _ lists: [Playlist] = [], keepPrefix: Bool = false) {
        var new = Answer(id: answer.id, tracks: Track.list(o["tracks"]), albums: o["albums"].list.compactMap { Album($0) }, artists: o["artists"].list.compactMap { Album($0) }, playlists: lists)
        if keepPrefix && asked.count <= 3 && shown == asked {
            var seen = Set<String>()
            new.tracks = (Array(answer.tracks.prefix(4)) + new.tracks).filter { seen.insert($0.id).inserted }
        }
        let query = asked.lowercased()
        func rank(_ t: Track) -> Int {
            let name = t.title.lowercased(), artist = t.artist.lowercased()
            guard name == query || artist + " " + name == query || name + " " + artist == query else { return 2 }
            return t.albumId.isEmpty || t.artistId.isEmpty ? 1 : 0
        }
        new.tracks.sort { rank($0) < rank($1) }
        shown = asked
        // the same answer again: nothing on the page moves
        if new.tracks.map(\.id) == tracks.map(\.id), new.albums.map(\.id) == albums.map(\.id), new.artists.map(\.id) == artists.map(\.id), new.playlists.map(\.id) == playlists.map(\.id) { return }
        new.id += 1
        if !answer.none { spot.scrollTo(edge: .top) }
        withAnimation(.easeOut(duration: 0.22)) { answer = new }
    }
    var body: some View {
        ScrollView {
            // one over the other: what leaves does not push what comes
            ZStack(alignment: .top) {
                switch face {
                case 0: start.transition(.opacity)
                case 1: Waiting(rows: 9).padding(.top, 12).transition(.opacity)
                case 2: Notice(icon: "wifi.slash", title: tr("Поиск не ответил"), text: error ?? "") { run += 1 }.transition(.opacity)
                case 3: results.id(answer.id).transition(.opacity)
                default: Notice(icon: "magnifyingglass", title: tr("Ничего не нашлось"), text: tr("Попробуй написать иначе.")).transition(.opacity)
                }
            }.frame(maxWidth: .infinity).padding(.bottom, 28).animation(.easeOut(duration: 0.22), value: face)
        }
        .scrollPosition($spot)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(tr("Поиск")).toolbarTitleDisplayMode(.inlineLarge).toolbar { Corner() }
        .safeAreaBar(edge: .top, spacing: 0) { Seeker(text: $query, hint: tr("Треки, альбомы, исполнители")) }
        #if targetEnvironment(simulator)
        .onChange(of: Tour.words.query) { query = Tour.words.query }
        #endif
        .onChange(of: Edits.shared.edition) { if !asked.isEmpty { run += 1 } }
        .task(id: "\(run) \(query)") {
            let q = asked
            error = nil
            guard !q.isEmpty else { answer = Answer(id: answer.id + 1); part = .all; shown = ""; busy = false; return }
            if q != shown { shown = ""; answer = Answer(id: answer.id + 1) }
            do {
                // the same words as before: the old answer at once, the new one after it
                let key = "search " + q.lowercased()
                if let old = await Recall.read(key) { try Task.checkCancellation(); show(old) }
                try await Task.sleep(for: .milliseconds(115))
                let preview = Task { @MainActor in
                    if q.count >= 2, let hit = try? await API.shared.get("search", ["q": q]),
                       !Task.isCancelled, asked == q, !hit["tracks"].list.isEmpty { show(hit) }
                }
                defer { preview.cancel() }
                try await Task.sleep(for: .milliseconds(170))
                busy = true
                async let others = try? API.shared.get("playlists/search", ["q": q])
                let o = try await Engine.shared.call("search", [q, true])
                let lists = await others?.list.compactMap { Playlist($0) } ?? []
                try Task.checkCancellation()
                preview.cancel()
                if !o["tracks"].list.isEmpty || answer.none { show(o, lists, keepPrefix:true) }
                Recall.keep(key, o)
                if !o["tracks"].list.isEmpty && (2...120).contains(q.count) {
                    Task { _ = try? await API.shared.post("catalog/index", ["query": q]) }
                }
                busy = false
                saved = ([q] + recent.filter { $0.lowercased() != q.lowercased() }).prefix(12).joined(separator: "\n")
                _ = try? await API.shared.post("events/search", ["query": q])
            } catch is CancellationError {} catch { guard !Task.isCancelled else { return }; busy = false; if answer.none { self.error = error.localizedDescription } }
        }
    }
    private var start: some View {
        VStack(spacing: 0) {
            if !store.found.isEmpty {
                Heading(tr("Недавние")).overlay(alignment: .bottomTrailing) { Button(tr("Очистить")) { withAnimation(.easeOut(duration: 0.25)) { saved = ""; store.found = [] } }.font(.body(15)).foregroundStyle(Look.dim).padding(.vertical, 12).padding(.trailing, Look.side) }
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
                Heading(tr("Недавние")).overlay(alignment: .bottomTrailing) { Button(tr("Очистить")) { withAnimation(.easeOut(duration: 0.25)) { saved = "" } }.font(.body(15)).foregroundStyle(Look.dim).padding(.vertical, 12).padding(.trailing, Look.side) }
                ForEach(recent.prefix(6), id: \.self) { q in askedRow(q) }
            }
            Heading(tr("Жанры"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(Genre.all) { g in Button { query = g.title } label: { GenreTile(genre: g) }.buttonStyle(Press()) }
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
        case .playlist: Router.shared.open(.playlist(f.id, f.title, f.cover))
        case .track: if let t = f.track { Player.shared.play([t]) }
        }
    }
    @ViewBuilder private var results: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Part.allCases, id: \.self) { p in
                        Button { withAnimation(.easeOut(duration: 0.22)) { part = p } } label: { Text(said(p.rawValue)).font(.medium(14.5)).padding(.horizontal, 15).frame(height: 34).chip(part == p) }.buttonStyle(Press())
                    }
                }.padding(.horizontal, Look.side)
            }.padding(.top, 8).padding(.bottom, 6).sensoryFeedback(.selection, trigger: part)
            ZStack(alignment: .top) {
                switch part {
                case .all: VStack(spacing: 0) {
                    top
                    if !tracks.isEmpty { Heading(tr("Треки")); TrackList(tracks: Array(tracks.prefix(5)), quickLike: true, tap: { play(tracks, $0) }) }
                    if !albums.isEmpty { Heading(tr("Альбомы")); Shelf(items: albums) { a in Button { open(a, artist: false) } label: { Card(title: a.title, note: a.artist, cover: a.cover, side: 148) }.buttonStyle(Press()) } }
                    if artists.count > 1 { Heading(tr("Исполнители")); Shelf(items: artists) { a in Button { open(a, artist: true) } label: { Card(title: a.title, note: "", cover: a.cover, side: 112, round: true) }.buttonStyle(Press()) } }
                    if !playlists.isEmpty { Heading(tr("Плейлисты")); Shelf(items: playlists) { p in Button { open(p) } label: { Card(title: p.title, note: p.owner, cover: p.cover, side: 148) }.buttonStyle(Press()) } }
                    if tracks.count > 5 { Heading(tr("Ещё треки")); TrackList(tracks: Array(tracks.dropFirst(5)), quickLike: true, tap: { play(tracks, $0 + 5) }) }
                    }.transition(.opacity)
                case .tracks: TrackList(tracks: tracks, quickLike: true, tap: { play(tracks, $0) }).transition(.opacity)
                case .albums: VStack(spacing: 0) { ForEach(albums) { a in Button { open(a, artist: false) } label: { line(a, a.artist) }.buttonStyle(RowPress()) } }.transition(.opacity)
                case .playlists: Group { if playlists.isEmpty { Notice(icon: "music.note.list", title: tr("Плейлистов не нашлось"), text: tr("Здесь видны плейлисты, открытые для всех.")) } else { VStack(spacing: 0) { ForEach(playlists) { p in Button { open(p) } label: { row(p.cover, p.title, p.owner + ", " + plural(p.count, "трек", "трека", "треков")) }.buttonStyle(RowPress()) } } } }.transition(.opacity)
                case .artists: VStack(spacing: 0) { ForEach(artists) { a in Button { open(a, artist: true) } label: { line(a, tr("Исполнитель"), round: true) }.buttonStyle(RowPress()) } }.transition(.opacity)
                }
            }
        }
    }
    private func open(_ p: Playlist) { keep(Found(kind: .playlist, id: p.id, title: p.title, cover: p.cover)); Router.shared.open(.playlist(p.id, p.title, p.cover)) }
    private func line(_ a: Album, _ note: String, round: Bool = false) -> some View { row(a.cover, a.title, note, round: round) }
    private func row(_ cover: String, _ title: String, _ note: String, round: Bool = false) -> some View {
        HStack(spacing: 13) {
            Cover(url: cover, corner: round ? 28 : 6).frame(width: 56)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.body(16)).foregroundStyle(.white); Text(note).font(.body(13.5)).foregroundStyle(Look.dim) }.lineLimit(1)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim)
        }.padding(.horizontal, Look.side).padding(.vertical, 6).contentShape(.rect)
    }
    /// the best answer stands apart: the artist when the words are a name, the song otherwise
    @ViewBuilder private var top: some View {
        let q = asked.lowercased()
        if let a = artists.first, a.title.lowercased().hasPrefix(q) || q.hasPrefix(a.title.lowercased()) {
            Button { open(a, artist: true) } label: { best(a.cover, a.title, tr("Исполнитель"), round: true, play: false) }.buttonStyle(Press())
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
    var title: String { said(name) }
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
            .overlay(alignment: .bottomLeading) { Text(genre.title).font(.bold(17)).tracking(-0.4).foregroundStyle(.white).padding(13) }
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

/// Your music: what you love stands first and large, the rest one touch away, and below it the people and records your likes are made of.
struct LibraryView: View {
    private let store = Store.shared
    @State private var naming = false
    @State private var sharing: Playlist?
    @State private var renaming: Playlist?
    @State private var name = ""
    @State private var people: [Loved] = []
    @State private var records: [Loved] = []
    private struct Loved: Identifiable { let id: String, title: String, note: String, cover: String, page: Page }
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                LikesCard().padding(.horizontal, Look.side).padding(.top, 6).cascade(0)
                HStack(spacing: 10) {
                    tile(tr("Загрузки"), "arrow.down.circle", store.downloads.isEmpty ? tr("Пусто") : plural(store.downloads.count, "трек", "трека", "треков"), .downloads)
                    tile(tr("История"), "clock", tr("Что играло"), .history, needsUser: true)
                    tile(tr("С телефона"), "folder", store.locals.isEmpty ? tr("Свои файлы") : plural(store.locals.count, "файл", "файла", "файлов"), .locals)
                }.padding(.horizontal, Look.side).padding(.top, 10).cascade(1)
                Heading(tr("Плейлисты")).cascade(2)
                playlistGrid
                listeningShelves
            }.padding(.bottom, 28)
        }
        .navigationTitle(tr("Медиатека")).toolbarTitleDisplayMode(.inlineLarge).toolbar { Corner() }
        .refreshable { await store.loadLibrary(); await gather() }
        .task(id: accountKey) { await gather() }
        .onChange(of: Edits.shared.edition) { Task { await gather() } }
        .alert(tr("Название плейлиста"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { p in
            TextField(tr("Название"), text: $name)
            Button(tr("Сохранить")) { let t = name; name = ""; store.attempt { try await API.shared.call("PATCH", "playlists/\(p.id)", body: ["title": t]); await store.loadLibrary() } }
            Button(tr("Отмена"), role: .cancel) { name = "" }
        }
        .sheet(isPresented: $naming) { NewPlaylist().presentationDetents([.height(470)]).presentationDragIndicator(.visible).sheetBack() }
        .sheet(item: $sharing) { p in ShareSheet(id: p.id, title: p.title, cover: p.cover, visibility: p.visibility, mine: p.owner.isEmpty).presentationDetents([.medium, .tall]).presentationDragIndicator(.visible).sheetBack() }
    }
    private var accountKey: String {
        let user = store.user?.id ?? ""
        let followed = store.stars.map(\.id).joined(separator:",")
        return [user,followed,store.history.first?.id ?? ""].joined(separator:"|")
    }
    private var playlistGrid: some View {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 20) {
                    Button { store.user == nil ? (store.showAuth = true) : (naming = true) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Color.clear.aspectRatio(1, contentMode: .fit).overlay { Image(systemName: "plus").font(.system(size: 34, weight: .light)).foregroundStyle(.white) }.pane(12).padding(.bottom, 7)
                            Text(tr("Новый плейлист")).font(.medium(15)).tracking(-0.15).foregroundStyle(.white)
                            Text(store.playlists.isEmpty ? tr("Собери первый") : " ").font(.body(13.5)).foregroundStyle(Look.dim)
                        }.lineLimit(1).contentShape(.rect)
                    }.buttonStyle(Press(0.95))
                    ForEach(store.playlists) { p in
                        NavigationLink(value: Page.playlist(p.id, p.title, p.cover)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Cover(url: p.cover, size: 400, corner: 12).padding(.bottom, 7)
                                Text(p.title).font(.medium(15)).tracking(-0.15).foregroundStyle(.white).lineLimit(1)
                                HStack(spacing: 5) {
                                    if p.owner.isEmpty, let sign = Access.of(p.visibility) { Image(systemName: sign.icon).font(.system(size: 11, weight: .semibold)).accessibilityLabel(said(sign.name)) }
                                    Text(p.owner.isEmpty ? plural(p.count, "трек", "трека", "треков") : p.owner).lineLimit(1)
                                }.font(.body(13.5)).foregroundStyle(Look.dim)
                            }
                        }.buttonStyle(Press(0.95))
                        .contextMenu {
                            Button(tr("Поделиться"), systemImage: "square.and.arrow.up") { sharing = p }
                            Button(tr("Заблокировать плейлист"),systemImage:"nosign") { store.hideList(p.id) }
                            if p.owner.isEmpty {
                                Button(tr("Переименовать"), systemImage: "pencil") { name = p.title; renaming = p }
                                Button(tr("Удалить"), systemImage: "trash", role: .destructive) { store.attempt { try await API.shared.call("DELETE", "playlists/\(p.id)"); await store.loadLibrary() } }
                            } else { Button(tr("Убрать из медиатеки"), systemImage: "minus.circle", role: .destructive) { store.attempt { try await API.shared.call("DELETE", "playlists/\(p.id)/save"); await store.loadLibrary() } } }
                        }
                    }
                }.padding(.horizontal, Look.side).cascade(3)
    }
    @ViewBuilder private var listeningShelves: some View {
                if !store.stars.isEmpty {
                    Heading(tr("Любимые исполнители"))
                    Shelf(items: store.stars) { a in NavigationLink(value: Page.artist(a.id, a.name, a.cover)) { Card(title: a.name, note: "", cover: a.cover, side: 104, round: true) }.buttonStyle(Press(0.94)) }
                }
                if !people.isEmpty {
                    Heading(tr("Часто слушаешь"))
                    Shelf(items: people) { a in NavigationLink(value: a.page) { Card(title: a.title, note: a.note, cover: a.cover, side: 104, round: true) }.buttonStyle(Press(0.94)) }
                }
                if !records.isEmpty {
                    Heading(tr("Альбомы из истории"))
                    Shelf(items: records) { a in NavigationLink(value: a.page) { Card(title: a.title, note: a.note, cover: a.cover, side: 148) }.buttonStyle(Press(0.95)) }
                }
    }
    private func gather() async {
        guard let id = store.user?.id else { people = []; records = []; return }
        guard let o = try? await API.shared.get("me/listened"), !Task.isCancelled, store.user?.id == id else { return }
        let named = o["artists"].list.map { j in
            Loved(id:j["id"].str,title:j["name"].str,note:plural(j["plays"].int,"прослушивание","прослушивания","прослушиваний"),
                  cover:j["cover"].str,page:.artist(j["id"].str,j["name"].str,""))
        }
        people = named
        records = o["albums"].list.map { j in
            Loved(id:j["id"].str,title:j["title"].str,note:j["artist"].str,cover:j["cover"].str,
                  page:.album(j["id"].str,j["title"].str,j["cover"].str))
        }
        guard !named.isEmpty, let faces = try? await API.shared.post("artists/faces", ["artists":named.map { ["id":$0.id,"name":$0.title] }])["faces"].list.map(\.str),
              !Task.isCancelled, store.user?.id == id, faces.count == named.count else { return }
        people = zip(named,faces).map { a,f in Loved(id:a.id,title:a.title,note:a.note,cover:f.isEmpty ? a.cover : f,page:a.page) }
    }
    private func tile(_ title: String, _ icon: String, _ note: String, _ page: Page, needsUser: Bool = false) -> some View {
        Button { needsUser && store.user == nil ? (store.showAuth = true) : Router.shared.open(page) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: icon).font(.system(size: 22)).foregroundStyle(store.accent).frame(height: 26)
                Spacer(minLength: 0)
                Text(title).font(.semi(15)).tracking(-0.3).foregroundStyle(.white).minimumScaleFactor(0.85)
                Text(note).font(.body(12.5)).foregroundStyle(Look.dim).contentTransition(.opacity)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).frame(height: 76).padding(13).contentShape(.rect).pane(18)
        }.buttonStyle(Press(0.94))
    }
}

/// The likes: a wide card in the colours of the last one, with the newest covers laid out like a hand of cards.
private struct LikesCard: View {
    private let store = Store.shared
    @State private var open = false
    private var covers: [String] { var all: [String] = []; for t in store.likes where !t.cover.isEmpty && !all.contains(t.cover) { all.append(t.cover); if all.count == 3 { break } }; return all }
    var body: some View {
        let covers = covers, n = store.likes.count
        ZStack(alignment: .bottomLeading) {
            Button { store.user == nil && n == 0 ? (store.showAuth = true) : Router.shared.open(.likes) } label: {
                ZStack(alignment: .leading) {
                    Look.surface
                    // as tall as on a page: squeezed into the card its colours would turn into stripes
                    if let first = covers.first { Glow(url: first).frame(height: 760).frame(height: 172).clipped() }
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("Любимые")).font(.hero(28)).tracking(-1)
                            Text(n == 0 ? (store.user == nil ? tr("Войди, и они будут на всех устройствах") : tr("Нажимай на сердце у трека")) : plural(n, "трек", "трека", "треков")).font(.body(15)).foregroundStyle(.white.opacity(0.78)).contentTransition(.numericText())
                        }.fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }.padding(18).frame(maxHeight: .infinity, alignment: .top)
                    HStack { Spacer(minLength: 0)
                        ZStack {
                            ForEach(Array(covers.enumerated().reversed()), id: \.element) { i, c in
                                Cover(url: c, size: 400, corner: 11).frame(width: 116).shadow(color: .black.opacity(0.28), radius: 10, y: 5)
                                    .rotationEffect(.degrees(open ? Double(i) * 9 - 5 : 0), anchor: .bottomLeading).offset(x: open ? CGFloat(i) * 13 : 0)
                            }
                        }.padding(.trailing, 46)
                    }
                }.foregroundStyle(.white).frame(height: 172).clipShape(.rect(cornerRadius: 24, style: .continuous)).contentShape(.rect)
            }.buttonStyle(Press(0.975))
            if n > 0 { PlayRound(side: 50) { Player.shared.play(store.likes) }.padding(18) }
        }
        .onAppear { if !open { withAnimation(.spring(duration: 0.7, bounce: 0.32).delay(0.15)) { open = true } } }
    }
}

// ---------- a list with a face: albums, playlists, likes, history, downloads

/// The cover fills the top from edge to edge and melts into its own colours; the name stands on it.
struct TrackPage: View {
    let title: String
    var icon = "music.note"
    var cover = ""
    /// nil where there is none; empty while its name is on its way: its line is kept free
    var artist: String?
    var artistId = ""
    var note = ""
    /// nil while they are on their way
    let tracks: [Track]?
    var mixStyle: String?
    private var follow: String? { mixStyle ?? (playlist == nil ? nil : "") }
    var ranked = false
    var bare = false
    var failed: String?
    var retry: () -> Void = {}
    /// takes a track out of a playlist of yours
    var remove: ((Track) -> Void)?
    var removable: Set<String>?
    /// a playlist can be shared, kept, opened for others
    var playlist: Playlist?
    var changed: () -> Void = {}
    /// all its songs may get a heart at once
    var loving = false
    var categories = false
    @State private var groups: [String:Set<String>] = [:]
    @State private var category = ""
    @State private var editingTitle = false
    @State private var newTitle = ""
    @State private var sharing = false
    @State private var filter = ""
    @State private var finding = false
    @State private var picking = false
    enum Order: String, CaseIterable { case own = "Как в списке", newest = "Сначала новые", title = "По названию", artist = "По исполнителю", length = "По длительности" }
    @State private var order = Order.own
    @FocusState private var typing: Bool
    private let player = Player.shared
    private var local: Bool { title == LocalFiles.title }
    var body: some View {
        let allTracks = tracks ?? []
        let choices = SelectionOptions.categories.filter { groups[$0.0]?.isEmpty == false }
        let list = groups[category].map { ids in allTracks.filter { ids.contains($0.id) } } ?? allTracks
        let shown = sorted(filter.isEmpty ? list : list.filter { ($0.title + " " + $0.artist).localizedCaseInsensitiveContains(filter) })
        let face = cover.isEmpty ? allTracks.first { !$0.cover.isEmpty }?.cover ?? "" : cover
        ScrollView {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    Top(url: face, icon: tracks == nil ? "" : icon)
                    VStack(spacing: 0) {
                        Color.clear.aspectRatio(1 / (Melted.tall - 0.2), contentMode: .fit).allowsHitTesting(false)
                        words(list, shown).padding(.horizontal, Look.side)
                    }
                }
                if categories && !choices.isEmpty {
                    ChoiceStrip(items:[("","Всё")] + choices, value:$category).padding(.top,12)
                }
                if finding {
                    HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(Look.soft); TextField(tr("Поиск по трекам"), text: $filter).focused($typing).autocorrectionDisabled(); if !filter.isEmpty { Button { filter = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Look.soft) } } }
                        .font(.body(16)).padding(.horizontal, 14).frame(height: 42).background(.white.opacity(0.13), in: .capsule).padding(.horizontal, Look.side).padding(.top, 10).transition(.opacity)
                }
                // one over the other: what leaves does not push what comes
                ZStack(alignment: .top) {
                    if let failed, tracks == nil { Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: failed, retry: retry).transition(.opacity) }
                    else if tracks == nil { Waiting(rows: 8, bare: bare, ranked: ranked).transition(.opacity) }
                    else if list.isEmpty { Notice(icon: "plus.circle", title: tr("Здесь пока пусто"), text: local ? tr("Добавь музыку из приложения «Файлы»: MP3, M4A, FLAC или WAV.") : tr("Треки появятся, когда ты их добавишь.")).transition(.opacity) }
                    else { TrackList(tracks: shown, ranked: ranked, bare: bare, album: bare ? artist ?? "" : "", remove: remove, removable: removable, tap: { player.play(shown, at: $0, follow: follow) }).id(order).transition(.opacity) }
                }.padding(.top, 10)
            }.padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top).shade(.black, after: 330, cover: face)
        .background { Glow(url: face).ignoresSafeArea() }
        .named(title)
        .task(id:categories ? tracks?.count : nil) {
            guard categories, let o = try? await API.shared.get("me/categories"), !Task.isCancelled else { return }
            var new: [String:Set<String>] = [:]
            for (key,_) in SelectionOptions.categories {
                let items = Set(o["groups"][key].list.map(\.str))
                if !items.isEmpty { new[key] = items }
            }
            groups = new
            if groups[category] == nil { category = "" }
        }
        .toolbar {
            // always in its place: a button that comes later moves the bar
            ToolbarItem(placement: .topBarTrailing) { Button(tr("Найти в списке"), systemImage: "magnifyingglass") { withAnimation(.easeOut(duration: 0.22)) { finding.toggle(); filter = "" }; typing = finding }.disabled(list.isEmpty) }
        }
        .alert(tr("Название плейлиста"), isPresented: $editingTitle) {
            TextField(tr("Название"), text: $newTitle)
            Button(tr("Сохранить")) {
                if let p = playlist {
                    let title = newTitle
                    Store.shared.attempt {
                        try await API.shared.call("PATCH", "playlists/\(p.id)", body: ["title": title])
                        changed()
                        await Store.shared.loadLibrary()
                    }
                }
            }
            Button(tr("Отмена"), role: .cancel) {}
        }
        .sheet(isPresented: $sharing) { if let p = playlist { ShareSheet(id: p.id, title: p.title, cover: face, visibility: p.visibility, mine: p.mine, changed: changed).presentationDetents([.medium, .tall]).presentationDragIndicator(.visible).sheetBack() } }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { r in if let urls = try? r.get() { Task { await Store.shared.importFiles(urls) } } }
    }
    private func sorted(_ list: [Track]) -> [Track] {
        switch order {
        case .own: list
        case .newest: Array(list.reversed())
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
        return count + (minutes > 90 ? tr(", \(minutes / 60) ч \(minutes % 60) мин") : tr(", \(minutes) мин"))
    }
    /// somebody else's playlist among mine, or out of there
    private func keep(_ p: Playlist) {
        guard Store.shared.user != nil else { Store.shared.showAuth = true; return }
        Store.shared.attempt { try await API.shared.call(p.saved ? "DELETE" : "PUT", "playlists/\(p.id)/save"); Store.shared.say(p.saved ? tr("Убрано из медиатеки") : tr("Плейлист в медиатеке")); changed(); await Store.shared.loadLibrary() }
    }
    private func words(_ list: [Track], _ shown: [Track]) -> some View {
        let about = [note, total(list)].filter { !$0.isEmpty }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.hero(36)).tracking(-1.5).lineLimit(2).minimumScaleFactor(0.6).shadow(color: .black.opacity(0.35), radius: 14).fixedSize(horizontal: false, vertical: true)
            if let artist {
                Button { if Router.names(artist).count > 1, let t = list.first { var whole = t; whole.artist = artist; whole.artistId = artistId; Store.shared.people = whole } else { Router.shared.open(.artist(artistId, artist, "")) } } label: { Text(artist.isEmpty ? " " : artist).font(.semi(17)).tracking(-0.3).lineLimit(1).contentTransition(.opacity) }.buttonStyle(Press()).padding(.top, 4).disabled(artist.isEmpty)
            }
            if let p = playlist, !p.mine, !p.owner.isEmpty {
                Button { Router.shared.open(.profile(p.ownerId)) } label: { HStack(spacing: 8) { Avatar(url: p.ownerAvatar, name: p.owner, side: 26); Text(p.owner).font(.semi(16)).tracking(-0.3).lineLimit(1) }.contentShape(.rect) }.buttonStyle(Press()).padding(.top, 6)
            }
            HStack(spacing: 6) {
                if let p = playlist, p.mine, let sign = Access.of(p.visibility) { Image(systemName: sign.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.78)).accessibilityLabel(said(sign.name)) }
                Text(about.isEmpty ? " " : about).font(.body(14)).foregroundStyle(.white.opacity(0.78)).contentTransition(.opacity)
            }.padding(.top, 3)
            // somebody else's playlist: what can be done with it is written out, not hidden in a sign
            if let p = playlist, !p.mine, !p.saved {
                Button { keep(p) } label: { Label(tr("Сохранить в медиатеку"), systemImage: "plus").font(.semi(15)).foregroundStyle(.black).padding(.horizontal, 18).frame(height: 40).background(.white, in: .capsule).contentShape(.capsule) }.buttonStyle(Press()).padding(.top, 12).padding(.bottom, 4)
            }
            HStack(spacing: 2) {
                if local { Sign(icon: "plus.circle", name: tr("Добавить файлы")) { picking = true } }
                else {
                    let all = !list.isEmpty && list.allSatisfy { Store.shared.isSaved($0) }
                    let save = { if all { Store.shared.say(tr("Всё уже скачано")) } else { list.forEach { Store.shared.download($0) } } }, icon = all ? "checkmark.circle.fill" : "arrow.down.circle"
                    // the owner is asked which of the two is meant
                    if Store.shared.isOwner {
                        Menu {
                            Button(all ? tr("Уже в приложении") : tr("Слушать без интернета"), systemImage: all ? "checkmark" : "arrow.down.circle", action: save).disabled(all)
                            Button(tr("Сохранить файлами"), systemImage: "square.and.arrow.up") { Store.shared.handOut(shown) }
                        } label: { Image(systemName: icon).font(.system(size: 22, weight: .regular)).foregroundStyle(all ? Store.shared.accent : .white.opacity(0.82)).frame(width: 46, height: 48).contentShape(.rect) }.accessibilityLabel(tr("Скачать всё"))
                    } else { Sign(icon: icon, name: tr("Скачать всё"), on: all, run: save) }
                }
                Sign(icon: "text.badge.plus", name: tr("Добавить в очередь")) { player.enqueue(shown) }
                if let p = playlist {
                    if p.mine { Sign(icon: "square.and.arrow.up", name: tr("Поделиться")) { sharing = true } }
                    else if p.saved { Sign(icon: "checkmark.circle.fill", name: tr("Сохранено"), on: true) { keep(p) } }
                }
                if !ranked, tracks == nil || list.count > 3 {
                    Menu { Picker(tr("Порядок"), selection: $order.animation(.smooth(duration: 0.35))) { ForEach(Order.allCases.filter { $0 != .newest || playlist != nil }, id: \.self) { Text(categories && $0 == .own ? tr("Сначала новые") : said($0.rawValue)).tag($0) } } } label: {
                        Image(systemName: "arrow.up.arrow.down").font(.system(size: 19)).foregroundStyle(order == .own ? .white.opacity(0.82) : Store.shared.accent).frame(width: 46, height: 48).contentShape(.rect)
                    }.accessibilityLabel(tr("Порядок треков"))
                }
                if loving {
                    Menu {
                        Button(tr("Лайкнуть все треки"), systemImage: "heart") { Store.shared.likeAll(list) }
                        if let p = playlist {
                            Button(tr("Поделиться"), systemImage: "square.and.arrow.up") { sharing = true }
                            Button(tr("Заблокировать плейлист"), systemImage:"nosign") { Store.shared.hideList(p.id) }
                            if p.mine || p.canRename {
                                Button(tr("Переименовать"), systemImage: "pencil") { newTitle = p.title; editingTitle = true }
                            }
                            if p.mine {
                                Picker(tr("Кто видит"), selection: Binding(get: { p.visibility }, set: { v in Store.shared.attempt { try await API.shared.call("PATCH", "playlists/\(p.id)", body: ["visibility": v]); changed(); await Store.shared.loadLibrary() } })) {
                                    ForEach(Access.all, id: \.id) { a in Label(said(a.name), systemImage: a.icon).tag(a.id) }
                                }.pickerStyle(.menu)
                            }
                        }
                    } label: { Image(systemName: "ellipsis").font(.system(size: 19, weight: .semibold)).foregroundStyle(.white.opacity(0.82)).frame(width: 42, height: 48).contentShape(.rect) }.accessibilityLabel(tr("Ещё"))
                }
                Spacer(minLength: 0)
                Sign(icon: "shuffle", name: tr("Перемешать")) { player.play(shown.shuffled(), follow: follow) }
                PlayThese(tracks: shown, follow: follow).padding(.leading, 6)
            }.padding(.leading, -11).padding(.top, 6).disabled(list.isEmpty && !local).opacity(list.isEmpty && tracks != nil && !local ? 0 : 1)
        }.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The round button of a list. It alone watches the player: a song that begins does not make the whole page again.
private struct PlayThese: View {
    let tracks: [Track]
    var follow: String?
    private let player = Player.shared
    /// what plays now was started here
    private var here: Bool { !player.isWave && !tracks.isEmpty && player.queue.first?.id == tracks.first?.id && player.queue.count == tracks.count }
    var body: some View { let here = here; PlayRound(on: here && player.playing) { here ? player.toggle() : player.play(tracks, follow: follow) } }
}

/// The name in the bar once the large one has gone up. The page under it is not made again for that.
private struct Named: ViewModifier {
    let name: String
    @State private var passed = false
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 365 } action: { _, v in withAnimation(.easeOut(duration: 0.2)) { passed = v } }
            .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { Text(name).font(.semi(16)).lineLimit(1).opacity(passed ? 1 : 0) } }
    }
}
private extension View { func named(_ name: String) -> some View { modifier(Named(name: name)) } }

struct AlbumView: View {
    let id: String, title: String, cover: String
    @State private var reader = Reader<Album>()
    @State private var run = 0
    var body: some View {
        let a = reader.value, artistId = a?.tracks.first?.artistId ?? ""
        TrackPage(title: title.isEmpty ? a?.title ?? " " : title, cover: cover.isEmpty ? a?.cover ?? "" : cover, artist: a?.artist ?? "", artistId: artistId, note: (a?.year ?? 0) > 0 ? "\(a!.year)" : "", tracks: a?.tracks, bare: true, failed: reader.error, retry: { run += 1 }, loving: true)
            .task(id: run) { await reader.read("album " + id, { guard let a = Album($0) else { throw APIError(message: tr("Альбом не найден")) }; return a }) { try await Engine.shared.call("album", [id]) } }
            .onChange(of: Edits.shared.edition) { reader.again(); run += 1 }
    }
}

enum LocalFiles { static var title: String { tr("С телефона") } }

struct PlaylistView: View {
    let id: String, title: String, cover: String
    @State private var reader = Reader<Playlist>()
    @State private var gone: Set<String> = []
    @State private var run = 0
    var body: some View {
        let p = reader.value
        TrackPage(title: p?.title ?? title, icon: "music.note.list", cover: cover.isEmpty ? p?.cover ?? "" : cover, tracks: p?.tracks.filter { !gone.contains($0.id) }, failed: reader.error, retry: { run += 1 }, remove: p?.mine == true || p?.canAdd == true ? { t in
            Store.shared.attempt { try await API.shared.call("DELETE", "playlists/\(id)/tracks", query: ["id": t.id]); withAnimation(.smooth(duration: 0.3)) { _ = gone.insert(t.id) }; await Store.shared.loadLibrary() }
        } : nil, removable: p?.mine == false ? p?.yours : nil, playlist: p, changed: { reader.again(); run += 1 }, loving: true)
        .task(id: run) { await reader.read("playlist " + id, { guard let p = Playlist($0) else { throw APIError(message: tr("Плейлист не найден")) }; return p }) { try await API.shared.get("playlists/\(id)") }; gone.formIntersection(reader.value?.tracks.map(\.id) ?? []) }
        // a friend puts a song into it while it is open: it is there in a few seconds
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(6))
                if reader.value?.canAdd == true, UIApplication.shared.applicationState == .active { reader.again(); run += 1 }
            }
        }
        .onChange(of: Edits.shared.edition) { reader.again(); run += 1 }
    }
}

struct ArtistView: View {
    let id: String, name: String, cover: String
    @State private var reader = Reader<Artist>()
    @State private var discography: String?
    @State private var full = false
    @State private var run = 0
    /// the owner gives somebody the right to this page
    @State private var granting = false
    @State private var nick = ""
    var body: some View {
        let a = reader.value, face = a?.face.isEmpty == false ? a!.face : cover
        ScrollView {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    Top(url: face, icon: a == nil ? "" : "music.microphone")
                    VStack(spacing: 0) {
                        Color.clear.aspectRatio(1 / (Melted.tall - 0.24), contentMode: .fit).allowsHitTesting(false)
                        words(a).padding(.horizontal, Look.side)
                    }
                }
                ZStack(alignment: .top) {
                    if let a {
                        VStack(spacing: 0) {
                            if !a.own.isEmpty { Heading(tr("От артиста")); if a.own.count > 4 { Columns(tracks: a.own) } else { TrackList(tracks: a.own) } }
                            if !a.tracks.isEmpty { releaseHeading(tr("Популярное"), tr("Все треки"), "tracks"); Columns(tracks: a.tracks, ranked: true) }
                            releases(tr("Альбомы"), tr("Все альбомы"), "albums", a.albums)
                            releases(tr("Синглы"), tr("Все синглы"), "singles", a.singles)
                            if !a.bio.isEmpty {
                                Heading(tr("Об исполнителе"))
                                Text(a.bio).font(.body(15)).lineSpacing(3).foregroundStyle(Look.soft).lineLimit(full ? nil : 5).padding(.horizontal, Look.side).contentShape(.rect).onTapGesture { withAnimation(.smooth(duration: 0.35)) { full.toggle() } }
                            }
                        }.padding(.top, -10).transition(.opacity)
                    } else if let error = reader.error { Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: error) { run += 1 }.transition(.opacity) }
                    // the same heading and the same four rows: only what is in them comes
                    else { VStack(spacing: 0) { Heading(tr("Популярное")); Waiting(rows: 4, ranked: true) }.padding(.top, -10).transition(.opacity) }
                }
            }.padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top).shade(.black, after: 330, cover: face)
        .background { Glow(url: face).ignoresSafeArea() }
        .named(a?.name ?? name)
        .sheet(isPresented: Binding(get: { discography != nil }, set: { if !$0 { discography = nil } })) {
            if let a, let section = discography {
                ArtistDiscography(artist: a, section: section) { album in
                    discography = nil
                    Router.shared.open(.album(album.id, album.title, album.cover))
                }
            }
        }
        .alert(tr("Выдать доступ"), isPresented: $granting) {
            TextField(tr("Ник"), text: $nick).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(tr("Выдать")) { if let a { let n = nick; Store.shared.attempt { try await Access.grant(Star(id: a.id, name: a.name, cover: a.cover), to: n) } } }
            Button(tr("Отмена"), role: .cancel) {}
        } message: { Text(tr("Человек сможет менять страницу артиста \(a?.name ?? name) и его треки.")) }
        .task(id: run) {
            await reader.read("artist " + (id.isEmpty ? name : id), { Artist($0) }) {
                var id = id
                // the profile's favourites come with a name only
                if id.isEmpty {
                    let all = try await Engine.shared.call("search", [name, true])["artists"].list, want = name.lowercased()
                    id = (all.first { ($0["title"].str + $0["name"].str).lowercased() == want } ?? all.first)?["id"].str ?? ""
                }
                if id.isEmpty { throw APIError(message: tr("Исполнитель не нашёлся")) }
                return try await Engine.shared.call("artist", [id])
            }
        }
        .onChange(of: Edits.shared.edition) { reader.again(); run += 1 }
    }
    private func words(_ a: Artist?) -> some View {
        let l = a?.listeners ?? "", all = (a?.own ?? []) + (a?.tracks ?? []), ready = !all.isEmpty, store = Store.shared, loved = a.map { store.isLoved($0.id) } ?? false
        let mine = a.map { x in store.isOwner || store.user?.artists.contains { $0.id == x.id } == true } ?? false
        return VStack(alignment: .leading, spacing: 0) {
            if let a, !a.banner.isEmpty { Avatar(url: a.avatar.isEmpty ? a.cover : a.avatar, name: a.name, side: 76).overlay { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2) }.shadow(color: .black.opacity(0.35), radius: 12, y: 5).padding(.bottom, 10).transition(.opacity) }
            Text(a?.name ?? name).font(.hero(42)).tracking(-1.9).lineLimit(2).minimumScaleFactor(0.5).shadow(color: .black.opacity(0.35), radius: 14).fixedSize(horizontal: false, vertical: true)
            Text(l.isEmpty ? " " : ArtistView.crowd(l)).contentTransition(.opacity).font(.body(15)).tracking(-0.2).foregroundStyle(.white.opacity(0.8)).lineLimit(1).minimumScaleFactor(0.8).padding(.top, 2)
            HStack(spacing: 2) {
                Sign(icon: loved ? "heart.fill" : "heart", name: loved ? tr("Убрать из любимых") : tr("Любимый артист"), on: loved) { if let a { store.toggleStar(Star(id: a.id, name: a.name, cover: a.avatar.isEmpty ? a.cover : a.avatar)) } }
                    .symbolEffect(.bounce.up, value: loved).sensoryFeedback(.impact(weight: .light), trigger: loved)
                Sign(icon: "dot.radiowaves.left.and.right", name: tr("Радио по исполнителю")) { if let t = a?.tracks.first { Player.shared.playRadio(t) } }
                Menu {
                    if let a {
                        Button(tr("Заблокировать исполнителя"),systemImage:"person.slash") { store.hideArtist(a.id,a.name) }
                        Button(tr("Лайкнуть все треки артиста"), systemImage: "heart.text.square") { store.likeAll(of: a.id) }
                        if mine { Button(tr("Управлять"), systemImage: "slider.horizontal.3") { Router.shared.open(.studio(a.id, a.name, a.cover)) } }
                        if store.isOwner { Button(tr("Выдать доступ"), systemImage: "person.badge.key") { nick = ""; granting = true } }
                    }
                } label: { Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white.opacity(0.82)).frame(width: 46, height: 48).contentShape(.rect) }.accessibilityLabel(tr("Ещё"))
                Spacer(minLength: 0)
                Sign(icon: "shuffle", name: tr("Перемешать")) { Player.shared.play(all.shuffled()) }
                PlayRound { Player.shared.play(all) }.padding(.leading, 6)
            }.padding(.leading, -11).padding(.top, 2).disabled(!ready)
        }.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
    }
    /// "106M monthly audience" in the catalog's words
    private static func crowd(_ l: String) -> String {
        let n = l.split(separator: " ").first.map(String.init) ?? l, k = String(n.last ?? " ")
        let unit = ["K": tr("тыс."), "M": tr("млн"), "B": tr("млрд")][k]
        let sum = (unit == nil ? n : String(n.dropLast())).replacingOccurrences(of: ".", with: Lang.shared.locale.decimalSeparator ?? ",")
        return tr("\(unit.map { sum + " " + $0 } ?? sum) слушателей в месяц")
    }
    private func releaseHeading(_ title: String, _ action: String, _ section: String) -> some View {
        Heading(title).overlay(alignment: .trailing) {
            Button { discography = section } label: {
                Text(action).font(.semi(13)).padding(.horizontal, 12).padding(.vertical, 8).chip(false)
            }.buttonStyle(Press()).padding(.trailing, Look.side).padding(.top, 20)
        }
    }
    @ViewBuilder private func releases(_ title: String, _ action: String, _ section: String, _ list: [Album]) -> some View {
        if !list.isEmpty {
            releaseHeading(title, action, section)
            Shelf(items: list) { a in NavigationLink(value: Page.album(a.id, a.title, a.cover)) { Card(title: a.title, note: a.year > 0 ? "\(a.year)" : "", cover: a.cover) }.buttonStyle(Press()) }
        }
    }
}


private struct ArtistDiscography: View {
    let artist: Artist
    let section: String
    let open: (Album) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var songs: [Track]?
    @State private var error = false
    @State private var retry = 0
    var body: some View {
        NavigationStack {
            ScrollView {
                if section == "tracks" {
                    if let songs {
                        if songs.isEmpty { Text(tr("Треки не найдены")).padding() }
                        TrackList(tracks: songs, tap: { index in dismiss(); Player.shared.play(songs, at: index) })
                    } else if error {
                        Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: "") { retry += 1 }
                    } else { ProgressView().padding(30) }
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(section == "albums" ? artist.albums : artist.singles) { album in
                            Button { open(album) } label: {
                                HStack(spacing: 14) {
                                    Cover(url: album.cover, corner: 8).frame(width: 54)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(album.title).font(.semi(16)).lineLimit(2)
                                        if album.year > 0 { Text(String(album.year)).font(.body(13)).foregroundStyle(Look.dim) }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Look.dim)
                                }.padding(10).background(.white.opacity(0.07), in: .rect(cornerRadius: 15)).contentShape(.rect)
                            }.buttonStyle(RowPress())
                        }
                    }.frame(maxWidth: 480).padding(.horizontal, Look.side)
                }
            }
            .frame(maxWidth: .infinity)
            .navigationTitle(section == "tracks" ? tr("Все треки") : section == "albums" ? tr("Все альбомы") : tr("Все синглы"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Готово")) { dismiss() } } }
        }
        .presentationDetents([.fraction(0.82)])
        .presentationCornerRadius(32)
        .presentationDragIndicator(.visible)
        .sheetBack()
        .task(id: retry) {
            guard section == "tracks" else { return }
            error = false
            do {
                let result = try await Engine.shared.call("artistSongs", [artist.id], timeout: 120)
                guard !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.25)) { songs = Track.list(result) }
            } catch { if !Task.isCancelled { self.error = true } }
        }
    }
}
