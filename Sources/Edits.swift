import PhotosUI
import UniformTypeIdentifiers
import SwiftUI

/// What the server changes in the catalog. The engine puts it into the lists and plays the right song by itself; here only what is
/// kept on the phone follows: the sound of a song that was replaced is thrown away, a saved one is saved anew.
@MainActor @Observable final class Edits {
    static let shared = Edits()
    @ObservationIgnored private var asked = Date.distantPast
    /// goes up when anybody has changed anything: open pages and lists are read anew
    private(set) var edition = 0
    @ObservationIgnored private var tag = ""
    /// While somebody looks at the app the server is asked every few seconds whether something was changed; it answers "as before"
    /// in a few bytes.
    func watch() async {
        while !Task.isCancelled {
            if UIApplication.shared.applicationState == .active, let new = try? await Engine.shared.call("edition", [], timeout: 10).str, !new.isEmpty, new != tag {
                let first = tag.isEmpty
                tag = new
                if !first {
                    edition += 1
                    await look(now: true)
                    await Store.shared.loadLibrary()
                    await Store.shared.loadHome()
                }
                await faces()
            }
            try? await Task.sleep(for: .seconds(5))
        }
    }
    /// what was opened from the search shows the artists as they look now
    private func faces() async {
        let artists = Store.shared.found.filter { $0.kind == .artist }
        guard !artists.isEmpty, let o = try? await API.shared.post("artists/faces", ["artists": artists.map { ["id": $0.id, "name": $0.title] }]) else { return }
        let new = Dictionary(zip(artists.map(\.id), o["faces"].list.map(\.str)).filter { !$0.1.isEmpty }) { a, _ in a }
        let list = Store.shared.found.map { f in var f = f; if f.kind == .artist, let c = new[f.id] { f.cover = c }; return f }
        if list != Store.shared.found { Store.shared.found = list }
    }
    private var known: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: "swaps") as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "swaps") }
    }
    func look(now: Bool = false) async {
        guard now || Date.now.timeIntervalSince(asked) > 600 else { return }
        asked = .now
        guard let o = try? await API.shared.get("edits"), let raw = o["swaps"].raw as? [String: Any] else { return }
        let fresh = raw.mapValues { JSON($0)["at"].raw.flatMap { ($0 as? NSNumber)?.doubleValue } ?? 0 }, before = known
        let changed = Set(fresh.keys).union(before.keys).filter { fresh[$0] != before[$0] }
        guard !changed.isEmpty else { return }
        for id in changed { forget(id) }
        known = fresh
    }
    private func forget(_ id: String) {
        let store = Store.shared
        // what plays right now plays to its end
        if Player.shared.track?.id != id, let f = Store.file(id, in: Player.cache) { try? FileManager.default.removeItem(at: f) }
        try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "waves").appending(path: Store.fileName(id)))
        store.dropText(id)
        if let t = store.downloads.first(where: { $0.id == id }) { store.removeDownload(t); store.download(t) }
    }
    /// after somebody has changed something here
    func changed() async {
        _ = try? await Engine.shared.call("editsAgain", [])
        await look(now: true)
    }
}

/// An artist with a heart, or one whose page this account looks after.
struct Star: Identifiable, Hashable {
    var id: String, name: String, cover: String
    init?(_ o: JSON) {
        id = o["id"].str; name = o["name"].str; cover = o["cover"].exists ? o["cover"].str : o["avatar"].str
        if id.isEmpty { return nil }
    }
    init(id: String, name: String, cover: String) { self.id = id; self.name = name; self.cover = cover }
    var body: [String: Any] { ["id": id, "name": name, "cover": cover] }
}

/// A question before many songs get their heart at once.
struct Many: Identifiable { let id = UUID(); let tracks: [Track] }

extension Store {
    func isLoved(_ id: String) -> Bool { stars.contains { $0.id == id } }
    func toggleStar(_ a: Star) {
        guard user != nil else { showAuth = true; return }
        let add = !isLoved(a.id), before = stars
        withAnimation(.smooth(duration: 0.3)) { stars = add ? [a] + stars : stars.filter { $0.id != a.id } }
        Task {
            do {
                if add { try await API.shared.call("PUT", "me/artist-likes", body: ["artist": a.body]) }
                else { try await API.shared.call("DELETE", "me/artist-likes", query: ["id": a.id]) }
                keepStars()
            } catch { withAnimation { stars = before }; say(error.localizedDescription) }
        }
    }
    /// every song of an artist: the catalog needs a few seconds to read all records
    func likeAll(of artist: String) {
        guard user != nil else { showAuth = true; return }
        say(tr("Собираю все песни…"), keep: true)
        attempt { [self] in
            let list = Track.list(try await Engine.shared.call("artistSongs", [artist], timeout: 120))
            toast = nil
            likeAll(list)
        }
    }
    func likeAll(_ list: [Track]) {
        guard user != nil else { showAuth = true; return }
        var seen = likedIds
        let new = list.filter { !$0.isLocal && seen.insert($0.id).inserted }
        if new.isEmpty { return say(list.isEmpty ? tr("Песни не нашлись") : tr("Все эти треки уже в любимых")) }
        many = Many(tracks: Array(new.prefix(1000)))
    }
    func likeMany(_ list: [Track]) {
        let account = user?.id
        Task {
            do {
                let r = try await API.shared.call("PUT", "me/likes/many", body: ["tracks": list.map(\.body)])
                guard account == user?.id else { return }
                let ids = r["ids"].list.map(\.str)
                var accepted = Set(ids).subtracting(likedIds)
                likes = list.filter { accepted.remove($0.id) != nil } + likes
                if ids.isEmpty { return say(tr("Все эти треки уже в любимых")) }
                say(tr("Добавлено: \(r["added"].int)"), act: (tr("Отменить"), { [self] in
                    let gone = Set(ids)
                    withAnimation(.smooth(duration: 0.3)) { likes.removeAll { gone.contains($0.id) } }
                    attempt { try await API.shared.call("DELETE", "me/likes/many", body: ["ids": ids]) }
                }))
            } catch { say(error.localizedDescription) }
        }
    }
    /// a song that came as a link: it plays, and the player is open
    func open(link code: String) {
        guard code.count == 8 else { return }
        onboarded = true
        attempt {
            guard let t = Track(try await API.shared.get("tracks/link/" + code)) else { throw APIError(message: tr("Эта песня больше недоступна")) }
            Player.shared.play([t])
            Router.shared.player = true
        }
    }
    func share(_ t: Track) {
        attempt { [self] in
            guard let u = URL(string: try await API.shared.post("tracks/link", ["track": t.body])["link"].str) else { throw APIError(message: tr("Ошибка сервера")) }
            shared = u
        }
    }
    /// what the server wants to say once: a song was replaced, a page of an artist was opened
    func tell(_ news: [JSON]) {
        guard !news.isEmpty else { return }
        Task {
            for n in news.prefix(3) {
                say(said(n["key"].str.isEmpty ? n["text"].str : n["key"].str, n["args"].list.map(\.str)))
                try? await Task.sleep(for: .seconds(3.2))
            }
        }
        Task {
            _ = try? await API.shared.post("notifications/read", ["ids": news.map { $0["id"].str }])
            if news.contains(where: { $0["type"].str.hasPrefix("artist_") }) { await refreshUser() }
            if news.contains(where: { $0["type"].str == "swap_done" }) { await Edits.shared.changed() }
        }
    }
}

// ---------- who made a song

/// The people behind one song, when there are several: names at once, their pictures a moment later.
struct PeopleSheet: View {
    let track: Track
    @State private var people: [Star]
    @State private var ready = false
    private let store = Store.shared
    init(track: Track) {
        self.track = track
        _people = State(initialValue: Router.names(track.artist).enumerated().map { Star(id: "\($0.offset)", name: $0.element, cover: "") })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Cover(url: track.cover, corner: 9).frame(width: 56)
                VStack(alignment: .leading, spacing: 2) { Text(tr("Кто записал трек")).font(.bold(20)).tracking(-0.4); Text(track.title).font(.body(15)).foregroundStyle(Look.dim).lineLimit(1) }
                Spacer(minLength: 0)
            }.padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(people) { p in
                        Button { open(p) } label: {
                            HStack(spacing: 14) {
                                Avatar(url: p.cover, name: p.name, side: 52)
                                VStack(alignment: .leading, spacing: 2) { Text(p.name).font(.medium(17)).tracking(-0.2).foregroundStyle(.white); Text(tr("Исполнитель")).font(.body(14)).foregroundStyle(Look.dim) }.lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim)
                            }.padding(.horizontal, 20).frame(height: 70).contentShape(.rect)
                        }.buttonStyle(RowPress())
                    }
                }.padding(.bottom, 24)
            }.scrollBounceBehavior(.basedOnSize)
        }.foregroundStyle(Look.text)
        .task {
            guard !ready, let o = try? await Engine.shared.call("people", [["id": track.id, "title": track.title, "artist": track.artist, "artistId": track.artistId]], timeout: 20) else { return }
            var n = 0
            let found = o.list.compactMap { p -> Star? in
                n += 1
                let name = p["name"].str
                return name.isEmpty ? nil : Star(id: p["id"].str.isEmpty ? "\(n - 1)" : p["id"].str, name: name, cover: p["cover"].str)
            }
            ready = true
            if found.count == 1 { return open(found[0]) }
            if !found.isEmpty { withAnimation(.easeOut(duration: 0.25)) { people = found } }
        }
    }
    private func open(_ p: Star) {
        store.people = nil
        // a number stands where the catalog's own id is not known yet
        let id = p.id.count < 4 ? "" : p.id
        Router.shared.after { $0.open(.artist(id, p.name, p.cover)) }
    }
}

// ---------- «Трек с цензурой»

struct CleanSheet: View {
    let track: Track
    @State private var note = ""
    @State private var busy = false
    private let store = Store.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Cover(url: track.cover, corner: 9).frame(width: 60)
                VStack(alignment: .leading, spacing: 2) { Text(track.title).font(.bold(18)).tracking(-0.4).lineLimit(2); Text(track.artist).font(.body(15)).foregroundStyle(Look.dim).lineLimit(1) }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("Найти версию без цензуры")).font(.bold(22)).tracking(-0.5)
                Text(tr("Сервер поищет её сам. Если не найдёт, заявку посмотрит человек.")).font(.body(15)).foregroundStyle(Look.soft).fixedSize(horizontal: false, vertical: true)
            }
            TextField(tr("Комментарий, если нужен"), text: $note).font(.body(16)).padding(.horizontal, 16).frame(height: 50).pane(14)
            Button { send() } label: {
                ZStack { if busy { ProgressView().tint(.black) } else { Text(tr("Отправить")).font(.semi(17)) } }
                    .foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 50).background(.white, in: .capsule).contentShape(.capsule)
            }.buttonStyle(Press()).disabled(busy)
        }.foregroundStyle(Look.text).padding(.horizontal, 20).padding(.top, 30).frame(maxHeight: .infinity, alignment: .top)
    }
    private func send() {
        busy = true
        Task {
            defer { busy = false }
            // this phone sees SoundCloud, the server does not
            let found = Track.list((try? await Engine.shared.call("clean", [track.body], timeout: 12)) ?? JSON(nil))
            do {
                let r = try await API.shared.post("swaps/requests", ["track": track.body, "note": String(note.prefix(300)), "found": found.map(\.body)])
                store.cleaning = nil
                store.say(said(r["message"].str))
            } catch { store.cleaning = nil; store.say(error.localizedDescription) }
        }
    }
}

// ---------- one song in the hands of its artist or of the owner

extension Store {
    func mayEdit(_ t: Track) -> Bool {
        if t.isLocal { return false }
        if isOwner { return true }
        let first = Router.names(t.artist).first?.lowercased() ?? ""
        return user?.artists.contains { $0.id == t.artistId || $0.name.lowercased() == first } ?? false
    }
}
struct SongSheet: View {
    let track: Track
    @State private var draft = ""
    @State private var confirmingText = false
    @State private var now: JSON?
    @State private var failed: String?
    @State private var busy = false
    @State private var photo: PhotosPickerItem?
    @State private var choosing = false
    @State private var asking = false
    @State private var cover = ""
    private let store = Store.shared
    var body: some View {
        let text = now?["text"].str ?? "", hidden = now?["hidden"].bool ?? false
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 15) {
                    Cover(url: cover.isEmpty ? track.cover : cover, size: 400, corner: 12).frame(width: 84).opacity(hidden ? 0.4 : 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title).font(.bold(20)).tracking(-0.4).lineLimit(2)
                        Text(track.artist).font(.body(15)).foregroundStyle(Look.dim).lineLimit(1)
                        if hidden { Text(tr("Скрыт у всех")).font(.semi(12.5)).padding(.horizontal, 8).frame(height: 21).background(.white.opacity(0.2), in: .capsule).padding(.top, 2) }
                    }
                    Spacer(minLength: 0)
                    if busy { ProgressView() }
                }.padding(.horizontal, 20).padding(.top, 30).padding(.bottom, 16)
                if let failed { Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: failed) { self.failed = nil; Task { await load() } } }
                else if let now {
                    row(tr("Сменить обложку"), "photo") { choosing = true }
                    if now["coverChanged"].bool { row(tr("Вернуть обложку"), "arrow.uturn.backward") { act { cover = try await API.shared.call("DELETE", "songs/cover", query: ["id": track.id])["cover"].str } } }
                    row(tr("Вставить текст"), "doc.on.clipboard") {
                        draft = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        if draft.isEmpty { store.say(tr("Сначала скопируй текст песни")) }
                        else { confirmingText = true }
                    }
                    row(tr("Пересоздать текст"), "text.badge.star", note: ["none": tr("Текста нет"), "ready": tr("Текст есть"), "heard": tr("Записан на слух"), "waiting": tr("Запишется заново, когда песню включат")][text] ?? "") {
                        act { try await API.shared.post("songs/text", ["id": track.id]); store.dropText(track.id); store.say(tr("Текст сохранён. Синхронизация начнётся при воспроизведении.")) }
                    }.disabled(text == "waiting").opacity(text == "waiting" ? 0.5 : 1)
                    if hidden { row(tr("Вернуть трек"), "eye") { act { try await API.shared.call("DELETE", "songs/hide", query: ["id": track.id]) } } }
                    else { row(tr("Удалить у всех"), "trash", red: true) { asking = true } }
                } else { ProgressView().frame(maxWidth: .infinity, minHeight: 180) }
            }.foregroundStyle(Look.text).padding(.bottom, 24)
        }.scrollBounceBehavior(.basedOnSize).disabled(busy)
        .task { await load() }
        .photosPicker(isPresented: $choosing, selection: $photo, matching: .images)
        .onChange(of: photo) {
            guard let item = photo else { return }
            photo = nil
            act {
                guard let d = try await item.loadTransferable(type: Data.self), let full = UIImage(data: d) else { throw APIError(message: tr("Не получилось открыть фото")) }
                cover = try await API.shared.call("PUT", "songs/cover", query: ["id": track.id], raw: full.jpeg(1000, square: true))["url"].str
            }
        }
        .alert(tr("Заменить текст?"), isPresented: $confirmingText) {
            Button(tr("Сохранить")) {
                let body = draft
                act {
                    try await API.shared.post("songs/text", ["id": track.id, "plain": body])
                    store.dropText(track.id)
                    store.say(tr("Текст сохранён. Синхронизация начнётся при воспроизведении."))
                }
            }
            Button(tr("Отмена"), role: .cancel) {}
        } message: { Text(track.title + "\n\n" + String(draft.prefix(180))) }
        .alert(tr("Удалить у всех?"), isPresented: $asking) {
            Button(tr("Удалить у всех"), role: .destructive) { act { try await API.shared.post("songs/hide", ["id": track.id]) } }
            Button(tr("Отмена"), role: .cancel) {}
        } message: { Text(tr("Трек пропадёт у всех: из поиска, альбомов, волны и плейлистов.")) }
    }
    private func load() async {
        do { let o = try await API.shared.post("songs/open", ["track": track.body]); withAnimation(.easeOut(duration: 0.2)) { now = o } }
        catch is CancellationError {} catch { if now == nil { failed = error.localizedDescription } }
    }
    private func act(_ run: @escaping () async throws -> Void) {
        busy = true
        store.attempt {
            defer { busy = false }
            try await run()
            await load()
            await Edits.shared.changed()
            await store.loadLibrary()
        }
    }
    private func row(_ name: String, _ icon: String, note: String = "", red: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.system(size: 20)).foregroundStyle(red ? Color(hex: 0xFF6961) : .white.opacity(0.78)).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) { Text(name).font(.body(17)).tracking(-0.2).foregroundStyle(red ? Color(hex: 0xFF6961) : Look.text); if !note.isEmpty { Text(note).font(.body(13)).foregroundStyle(Look.dim) } }
                Spacer(minLength: 0)
            }.padding(.horizontal, 20).frame(minHeight: note.isEmpty ? 52 : 58).contentShape(.rect)
        }.buttonStyle(RowPress())
    }
}
extension UIImage {
    /// made small enough to send: a square from the middle, or the whole picture
    func jpeg(_ side: CGFloat, square: Bool) -> Data {
        let w = size.width, h = size.height, k = square ? side / min(w, h) : min(1, side / max(w, h))
        let room = square ? CGSize(width: side, height: side) : CGSize(width: (w * k).rounded(), height: (h * k).rounded()), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: room, format: format).jpegData(withCompressionQuality: 0.88) { _ in draw(in: CGRect(x: (room.width - w * k) / 2, y: (room.height - h * k) / 2, width: w * k, height: h * k)) }
    }
}

// ---------- the owner answers

struct RequestsView: View {
    @State private var group = "waiting"
    @State private var data: JSON?
    @State private var failed: String?
    private let store = Store.shared
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker(tr("Группа"), selection: $group) { Text(tr("Ждут")).tag("waiting"); Text(tr("Сам нашёл")).tag("auto"); Text(tr("Готово")).tag("done") }.pickerStyle(.segmented)
                if let data {
                    let items = data["items"].list
                    if items.isEmpty { Notice(icon: "checkmark.circle", title: tr("Здесь пусто"), text: group == "waiting" ? tr("Новых заявок нет.") : tr("Заявок в этой группе нет.")) }
                    LazyVStack(spacing: 14) { ForEach(items, id: \.request) { RequestCard(item: $0) { await load() } } }
                } else if let failed { Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: failed) { self.failed = nil; Task { await load() } } }
                else { ProgressView().controlSize(.large).frame(maxWidth: .infinity, minHeight: 240) }
            }.padding(.horizontal, Look.side).padding(.top, 8).padding(.bottom, 32)
        }
        .under().foregroundStyle(Look.text).navigationTitle(tr("Заявки")).navigationBarTitleDisplayMode(.inline).refreshable { await load() }
        .task(id: group) {
            data = nil; failed = nil
            while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(8)) }
        }
    }
    private func load() async {
        do {
            let new = try await API.shared.get("admin/requests", ["group": group])
            if let a = data?.raw as? NSObject, let b = new.raw as? NSObject, a == b { return }
            withAnimation(.smooth(duration: 0.3)) { data = new }
            store.requests = new["waiting"].int
        } catch is CancellationError {} catch { if data == nil { failed = error.localizedDescription } }
    }
}
private extension JSON { var request: String { self["id"].str } }

private struct RequestCard: View {
    let item: JSON
    let reload: () async -> Void
    @State private var link = ""
    @State private var busy = false
    private let store = Store.shared, player = Player.shared
    @State private var pickingAudio = false
    @State private var selectedAudio: URL?
    @State private var uploadStatus = ""
    private var path: String { "admin/requests/\(item["id"].str)" }
    var body: some View {
        let state = item["state"].str, open = state == "waiting" || state == "searching"
        if let t = Track(item["track"]) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 13) {
                    Button { player.play([t]) } label: { Cover(url: t.cover, corner: 9).frame(width: 60).overlay { Image(systemName: "play.fill").font(.system(size: 18)).shadow(radius: 5) } }.buttonStyle(Press()).accessibilityLabel(tr("Послушать"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.semi(17)).tracking(-0.3).lineLimit(2)
                        Text(t.artist).font(.body(14.5)).foregroundStyle(Look.soft).lineLimit(2)
                        Text(who).font(.body(13)).foregroundStyle(Look.dim).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if state == "searching" { ProgressView() }
                }
                if !item["note"].str.isEmpty { Text(item["note"].str).font(.body(15)).foregroundStyle(Look.soft).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: 8) {
                    small(tr("Скопировать"), "doc.on.doc") { UIPasteboard.general.string = t.artist + " " + t.title; store.say(tr("Скопировано")) }
                    if state == "waiting" { small(tr("Искать ещё раз"), "arrow.clockwise") { act { let found = Track.list((try? await Engine.shared.call("clean", [t.body], timeout: 12)) ?? JSON(nil)); try await API.shared.post(path + "/search", ["found": found.map(\.body)]) } } }
                    if state == "searching" { Text(tr("Ищу…")).font(.body(14)).foregroundStyle(Look.dim) }
                }
                if let now = Track(item["replaced"]) {
                    Text(tr("Теперь играет")).font(.semi(14)).foregroundStyle(Look.dim)
                    song(now, "", put: false)
                    small(tr("Вернуть как было"), "arrow.uturn.backward") { act(changed: true) { try await API.shared.post(path + "/undo") } }
                }
                if open {
                    let list = item["candidates"].list
                    if !list.isEmpty { Text(tr("Похожие версии")).font(.semi(14)).foregroundStyle(Look.dim) }
                    ForEach(Array(list.enumerated()), id: \.offset) { _, c in if let s = Track(c["track"]) { song(s, c["signs"].list.isEmpty ? c["why"].str : c["signs"].list.map { said($0["key"].str, $0["args"].list.map(\.str)) }.joined(separator: ", "), put: true) } }
                    HStack(spacing: 8) {
                        TextField(tr("Ссылка на YouTube"), text: $link).font(.body(16)).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        Button { let l = link; act(changed: true) { try await API.shared.post(path + "/replace", ["link": l]) } } label: { Text(tr("Поставить")).font(.semi(14)).foregroundStyle(.black).padding(.horizontal, 14).frame(height: 34).background(.white, in: .capsule) }.buttonStyle(Press()).disabled(link.isEmpty).opacity(link.isEmpty ? 0.45 : 1)
                    }.padding(.leading, 14).padding(.trailing, 7).frame(height: 48).background(.white.opacity(0.08), in: .rect(cornerRadius: 14))
                    if state == "waiting" {
                        small(tr("Выбрать аудиофайл"), "folder") { pickingAudio = true }
                        if let url = selectedAudio {
                            Text(url.lastPathComponent).font(.body(14)).lineLimit(2)
                            Text(tr("После замены этот файл будет играть у всех.")).font(.body(13)).foregroundStyle(Look.soft)
                            small(tr("Заменить для всех"), "arrow.up.circle") {
                                act(changed:true) {
                                    let access=url.startAccessingSecurityScopedResource()
                                    defer { if access { url.stopAccessingSecurityScopedResource() }; uploadStatus = "" }
                                    guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) <= 95 << 20 else { throw APIError(message: tr("Файл больше 95 МБ")) }
                                    _ = try await API.shared.upload(path + "/upload",query:[:],file:url) { p in
                                        uploadStatus = p < 1 ? tr("Отправляю, \(Int(p*100)) %") : tr("Сервер готовит звук…")
                                    }
                                }
                            }
                            if !uploadStatus.isEmpty { Text(uploadStatus).font(.body(13)) }
                            small(tr("Отменить выбор"), "xmark") { selectedAudio = nil }
                        }
                    }
                    Button { act { try await API.shared.post(path + "/decline") } } label: { Text(tr("Отклонить")).font(.medium(15)).foregroundStyle(Color(hex: 0xFF6961)).padding(.vertical, 6).contentShape(.rect) }.buttonStyle(Press())
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16).pane().disabled(busy).opacity(busy ? 0.6 : 1)
            .fileImporter(isPresented:$pickingAudio,allowedContentTypes:[.audio]) { result in
                if let url = try? result.get() { selectedAudio=url }
            }
        }
    }
    private var who: String {
        let names = item["people"].list.map { "@" + $0["username"].str }, more = item["asked"].int - names.count
        return names.joined(separator: ", ") + (more > 0 ? tr(" и ещё \(more)") : "")
    }
    private func song(_ t: Track, _ why: String, put: Bool) -> some View {
        HStack(spacing: 10) {
            Button { player.play([t]) } label: {
                HStack(spacing: 11) {
                    Cover(url: t.cover).frame(width: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.title).font(.body(15)).lineLimit(1)
                        Text(t.artist).font(.body(13)).foregroundStyle(Look.soft).lineLimit(1)
                        if !why.isEmpty { Text(why).font(.body(12)).foregroundStyle(Look.dim).lineLimit(2) }
                    }
                    Spacer(minLength: 0)
                }.contentShape(.rect)
            }.buttonStyle(Press())
            if put { Button { act(changed: true) { try await API.shared.post(path + "/replace", ["track": t.body]) } } label: { Text(tr("Поставить")).font(.semi(14)).padding(.horizontal, 12).frame(height: 34).background(.white.opacity(0.14), in: .capsule).contentShape(.capsule) }.buttonStyle(Press()) }
        }
    }
    private func small(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Label(title, systemImage: icon).font(.semi(14)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 13).frame(height: 36).background(.white.opacity(0.13), in: .capsule).contentShape(.capsule) }.buttonStyle(Press())
    }
    private func act(changed: Bool = false, _ run: @escaping () async throws -> Void) {
        busy = true
        store.attempt {
            defer { busy = false }
            try await run()
            await reload()
            if changed { await Edits.shared.changed() }
        }
    }
}
