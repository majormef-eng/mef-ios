import PhotosUI
import SwiftUI

struct ProfileView: View {
    let ref: String
    private let store = Store.shared
    @State private var p: JSON?
    @State private var error: String?
    @State private var editing = false
    @State private var tint: Color?
    var body: some View {
        Group {
            if let p { page(p) }
            else if let error { Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: error) { self.error = nil; Task { await load() } } }
            else { ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity) }
        }
        .task { await load() }
        .refreshable { await load() }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editing, onDismiss: { Task { await load() } }) { if let p { ProfileEditor(user: p["user"]).presentationDetents([.tall]).sheetBack() } }
    }
    /// first what was here last time, then the fresh one in the same place; nothing moves when they are the same
    private func load() async {
        let key = "profile " + ref
        if p == nil, let old = await Recall.read(key), old["user"].exists { p = old }
        do {
            let new = try await API.shared.get("profiles/" + ref)
            if let a = p?.raw as? NSObject, let b = new.raw as? NSObject, a == b { return }
            withAnimation(.easeOut(duration: 0.25)) { p = new }
            Recall.keep(key, new)
        } catch is CancellationError {} catch { if p == nil { self.error = error.localizedDescription } }
    }
    private func page(_ p: JSON) -> some View {
        let u = p["user"], name = u["displayName"].str.isEmpty ? u["username"].str : u["displayName"].str, base = tint ?? Images.shared.known(u["avatar"].str) ?? Look.canvas
        let banner = u["banner"].str
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Avatar(url: u["avatar"].str, name: name, side: 116, hat: true)
                        .background { if !banner.isEmpty { Circle().fill(.white.opacity(0.9)).padding(-2) } }
                        .shadow(color: .black.opacity(0.35), radius: 18, y: 8).padding(.bottom, 14)
                    Text(name).font(NameFont.of(u["nameFont"].str, 32)).tracking(u["nameFont"].str.isEmpty ? -0.8 : 0).lineLimit(2).minimumScaleFactor(0.6)
                    HStack(spacing: 7) {
                        Text("@" + u["username"].str).foregroundStyle(Look.soft)
                        if u["id"].str == Person.projectOwner { Crown(side: 13); Text(tr("Владелец проекта")).foregroundStyle(Crown.gold) }
                    }.font(.body(15))
                    if !u["bio"].str.isEmpty { Text(u["bio"].str).font(.body(15.5)).lineSpacing(2).foregroundStyle(.white.opacity(0.88)).padding(.top, 8) }
                    if !u["telegram"].str.isEmpty, let link = URL(string: "https://t.me/" + u["telegram"].str) { Link(destination: link) { Label("@" + u["telegram"].str, systemImage: "paperplane.fill").font(.medium(15)) }.tint(Look.soft).padding(.top, 6) }
                    HStack(spacing: 10) {
                        if p["isOwner"].bool {
                            Button { editing = true } label: { Text(tr("Изменить")).font(.semi(15)).foregroundStyle(.white).padding(.horizontal, 4) }.soft()
                        } else { friend(p, u["id"].str) }
                    }.padding(.top, 16)
                }.padding(.horizontal, Look.side).padding(.top, banner.isEmpty ? (store.winter ? 162 : 128) : 172).padding(.bottom, 22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .top) {
                        if !banner.isEmpty {
                            Banner(url: banner, height: 230)
                                .overlay { LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .top, endPoint: .center) }
                                .allowsHitTesting(false)
                        }
                    }
                    .background { LinearGradient(colors: [base, base.opacity(0.55), .black], startPoint: .top, endPoint: .bottom).padding(.top, -400) }
                if p["stats"].exists {
                    HStack(alignment: .top, spacing: 0) {
                        stat(tr("\(p["stats"]["monthMs"].int / 3_600_000) ч"), tr("за месяц"))
                        stat("\(p["stats"]["monthTracks"].int)", tr("треков"))
                        stat("\(p["stats"]["likes"].int)", tr("любимых"))
                        stat("\(p["friends"].int)", tr("друзей"))
                    }.padding(.horizontal, Look.side).padding(.top, 6)
                }
                if let t = Track(p["nowPlaying"]) { Heading(tr("Сейчас слушает")); TrackList(tracks: [t]) }
                if !p["canSee"].bool { Notice(icon: "lock", title: p["relation"].str == "friend" ? tr("Статистика скрыта") : tr("Только для друзей"), text: p["relation"].str == "friend" ? tr("Музыку этого профиля видит только владелец.") : tr("Подружитесь, и здесь появится музыка.")) }
                ForEach(Array(p["modules"].list.enumerated()), id: \.offset) { _, m in VStack(spacing: 0) { module(m) } }
            }.padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top).shade(.black, after: 200)
        .task(id: u["avatar"].str) { let url = u["avatar"].str; if !url.isEmpty { let t = await Images.shared.tint(url); if t != tint { withAnimation(.easeOut(duration: 0.35)) { tint = t } } } }
    }
    @ViewBuilder private func module(_ m: JSON) -> some View {
        switch m["type"].str {
        case "profile_song":
            Heading(tr("Любимый трек"))
            TrackList(tracks: Track.list(m["tracks"]))
            if p?["isOwner"].bool == true {
                Button(tr("Открепить")) {
                    store.attempt {
                        _ = try await API.shared.post("me/profile-song", ["track": NSNull()])
                        await load()
                    }
                }.padding(12)
            }
        case "top_tracks": Heading(tr("Топ треков за месяц")); TrackList(tracks: Array(Track.list(m["tracks"]).prefix(8)), ranked: true)
        case "top_artists":
            Heading(tr("Любимые исполнители"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(m["artists"].list.enumerated()), id: \.offset) { _, a in
                        NavigationLink(value: Page.artist(a["id"].str, a["name"].str, a["id"].str.isEmpty ? "" : a["cover"].str)) { Card(title: a["name"].str, note: plural(a["plays"].int, "раз", "раза", "раз"), cover: a["cover"].str, side: 104, round: true) }.buttonStyle(Press())
                    }
                }.padding(.horizontal, Look.side)
            }
        case "recent_tracks": Heading(tr("Недавно")); TrackList(tracks: Array(Track.list(m["tracks"]).prefix(6)))
        case "pinned_playlists":
            Heading(tr("Плейлисты"))
            Shelf(items: m["playlists"].list.compactMap { Playlist($0) }) { l in NavigationLink(value: Page.playlist(l.id, l.title, l.cover)) { Card(title: l.title, note: plural(l.count, "трек", "трека", "треков"), cover: l.cover, side: 150) }.buttonStyle(Press()) }
        default: EmptyView()
        }
    }
    @ViewBuilder private func friend(_ p: JSON, _ id: String) -> some View {
        switch p["relation"].str {
        case "friend": act(tr("В друзьях"), "checkmark") { try await API.shared.call("DELETE", "friends/" + id) }
        case "outgoing": act(tr("Отменить заявку"), "clock") { try await API.shared.call("DELETE", "friends/requests/" + id) }
        case "incoming": act(tr("Принять в друзья"), "person.badge.plus") { try await API.shared.post("friends/requests/\(id)/accept") }
        default: act(tr("Добавить в друзья"), "person.badge.plus") { try await API.shared.post("friends/requests", ["userId": id]) }
        }
    }
    @ViewBuilder private func act(_ title: String, _ icon: String, _ run: @escaping () async throws -> JSON) -> some View {
        let label = Label(title, systemImage: icon).font(.semi(15)).foregroundStyle(.white).padding(.horizontal, 4)
        if title == tr("В друзьях") { Menu { Button(tr("Удалить из друзей"), role: .destructive) { store.attempt { _ = try await run(); await load() } } } label: { label }.soft() }
        else { Button { guard store.user != nil else { store.showAuth = true; return }; store.attempt { _ = try await run(); await load() } } label: { label }.soft() }
    }
    private func stat(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(value).font(.bold(22)).monospacedDigit().foregroundStyle(.white); Text(name).font(.body(13)).foregroundStyle(Look.dim) }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ProfileEditor: View {
    let user: JSON
    private let store = Store.shared
    @State private var name = ""
    @State private var nick = ""
    @State private var bio = ""
    @State private var font = ""
    @State private var telegram = ""
    @State private var history = true
    @State private var avatar = ""
    @State private var photo: PhotosPickerItem?
    @State private var banner = ""
    @State private var bannerPhoto: PhotosPickerItem?
    @State private var busy = false
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        if !banner.isEmpty {
                            Banner(url: banner, height: 140).clipShape(.rect(cornerRadius: 14))
                                .padding(.bottom, -48)
                        }
                        Avatar(url: avatar, name: name.isEmpty ? nick : name, side: 96)
                            .background { if !banner.isEmpty { Circle().fill(.white).padding(-2) } }
                        Text(name.isEmpty ? nick : name).font(NameFont.of(font, 26)).lineLimit(1)
                        HStack(spacing: 10) {
                            PhotosPicker(selection: $photo, matching: .images) { Text(tr("Выбрать фото")).font(.semi(14)) }.soft()
                            if !avatar.isEmpty { Button(tr("Убрать"), role: .destructive) { work { try await API.shared.call("DELETE", "me/avatar"); avatar = ""; await store.refreshUser() } }.font(.semi(14)).soft() }
                        }
                        HStack(spacing: 10) {
                            PhotosPicker(selection: $bannerPhoto, matching: .images) {
                                Label(banner.isEmpty ? tr("Добавить баннер") : tr("Сменить баннер"), systemImage: "photo").font(.semi(14))
                            }.soft()
                            if !banner.isEmpty {
                                Button(role: .destructive) {
                                    work { try await API.shared.call("DELETE", "me/banner"); banner = ""; await store.refreshUser() }
                                } label: { Image(systemName: "trash").font(.semi(14)) }.soft().accessibilityLabel(tr("Убрать баннер"))
                            }
                        }
                    }.frame(maxWidth: .infinity)
                }.rowBack()
                if !error.isEmpty { Text(error).foregroundStyle(Color(hex: 0xFF8A8A)).rowBack() }
                Section(tr("Имя и ник")) {
                    TextField(tr("Как тебя показывать"), text: $name)
                    TextField(tr("Ник"), text: $nick).textInputAutocapitalization(.never).autocorrectionDisabled()
                }.rowBack()
                Section(tr("О себе")) { TextField(tr("Пара слов о себе и своей музыке"), text: $bio, axis: .vertical).lineLimit(2...6) }.rowBack()
                Section(tr("Шрифт имени")) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(NameFont.all, id: \.0) { id, title in
                                Button { font = id } label: {
                                    VStack(spacing: 6) { Text((name.isEmpty ? nick : name).prefix(10)).font(NameFont.of(id, 18)).lineLimit(1).foregroundStyle(Look.text); Text(title).font(.body(12)).foregroundStyle(font == id ? store.accent : Look.dim) }
                                        .frame(width: 112, height: 64).background(.white.opacity(0.08), in: .rect(cornerRadius: 10)).overlay { if font == id { RoundedRectangle(cornerRadius: 10).stroke(.white, lineWidth: 2) } }
                                }.buttonStyle(.plain)
                            }
                        }.padding(2)
                    }
                }.rowBack()
                Section("Telegram") { TextField(tr("Ник в Telegram"), text: $telegram).textInputAutocapitalization(.never).autocorrectionDisabled() }.rowBack()
                Section { Toggle(tr("Помнить, что я слушаю"), isOn: $history) } footer: { Text(tr("Нужно для топов в профиле и подбора волны.")) }.rowBack()
            }
            .disabled(busy)
            .font(.body(16)).scrollContentBackground(.hidden).containerBackground(.clear, for: .navigation).foregroundStyle(Look.text)
            .navigationTitle(tr("Профиль")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Отмена")) { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(tr("Сохранить"), action: save) } }
            }
        }
        .interactiveDismissDisabled(busy)
        .onAppear { name = user["displayName"].str; nick = user["username"].str; bio = user["bio"].str; font = user["nameFont"].str; telegram = user["telegram"].str; avatar = user["avatar"].str; banner = user["banner"].str }
        .task { if let s = try? await API.shared.get("me/settings") { history = s["listeningHistory"].bool } }
        .onChange(of: photo) { send(photo, wide: false); photo = nil }
        .onChange(of: bannerPhoto) { send(bannerPhoto, wide: true); bannerPhoto = nil }
    }
    private func send(_ item: PhotosPickerItem?, wide: Bool) {
        guard let item else { return }
        work {
            guard let d = try await item.loadTransferable(type: Data.self), let full = UIImage(data: d),
                  min(full.size.width, full.size.height) > 0 else { throw APIError(message: tr("Не получилось открыть фото")) }
            let data = full.jpeg(wide ? 1600 : 640, square: !wide)
            let url = try await API.shared.call("PUT", wide ? "me/banner" : "me/avatar", raw: data)["url"].str
            if wide { banner = url } else { avatar = url }
            await store.refreshUser()
        }
    }
    private func work(_ run: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true; error = ""
        Task { defer { busy = false }; do { try await run() } catch { self.error = error.localizedDescription } }
    }
    private func save() {
        work {
            var body: [String: Any] = ["displayName": String(name.trimmingCharacters(in: .whitespaces).prefix(60)), "bio": String(bio.prefix(300)), "nameFont": font, "telegram": telegram, "listeningHistory": history]
            if nick.lowercased() != user["username"].str { body["username"] = nick.lowercased() }
            try await API.shared.call("PATCH", "me", body: body)
            await store.refreshUser()
            store.say(tr("Профиль сохранён"))
            dismiss()
        }
    }
}

struct FriendsView: View {
    @State private var query = ""
    @State private var lists: [(String, [Person])] = []
    @State private var found: [Person]?
    private let store = Store.shared
    var body: some View {
        List {
            if let found {
                if found.isEmpty { Text(tr("Никого не нашлось")).font(.body(15)).foregroundStyle(Look.dim).rowBack() }
                ForEach(found) { row($0) }
            } else {
                ForEach(lists, id: \.0) { title, people in if !people.isEmpty { Section(title) { ForEach(people) { row($0) } } } }
                if lists.allSatisfy({ $0.1.isEmpty }) { Notice(icon: "person.2", title: tr("Пока никого"), text: tr("Найди друга по нику в поиске сверху.")).listRowBackground(Color.clear) }
            }
        }
        .scrollContentBackground(.hidden).navigationTitle(tr("Найти друга")).navigationBarTitleDisplayMode(.inline).safeAreaBar(edge: .top, spacing: 0) { Seeker(text: $query, hint: tr("Ник")) }
        .task(id: query) {
            let q = query.trimmingCharacters(in: CharacterSet(charactersIn: " @"))
            if q.count >= 2 {
                try? await Task.sleep(for: .milliseconds(350))
                if Task.isCancelled { return }
                if let o = try? await API.shared.get("users/search", ["q": q]) { found = o.list.map { Person($0) } }
            } else { found = nil; await load() }
        }
        .refreshable { await load() }
        .task { _ = try? await API.shared.post("notifications/read"); store.unread = 0 }
    }
    private func load() async {
        do {
            let o = try await API.shared.get("friends")
            lists = [(tr("Хотят дружить"), "incoming"), (tr("Друзья"), "friends"), (tr("Отправлено"), "outgoing")].map { ($0.0, o[$0.1].list.map { Person($0) }) }
        } catch is CancellationError {} catch { store.say(error.localizedDescription) }
    }
    private func row(_ p: Person) -> some View {
        HStack(spacing: 12) {
            Avatar(url: p.avatar, name: p.name, side: 46)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) { Text(p.name).font(.semi(16)); if p.owner { Crown(side: 12) } }
                if let t = p.playing { Label("\(t.title), \(t.artist)", systemImage: "waveform").font(.body(13)).foregroundStyle(store.accent) } else { Text("@" + p.username).font(.body(13)).foregroundStyle(Look.dim) }
            }.lineLimit(1)
            Spacer()
            switch p.relation {
            case "incoming":
                act(tr("Принять")) { try await API.shared.post("friends/requests/\(p.id)/accept") }
                Button(tr("Отклонить"), systemImage: "xmark") { store.attempt { try await API.shared.call("DELETE", "friends/requests/\(p.id)"); await load() } }.labelStyle(.iconOnly).soft()
            case "outgoing": act(tr("Отмена")) { try await API.shared.call("DELETE", "friends/requests/\(p.id)") }
            case "none": act(tr("Добавить")) { try await API.shared.post("friends/requests", ["userId": p.id]); store.say(tr("Заявка отправлена")) }
            default: if let t = p.playing { Button(tr("Слушать"), systemImage: "play.fill") { Player.shared.play([t]) }.labelStyle(.iconOnly).soft() }
            }
        }
        .contentShape(.rect).onTapGesture { Router.shared.open(.profile(p.id)) }.rowBack()
    }
    private func act(_ title: String, _ run: @escaping () async throws -> Void) -> some View {
        Button(title) { store.attempt { try await run(); query = ""; found = nil; await load() } }.font(.semi(13)).soft()
    }
}

struct ImportView: View {
    private struct Service: Hashable { let id: String, name: String, hint: String, steps: [String] }
    private let services = [
        Service(id: "yandex", name: tr("Яндекс Музыка"), hint: "https://music.yandex.ru/…", steps: [tr("Открой плейлист или «Мне нравится» и сделай его открытым для всех."), tr("Нажми «Поделиться», скопируй ссылку и вставь ниже."), tr("Не получилось? Скопируй код страницы (на компьютере Ctrl+U) или сам список треков и вставь сюда.")]),
        Service(id: "spotify", name: "Spotify", hint: "https://open.spotify.com/playlist/…", steps: [tr("Собери любимые треки в новый плейлист: на компьютере выдели все и перетащи."), tr("Открой меню плейлиста и сделай его публичным."), tr("Нажми «Поделиться», скопируй ссылку и вставь ниже.")]),
        Service(id: "apple", name: "Apple Music", hint: "https://music.apple.com/…/playlist/…", steps: [tr("Добавь песни в новый плейлист."), tr("Опубликуй плейлист в своём профиле Apple Music."), tr("Нажми «Поделиться», скопируй ссылку и вставь ниже.")]),
        Service(id: "soundcloud", name: "SoundCloud", hint: tr("Ник, плейлист или ссылка"), steps: [tr("Введи ник или название плейлиста и выбери результат."), tr("Или вставь ссылку на открытый плейлист.")]),
        Service(id: "youtube", name: "YouTube", hint: "https://music.youtube.com/playlist?list=…", steps: [tr("Добавь понравившееся в новый плейлист с доступом по ссылке."), tr("Нажми «Поделиться», скопируй ссылку и вставь ниже.")]),
    ]
    @State private var service = 0
    @State private var link = ""
    /// the code of a page or a long list: too much for the field
    @State private var pasted = ""
    @State private var like = true
    @State private var progress: JSON?
    @State private var error = ""
    @State private var done: (moved: Int, total: Int, title: String, missing: [String])?
    @State private var found: [(String, String)] = []
    private let store = Store.shared
    private var direct: Bool {
        if services[service].id == "yandex" { return !pasted.isEmpty || !link.trimmingCharacters(in: .whitespaces).isEmpty }
        // the name of a profile alone: its lists are shown to choose from
        let path = link.contains("soundcloud.com/") ? link.components(separatedBy: "soundcloud.com/").last?.components(separatedBy: "?").first?.split(separator: "/").count ?? 0 : 0
        return link.hasPrefix("http") && (services[service].id != "soundcloud" || path > 1 || link.contains("on.soundcloud.com/"))
    }
    private func take(_ text: String?) {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        if text.count > 300 || text.contains(where: \.isNewline) || text.hasPrefix("<") { pasted = text; link = ""; service = 0 } else { link = text; pasted = "" }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let done { result(done) } else if let progress { running(progress) } else { form }
            }.padding(20)
        }.foregroundStyle(Look.text).navigationTitle(tr("Перенос музыки")).navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder private var form: some View {
        let s = services[service]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(services.indices, id: \.self) { i in
                    Button { service = i; link = ""; pasted = ""; found = [] } label: {
                        Text(services[i].name).font(.medium(14.5)).padding(.horizontal, 15).frame(height: 36).chip(i == service)
                    }.buttonStyle(Press())
                }
            }
        }.scrollClipDisabled()
        ForEach(Array(s.steps.enumerated()), id: \.offset) { i, text in
            HStack(alignment: .top, spacing: 12) {
                Text("\(i + 1)").font(.semi(16)).monospacedDigit().foregroundStyle(Look.dim).frame(width: 16)
                Text(text).font(.body(15)).foregroundStyle(Look.soft)
            }
        }
        HStack {
            TextField(s.hint, text: $link).font(.body(16)).textInputAutocapitalization(.never).autocorrectionDisabled()
            PasteButton(payloadType: String.self) { items in Task { @MainActor in take(items.first) } }.labelStyle(.iconOnly).buttonBorderShape(.capsule)
        }.padding(.leading, 14).padding(6).pane(12)
        if !pasted.isEmpty {
            HStack(spacing: 12) {
                Image(systemName: "doc.text").font(.system(size: 19)).foregroundStyle(store.accent)
                Text(tr("Вставлено знаков: \(pasted.count)")).font(.medium(15.5))
                Spacer(minLength: 0)
                Button { pasted = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 19)).foregroundStyle(Look.dim).frame(width: 40, height: 44).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel(tr("Стереть"))
            }.padding(.leading, 16).padding(.trailing, 6).frame(height: 50).pane(12).transition(.opacity)
        }
        ForEach(found, id: \.1) { name, url in Button { link = url; found = [] } label: { Label(name, systemImage: "cloud.fill").font(.semi(15)).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6) } }
        Toggle(tr("Добавить в «Любимые»"), isOn: $like).font(.semi(16))
        if !error.isEmpty { Text(error).font(.body(15)).foregroundStyle(Color(hex: 0xFF8A8A)) }
        Button(action: run) { Text(tr("Перенести")).font(.semi(17)).foregroundStyle(Look.onAccent).frame(maxWidth: .infinity).padding(.vertical, 8) }.main().disabled(!direct)
            .task(id: link) {
                guard s.id == "soundcloud", !direct, link.count > 1 else { return }
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { return }
                do { found = try await Engine.shared.call("soundCloudCollections", [link]).list.map { ($0["name"].str, $0["url"].str) } } catch { if !Task.isCancelled { self.error = tr("SoundCloud не ответил. Попробуй ссылку на плейлист.") } }
            }
    }
    @ViewBuilder private func running(_ p: JSON) -> some View {
        let total = p["total"].int, now = p["imported"].int, lost = p["skipped"].int
        Text(total == 0 ? tr("Читаю плейлист…") : tr("Ищу треки в каталоге")).font(.hero(22))
        if !p["title"].str.isEmpty { Text(p["title"].str).font(.semi(16)).foregroundStyle(Look.soft) }
        ProgressView(value: Double(now + lost), total: Double(max(1, total)))
        if total > 0 { Text(tr("Найдено \(now) из \(total)") + (lost > 0 ? tr(", не нашлось \(lost)") : "")).font(.body(15)).monospacedDigit().foregroundStyle(Look.dim) }
        if p["phase"].str == "waiting" { Text(tr("YouTube просит подождать. Продолжу сам с того же места.")).font(.medium(15)).foregroundStyle(store.accent).fixedSize(horizontal: false, vertical: true) }
        Text(tr("Не закрывай приложение, пока идёт перенос.")).font(.body(14)).foregroundStyle(Look.dim)
    }
    @ViewBuilder private func result(_ d: (moved: Int, total: Int, title: String, missing: [String])) -> some View {
        Text("\(d.moved)").font(.hero(72)).tracking(-2)
        Text(tr("перенесено из \(d.total). Плейлист «\(d.title)» в медиатеке.")).font(.semi(17))
        if !d.missing.isEmpty { Text(tr("Не нашлись в каталоге")).font(.semi(16)).padding(.top, 8); ForEach(d.missing.prefix(200), id: \.self) { Text($0).font(.body(14)).foregroundStyle(Look.dim) } }
        Button(tr("Перенести ещё")) { done = nil; link = ""; pasted = "" }.soft()
    }
    private func run() {
        error = ""; progress = JSON(nil)
        UIApplication.shared.isIdleTimerDisabled = true
        Engine.shared.onProgress = { progress = $0 }
        Task {
            defer { progress = nil; Engine.shared.onProgress = { _ in }; UIApplication.shared.isIdleTimerDisabled = false }
            do {
                let o = try await Engine.shared.call("importLibrary", [pasted.isEmpty ? link.trimmingCharacters(in: .whitespaces) : pasted], timeout: 1800)
                let tracks = Track.list(o["tracks"]), title = o["title"].str.isEmpty ? tr("Перенесённое") : o["title"].str, total = max(o["result"]["total"].int, tracks.count)
                if tracks.isEmpty { error = tr("В плейлисте не нашлось треков. Проверь, что он открытый."); return }
                try await API.shared.post("me/imports", ["title": title, "source": o["source"].str, "total": total, "tracks": tracks.map(\.body), "like": like])
                done = (tracks.count, total, title, o["missing"].list.map { [$0["title"].str, $0["artist"].str].filter { !$0.isEmpty }.joined(separator: ", ") })
                await store.loadLibrary()
                store.say(tr("Перенос готов. Треков: \(tracks.count)"))
            } catch {
                let m = error.localizedDescription
                self.error = m.contains("Unsupported import host") ? tr("Эту ссылку перенести нельзя. Подойдёт Яндекс Музыка, Spotify, Apple Music, SoundCloud, Deezer или YouTube")
                    : m.contains("No tracks found") ? tr("В плейлисте нет треков. Проверь, что он открытый.") : m.contains("valid absolute URL") ? tr("Это не похоже на ссылку.") : m.range(of: "[а-яё]", options: [.regularExpression, .caseInsensitive]) != nil || Lang.shared.code != "ru" ? m : tr("Не получилось: \(m)")
            }
        }
    }
}
