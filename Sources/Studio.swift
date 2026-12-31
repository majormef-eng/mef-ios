import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The page of an artist in the hands of the artist: pictures, words, songs of its own and songs that disappear. The account that
/// looks after it keeps its own profile, the two know nothing of each other.
struct StudioView: View {
    let id: String, name: String
    var face = ""
    @State private var data: JSON?
    @State private var failed: String?
    @State private var bio = ""
    @State private var busy: String?
    @State private var banner: PhotosPickerItem?
    @State private var avatar: PhotosPickerItem?
    @State private var adding: Way?
    @State private var file: URL?
    @State private var picking = false
    @State private var dropping: Track?
    @State private var hiding = false
    private enum Way: String, Identifiable { case search, link; var id: String { rawValue } }
    private let store = Store.shared
    private var path: String { "artists/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)" }
    var body: some View {
        ScrollView {
            if let data { page(data["artist"], Track.list(data["own"]), Track.list(data["hidden"]), data["stats"]) }
            else if let failed { Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: failed) { self.failed = nil; Task { await load() } } }
            else { ProgressView().controlSize(.large).frame(maxWidth: .infinity, minHeight: 320) }
        }
        .background(Look.canvas).foregroundStyle(Look.text).navigationTitle("MEF Music for Artist").navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottom) { if let busy { HStack(spacing: 12) { ProgressView(); Text(busy).font(.semi(15)).monospacedDigit() }.padding(.horizontal, 20).frame(height: 48).floating(.capsule, flat: Look.raised, touch: false).padding(.bottom, 16).transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .animation(.smooth(duration: 0.3), value: busy)
        .task { await load() }
        .refreshable { await load() }
        .onChange(of: banner) { send(banner, "banner", 1600, square: false); banner = nil }
        .onChange(of: avatar) { send(avatar, "avatar", 800, square: true); avatar = nil }
        .sheet(item: $adding) { way in
            Group {
                if way == .search { SongSearch(name: name) { t in adding = nil; work(tr("Добавляю…")) { try await API.shared.post(path + "/tracks", ["track": t.body]) } } }
                else { SongLink { l in adding = nil; work(tr("Добавляю…")) { try await API.shared.post(path + "/tracks", ["link": l]) } }.presentationDetents([.height(250)]) }
            }.presentationDragIndicator(.visible).sheetBack()
        }
        .sheet(item: $file) { f in SongFile(file: f) { title, album, explicit in upload(f, title, album, explicit) }.presentationDetents([.height(400)]).presentationDragIndicator(.visible).sheetBack() }
        .sheet(isPresented: $hiding, onDismiss: { Task { await load() } }) { HideSongs(id: id, path: path).presentationDetents([.tall]).presentationDragIndicator(.visible).sheetBack() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { r in if let u = try? r.get() { file = u } }
        .alert(tr("Удалить трек?"), isPresented: Binding(get: { dropping != nil }, set: { if !$0 { dropping = nil } }), presenting: dropping) { t in
            Button(tr("Удалить"), role: .destructive) { work(tr("Удаляю…")) { try await API.shared.call("DELETE", path + "/tracks", query: ["id": t.id]) } }
            Button(tr("Отмена"), role: .cancel) {}
        } message: { t in Text(t.id.hasPrefix("mef:") ? tr("«\(t.title)» пропадёт у всех, файл удалится навсегда.") : tr("«\(t.title)» уйдёт со страницы артиста. В поиске трек останется.")) }
    }
    private func page(_ a: JSON, _ own: [Track], _ hidden: [Track], _ stats: JSON) -> some View {
        let photo = a["avatar"].str.isEmpty ? a["cover"].str : a["avatar"].str
        return VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 14) {
                Banner(url: a["banner"].str.isEmpty ? a["cover"].str : a["banner"].str).overlay(alignment: .bottomLeading) {
                    HStack(alignment: .bottom, spacing: 14) {
                        Avatar(url: photo, name: a["name"].str, side: 92).overlay { Circle().strokeBorder(.black, lineWidth: 4) }
                        Text(a["name"].str).font(.hero(28)).tracking(-1).lineLimit(1).minimumScaleFactor(0.6).padding(.bottom, 8)
                    }.padding(.leading, Look.side).padding(.trailing, Look.side).offset(y: 34)
                }.padding(.bottom, 34)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        PhotosPicker(selection: $banner, matching: .images) { chip(tr("Сменить баннер"), "photo") }.buttonStyle(Press())
                        PhotosPicker(selection: $avatar, matching: .images) { chip(tr("Сменить фото"), "person.crop.circle") }.buttonStyle(Press())
                        if !a["banner"].str.isEmpty || !a["avatar"].str.isEmpty {
                            Menu {
                                if !a["banner"].str.isEmpty { Button(tr("Убрать баннер")) { work(tr("Убираю…")) { try await API.shared.call("DELETE", path + "/banner") } } }
                                if !a["avatar"].str.isEmpty { Button(tr("Убрать фото")) { work(tr("Убираю…")) { try await API.shared.call("DELETE", path + "/avatar") } } }
                            } label: { chip(tr("Убрать"), "xmark") }
                        }
                    }.padding(.horizontal, Look.side)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                stat(stats["listeners"].int, tr("слушателей за месяц")); stat(stats["plays"].int, tr("прослушиваний")); stat(stats["likes"].int, tr("сердец"))
            }.padding(.horizontal, Look.side)
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Об исполнителе")).font(.bold(20)).tracking(-0.2)
                TextField(tr("Расскажи о себе и своей музыке"), text: $bio, axis: .vertical).font(.body(16)).lineLimit(3...10).padding(14).pane(16)
                if bio != a["bio"].str { Button { let text = String(bio.prefix(2000)); work(tr("Сохраняю…")) { try await API.shared.call("PATCH", path, body: ["bio": text]) } } label: { Text(tr("Сохранить")).font(.semi(15)).foregroundStyle(.black).padding(.horizontal, 18).frame(height: 38).background(.white, in: .capsule).contentShape(.capsule) }.buttonStyle(Press()).transition(.opacity) }
            }.padding(.horizontal, Look.side).animation(.smooth(duration: 0.25), value: bio == a["bio"].str)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(tr("Мои треки")).font(.bold(20)).tracking(-0.2)
                    Spacer()
                    Menu {
                        Button(tr("Из поиска"), systemImage: "magnifyingglass") { adding = .search }
                        Button(tr("По ссылке"), systemImage: "link") { adding = .link }
                        Button(tr("Загрузить файл"), systemImage: "square.and.arrow.up") { picking = true }
                    } label: { chip(tr("Добавить трек"), "plus") }
                }.padding(.horizontal, Look.side)
                if own.isEmpty { Text(tr("Здесь будут треки, которые ты добавишь. Они появятся вверху страницы артиста.")).font(.body(15)).foregroundStyle(Look.dim).padding(.horizontal, Look.side) }
                ForEach(own) { t in
                    song(t) {
                        Menu {
                            Button(tr("Управлять треком"), systemImage: "slider.horizontal.3") { store.editing = t }
                            Button(tr("Удалить"), systemImage: "trash", role: .destructive) { dropping = t }
                        } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white.opacity(0.62)).frame(width: 46, height: 52).contentShape(.rect) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(tr("Скрытые треки")).font(.bold(20)).tracking(-0.2)
                    Spacer()
                    Button { hiding = true } label: { chip(tr("Скрыть трек"), "eye.slash") }.buttonStyle(Press())
                }.padding(.horizontal, Look.side)
                Text(tr("Скрытый трек пропадёт у всех: из поиска, альбомов, волны и плейлистов.")).font(.body(14)).foregroundStyle(Look.dim).padding(.horizontal, Look.side)
                ForEach(hidden) { t in
                    song(t) { if t.id.hasPrefix("mef:") { EmptyView() } else { Button { work(tr("Возвращаю…")) { try await API.shared.call("DELETE", path + "/hide", query: ["id": t.id]) } } label: { Text(tr("Вернуть")).font(.semi(14)).padding(.horizontal, 13).frame(height: 34).background(.white.opacity(0.14), in: .capsule).contentShape(.capsule) }.buttonStyle(Press()).padding(.trailing, Look.side) } }
                }
            }
        }.padding(.bottom, 80)
    }
    private func song<Tail: View>(_ t: Track, @ViewBuilder _ tail: () -> Tail) -> some View {
        HStack(spacing: 0) {
            Button { Player.shared.play([t]) } label: {
                HStack(spacing: 12) {
                    Cover(url: t.cover).frame(width: 48)
                    VStack(alignment: .leading, spacing: 2) { Text(t.title).font(.body(16)); Text(t.artist).font(.body(13.5)).foregroundStyle(Look.soft) }.lineLimit(1)
                    Spacer(minLength: 6)
                }.padding(.leading, Look.side).frame(height: 60).contentShape(.rect)
            }.buttonStyle(RowPress())
            tail()
        }
    }
    private func chip(_ title: String, _ icon: String) -> some View { Label(title, systemImage: icon).font(.semi(14)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 36).background(.white.opacity(0.14), in: .capsule).contentShape(.capsule) }
    private func stat(_ n: Int, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(n, format: .number).font(.bold(24)).monospacedDigit(); Text(name).font(.body(13)).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func load() async {
        do {
            // the owner may change every artist, also one nobody has had before
            if data == nil, store.isOwner { try await API.shared.post("admin/artists/open", ["artist": Star(id: id, name: name, cover: face).body]) }
            let new = try await API.shared.get(path + "/studio")
            if data == nil || bio == data?["artist"]["bio"].str { bio = new["artist"]["bio"].str }
            withAnimation(.smooth(duration: 0.3)) { data = new }
        } catch is CancellationError {} catch { if data == nil { failed = error.localizedDescription } else { store.say(error.localizedDescription) } }
    }
    private func work(_ what: String, _ run: @escaping () async throws -> Void) {
        busy = what
        store.attempt {
            defer { busy = nil }
            try await run()
            await load()
            await Edits.shared.changed()
        }
    }
    private func send(_ item: PhotosPickerItem?, _ what: String, _ side: CGFloat, square: Bool) {
        guard let item else { return }
        work(tr("Отправляю…")) {
            guard let d = try await item.loadTransferable(type: Data.self), let full = UIImage(data: d) else { throw APIError(message: tr("Не получилось открыть фото")) }
            try await API.shared.call("PUT", path + "/" + what, raw: full.jpeg(side, square: square))
        }
    }
    private func upload(_ f: URL, _ title: String, _ album: String, _ explicit: Bool) {
        file = nil
        work(tr("Отправляю…")) {
            let open = f.startAccessingSecurityScopedResource()
            defer { if open { f.stopAccessingSecurityScopedResource() } }
            let size = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size < 95 << 20 else { throw APIError(message: tr("Файл больше 95 МБ")) }
            _ = try await API.shared.upload(path + "/upload", query: ["title": title, "album": album, "explicit": explicit ? "1" : "0"], file: f) { p in busy = p < 1 ? tr("Отправляю, \(Int(p * 100)) %") : tr("Сервер готовит звук…") }
        }
    }
}

/// The wide picture at the top, whatever its shape.
struct Banner: View {
    let url: String
    var height: CGFloat = 210
    @State private var image: UIImage?
    var body: some View {
        Look.surface.frame(height: height).overlay { if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } }.clipped()
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom) }
            .task(id: url) {
                image = Images.shared.best(url)
                let i = await Images.shared.load(url, 900)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) { image = i }
            }
            .accessibilityHidden(true)
    }
}

private struct SongSearch: View {
    let name: String
    let add: (Track) -> Void
    @State private var query = ""
    @State private var found: [Track] = []
    @State private var busy = false
    var body: some View {
        NavigationStack {
            ScrollView {
                if busy, found.isEmpty { Waiting(rows: 6).padding(.top, 8) }
                LazyVStack(spacing: 0) {
                    ForEach(found) { t in
                        Button { add(t) } label: {
                            HStack(spacing: 12) {
                                Cover(url: t.cover).frame(width: 48)
                                VStack(alignment: .leading, spacing: 2) { Text(t.title).font(.body(16)); Text(t.artist).font(.body(13.5)).foregroundStyle(Look.soft) }.lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "plus.circle").font(.system(size: 21)).foregroundStyle(.white.opacity(0.75))
                            }.padding(.horizontal, Look.side).frame(height: 60).contentShape(.rect)
                        }.buttonStyle(RowPress())
                    }
                }
            }.safeAreaBar(edge: .top, spacing: 0) { Seeker(text: $query, hint: tr("Название трека")) }
                .navigationTitle(tr("Добавить трек")).navigationBarTitleDisplayMode(.inline).containerBackground(.clear, for: .navigation)
        }.foregroundStyle(Look.text).onAppear { if query.isEmpty { query = name } }
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else { found = []; return }
            busy = true
            defer { busy = false }
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            if let o = try? await Engine.shared.call("search", [q]), !Task.isCancelled { found = Track.list(o["tracks"]) }
        }
    }
}
private struct SongLink: View {
    let add: (String) -> Void
    @State private var link = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Трек по ссылке")).font(.bold(22)).tracking(-0.5)
            TextField(tr("Ссылка на YouTube"), text: $link).font(.body(16)).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).padding(.horizontal, 16).frame(height: 50).pane(14)
            Button { add(link) } label: { Text(tr("Добавить")).font(.semi(17)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 50).background(.white, in: .capsule).contentShape(.capsule) }.buttonStyle(Press()).disabled(link.isEmpty).opacity(link.isEmpty ? 0.45 : 1)
        }.foregroundStyle(Look.text).padding(.horizontal, 20).padding(.top, 32).frame(maxHeight: .infinity, alignment: .top)
    }
}
private struct SongFile: View {
    let file: URL
    let send: (String, String, Bool) -> Void
    @State private var title: String
    @State private var album = ""
    @State private var explicit = false
    init(file: URL, send: @escaping (String, String, Bool) -> Void) { self.file = file; self.send = send; _title = State(initialValue: file.deletingPathExtension().lastPathComponent) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Новый трек")).font(.bold(22)).tracking(-0.5)
            TextField(tr("Название"), text: $title).font(.body(16)).padding(.horizontal, 16).frame(height: 50).pane(14)
            TextField(tr("Альбом, если есть"), text: $album).font(.body(16)).padding(.horizontal, 16).frame(height: 50).pane(14)
            Toggle(tr("Есть нецензурные слова"), isOn: $explicit).font(.body(16)).switches().padding(.vertical, 4)
            Button { send(title.trimmingCharacters(in: .whitespaces), album, explicit) } label: { Text(tr("Загрузить")).font(.semi(17)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 50).background(.white, in: .capsule).contentShape(.capsule) }.buttonStyle(Press()).disabled(title.isEmpty)
        }.foregroundStyle(Look.text).padding(.horizontal, 20).padding(.top, 32).frame(maxHeight: .infinity, alignment: .top)
    }
}
/// every song of the artist with an eye beside it
private struct HideSongs: View {
    let id: String, path: String
    @State private var all: [Track]?
    @State private var gone: Set<String> = []
    @State private var query = ""
    @State private var failed: String?
    @Environment(\.dismiss) private var dismiss
    private let store = Store.shared
    var body: some View {
        NavigationStack {
            ScrollView {
                if let all {
                    let shown = query.isEmpty ? all : all.filter { $0.title.localizedCaseInsensitiveContains(query) }
                    if shown.isEmpty { Notice(icon: "magnifyingglass", title: tr("Ничего не нашлось"), text: tr("Попробуй написать иначе.")) }
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { t in
                            let off = gone.contains(t.id)
                            Button { toggle(t) } label: {
                                HStack(spacing: 12) {
                                    Cover(url: t.cover).frame(width: 48)
                                    VStack(alignment: .leading, spacing: 2) { Text(t.title).font(.body(16)); Text(t.artist).font(.body(13.5)).foregroundStyle(Look.soft) }.lineLimit(1)
                                    Spacer(minLength: 0)
                                    Image(systemName: off ? "eye.slash" : "eye").font(.system(size: 19)).foregroundStyle(off ? .white : .white.opacity(0.6)).contentTransition(.symbolEffect(.replace)).frame(width: 32)
                                }.opacity(off ? 0.5 : 1).padding(.horizontal, Look.side).frame(height: 60).contentShape(.rect)
                            }.buttonStyle(RowPress()).accessibilityLabel(off ? tr("Вернуть \(t.title)") : tr("Скрыть \(t.title)"))
                        }
                    }
                } else if let failed { Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: failed) { self.failed = nil; Task { await load() } } }
                else { VStack(spacing: 14) { ProgressView().controlSize(.large); Text(tr("Собираю все песни…")).font(.body(15)).foregroundStyle(Look.dim) }.frame(maxWidth: .infinity, minHeight: 300) }
            }.safeAreaBar(edge: .top, spacing: 0) { Seeker(text: $query, hint: tr("Название трека")) }
                .navigationTitle(tr("Скрыть трек")).navigationBarTitleDisplayMode(.inline).containerBackground(.clear, for: .navigation)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Готово")) { dismiss() } } }
        }.foregroundStyle(Look.text).task { await load() }.onDisappear { if !gone.isEmpty { Task { await Edits.shared.changed() } } }
    }
    private func load() async {
        do { let l = Track.list(try await Engine.shared.call("artistSongs", [id], timeout: 120)); withAnimation(.easeOut(duration: 0.25)) { all = l } }
        catch is CancellationError {} catch { failed = error.localizedDescription }
    }
    private func toggle(_ t: Track) {
        let off = gone.contains(t.id)
        withAnimation(.smooth(duration: 0.25)) { if off { gone.remove(t.id) } else { gone.insert(t.id) } }
        Task {
            do {
                if off { try await API.shared.call("DELETE", path + "/hide", query: ["id": t.id]) } else { try await API.shared.post(path + "/hide", ["track": t.body]) }
            } catch { withAnimation { if off { gone.insert(t.id) } else { gone.remove(t.id) } }; store.say(error.localizedDescription) }
        }
    }
}

/// The owner's page: who looks after which artist.
struct AccessView: View {
    @State private var rows: [JSON]?
    @State private var gone: [Track] = []
    @State private var failed: String?
    @State private var taking: (artist: String, name: String, user: String, nick: String)?
    private let store = Store.shared
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(tr("Доступ выдаётся на странице артиста: открой её и выбери «Выдать доступ» в меню.")).font(.body(15)).foregroundStyle(Look.dim)
                if let rows {
                    if rows.isEmpty { Notice(icon: "person.badge.key", title: tr("Доступов пока нет"), text: tr("Здесь появятся артисты и те, кто ведёт их страницы.")) }
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                        let a = r["artist"]
                        VStack(alignment: .leading, spacing: 4) {
                            Button { Router.shared.open(.studio(a["id"].str, a["name"].str, a["cover"].str)) } label: {
                                HStack(spacing: 13) { Avatar(url: a["avatar"].str.isEmpty ? a["cover"].str : a["avatar"].str, name: a["name"].str, side: 52); Text(a["name"].str).font(.bold(19)).tracking(-0.4).lineLimit(1); Spacer(minLength: 0); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim) }.contentShape(.rect)
                            }.buttonStyle(Press()).padding(.bottom, 8)
                            ForEach(r["people"].list.map { Person($0) }) { p in
                                HStack(spacing: 12) {
                                    Avatar(url: p.avatar, name: p.name, side: 36)
                                    VStack(alignment: .leading, spacing: 0) { Text(p.name).font(.medium(15.5)); Text("@" + p.username).font(.body(13)).foregroundStyle(Look.dim) }.lineLimit(1)
                                    Spacer(minLength: 0)
                                    Button { taking = (a["id"].str, a["name"].str, p.id, p.username) } label: { Text(tr("Забрать доступ")).font(.semi(13.5)).foregroundStyle(Color(hex: 0xFF6961)).padding(.vertical, 8).contentShape(.rect) }.buttonStyle(Press())
                                }.frame(minHeight: 48)
                            }
                        }.padding(16).pane()
                    }
                    if !gone.isEmpty {
                        Text(tr("Скрытые треки")).font(.bold(20)).tracking(-0.2).padding(.top, 10)
                        VStack(spacing: 0) {
                            ForEach(gone) { t in
                                HStack(spacing: 12) {
                                    Cover(url: t.cover).frame(width: 46)
                                    VStack(alignment: .leading, spacing: 2) { Text(t.title).font(.body(16)); Text(t.artist).font(.body(13.5)).foregroundStyle(Look.soft) }.lineLimit(1)
                                    Spacer(minLength: 0)
                                    Button { store.attempt { try await API.shared.call("DELETE", "songs/hide", query: ["id": t.id]); await load(); await Edits.shared.changed() } } label: { Text(tr("Вернуть")).font(.semi(14)).padding(.horizontal, 13).frame(height: 34).background(.white.opacity(0.14), in: .capsule).contentShape(.capsule) }.buttonStyle(Press())
                                }.frame(height: 60)
                            }
                        }
                    }
                } else if let failed { Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: failed) { self.failed = nil; Task { await load() } } }
                else { ProgressView().controlSize(.large).frame(maxWidth: .infinity, minHeight: 240) }
            }.padding(.horizontal, Look.side).padding(.top, 8).padding(.bottom, 32)
        }
        .under().foregroundStyle(Look.text).navigationTitle(tr("Артисты и доступ")).navigationBarTitleDisplayMode(.inline).task { await load() }.refreshable { await load() }
        .alert(tr("Забрать доступ?"), isPresented: Binding(get: { taking != nil }, set: { if !$0 { taking = nil } })) {
            Button(tr("Забрать доступ"), role: .destructive) { if let t = taking { store.attempt { try await API.shared.call("DELETE", "admin/artists", query: ["artist": t.artist, "user": t.user]); await load(); await store.refreshUser() } } }
            Button(tr("Отмена"), role: .cancel) {}
        } message: { Text(tr("@\(taking?.nick ?? "") больше не сможет менять страницу \(taking?.name ?? ""). Всё, что уже сделано, останется.")) }
    }
    private func load() async {
        do { let new = try await API.shared.get("admin/artists").list; let off = Track.list((try? await API.shared.get("admin/hidden")) ?? JSON(nil)); withAnimation(.smooth(duration: 0.3)) { rows = new; gone = off } }
        catch is CancellationError {} catch { if rows == nil { failed = error.localizedDescription } }
    }
}
