import PhotosUI
import SwiftUI

struct ProfileView: View {
    let ref: String
    private let store = Store.shared
    @State private var p: JSON?
    @State private var error: String?
    @State private var editing = false
    var body: some View {
        Group {
            if let p { page(p) }
            else if let error { Notice(icon: "wifi.slash", title: "Не загрузилось", text: error) { self.error = nil; Task { await load() } } }
            else { ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task { await load() }
        .refreshable { await load() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if ref == "me" { ToolbarItem(placement: .topBarTrailing) { NavigationLink(value: Page.settings) { Image(systemName: "gearshape.fill") }.accessibilityLabel("Настройки") } } }
        .sheet(isPresented: $editing, onDismiss: { Task { await load() } }) { if let p { ProfileEditor(user: p["user"]) } }
    }
    private func load() async { do { p = try await API.shared.get("profiles/" + ref) } catch is CancellationError {} catch { if p == nil { self.error = error.localizedDescription } } }
    private func page(_ p: JSON) -> some View {
        let u = p["user"], name = u["displayName"].str.isEmpty ? u["username"].str : u["displayName"].str
        return ScrollView {
            VStack(spacing: 8) {
                Avatar(url: u["avatar"].str, name: name, side: 120, hat: true).thump(1.4).padding(.top, 24)
                Text(name).font(NameFont.of(u["nameFont"].str, 28)).multilineTextAlignment(.center).padding(.top, 6)
                Text("@" + u["username"].str).font(.body(15)).foregroundStyle(Look.dim)
                if u["id"].str == Person.projectOwner { HStack(spacing: 6) { Crown(side: 15); Text("Владелец проекта").font(.semi(14)).foregroundStyle(Crown.gold) }.padding(.horizontal, 14).padding(.vertical, 7).background(Crown.gold.opacity(0.12), in: .capsule) }
                if !u["bio"].str.isEmpty { Text(u["bio"].str).font(.body(15)).foregroundStyle(Look.soft).multilineTextAlignment(.center) }
                if !u["telegram"].str.isEmpty, let link = URL(string: "https://t.me/" + u["telegram"].str) { Link(destination: link) { Label("@" + u["telegram"].str, systemImage: "paperplane.fill").font(.semi(14)) }.tint(Color(hex: 0x6CC7F5)) }
                HStack(spacing: 10) {
                    if p["isOwner"].bool {
                        Button { Router.shared.open(.friends) } label: { Label(store.unread > 0 ? "Друзья, новых: \(store.unread)" : "Друзья", systemImage: "person.2.fill").font(.semi(15)).foregroundStyle(Look.onAccent).padding(.horizontal, 8).padding(.vertical, 4) }.buttonStyle(.glassProminent)
                        Button { editing = true } label: { Label("Изменить", systemImage: "pencil").font(.semi(15)).padding(.vertical, 4) }.buttonStyle(.glass)
                    } else { friend(p, u["id"].str) }
                }.padding(.top, 8)
            }.padding(20).frame(maxWidth: .infinity)
            if let t = Track(p["nowPlaying"]) { Heading("Сейчас слушает"); TrackList(tracks: [t]) }
            if p["stats"].exists {
                HStack {
                    stat("\(p["stats"]["monthMs"].int / 3_600_000) ч", "за месяц")
                    stat("\(p["stats"]["monthTracks"].int)", "треков")
                    stat("\(p["stats"]["likes"].int)", "любимых")
                    stat("\(p["friends"].int)", "друзей")
                }.padding(16).background(Look.surface, in: .rect(cornerRadius: 20)).padding(.horizontal, 20).padding(.top, 14)
            }
            if !p["canSee"].bool { Notice(icon: "lock.fill", title: p["relation"].str == "friend" ? "Статистика скрыта" : "Только для друзей", text: p["relation"].str == "friend" ? "Музыку этого профиля видит только владелец." : "Подружитесь, и здесь появится музыка.") }
            ForEach(Array(p["modules"].list.enumerated()), id: \.offset) { _, m in module(m) }
            Color.clear.frame(height: 24)
        }
    }
    @ViewBuilder private func module(_ m: JSON) -> some View {
        switch m["type"].str {
        case "top_tracks": Heading("Топ треков за месяц"); TrackList(tracks: Array(Track.list(m["tracks"]).prefix(8)), ranked: true)
        case "top_artists":
            Heading("Любимые исполнители")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(Array(m["artists"].list.enumerated()), id: \.offset) { _, a in
                        NavigationLink(value: Page.artist(a["id"].str, a["name"].str)) {
                            VStack(spacing: 4) {
                                Cover(url: a["cover"].str, size: 300, corner: 46).frame(width: 92)
                                Text(a["name"].str).font(.semi(14)).foregroundStyle(Look.text)
                                Text(plural(a["plays"].int, "раз", "раза", "раз")).font(.body(12)).foregroundStyle(Look.dim)
                            }.lineLimit(1).frame(width: 96)
                        }.buttonStyle(Press())
                    }
                }.padding(.horizontal, 20)
            }
        case "recent_tracks": Heading("Недавно"); TrackList(tracks: Array(Track.list(m["tracks"]).prefix(6)))
        case "pinned_playlists":
            Heading("Плейлисты")
            Shelf(items: m["playlists"].list.compactMap { Playlist($0) }) { l in NavigationLink(value: Page.playlist(l.id, l.title)) { Card(title: l.title, note: plural(l.count, "трек", "трека", "треков"), cover: l.cover, side: 132) }.buttonStyle(Press()) }
        default: EmptyView()
        }
    }
    @ViewBuilder private func friend(_ p: JSON, _ id: String) -> some View {
        switch p["relation"].str {
        case "friend": act("В друзьях", "checkmark") { try await API.shared.call("DELETE", "friends/" + id) }
        case "outgoing": act("Отменить заявку", "clock") { try await API.shared.call("DELETE", "friends/requests/" + id) }
        case "incoming": act("Принять в друзья", "person.badge.plus") { try await API.shared.post("friends/requests/\(id)/accept") }
        default: act("Добавить в друзья", "person.badge.plus") { try await API.shared.post("friends/requests", ["userId": id]) }
        }
    }
    @ViewBuilder private func act(_ title: String, _ icon: String, _ run: @escaping () async throws -> JSON) -> some View {
        let label = Label(title, systemImage: icon).font(.semi(15)).padding(.horizontal, 6).padding(.vertical, 4)
        if title == "В друзьях" { Menu { Button("Удалить из друзей", role: .destructive) { store.attempt { _ = try await run(); await load() } } } label: { label }.buttonStyle(.glass) }
        else { Button { guard store.user != nil else { store.showAuth = true; return }; store.attempt { _ = try await run(); await load() } } label: { label }.buttonStyle(.glass) }
    }
    private func stat(_ value: String, _ name: String) -> some View {
        VStack(spacing: 2) { Text(value).font(.bold(20)).foregroundStyle(store.accent); Text(name).font(.body(12)).foregroundStyle(Look.dim) }.frame(maxWidth: .infinity)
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
    @State private var busy = false
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Avatar(url: avatar, name: name.isEmpty ? nick : name, side: 96)
                        Text(name.isEmpty ? nick : name).font(NameFont.of(font, 26)).lineLimit(1)
                        HStack(spacing: 10) {
                            PhotosPicker(selection: $photo, matching: .images) { Text("Выбрать фото").font(.semi(14)) }.buttonStyle(.glass)
                            if !avatar.isEmpty { Button("Убрать", role: .destructive) { work { try await API.shared.call("DELETE", "me/avatar"); avatar = ""; await store.refreshUser() } }.font(.semi(14)).buttonStyle(.glass) }
                        }
                    }.frame(maxWidth: .infinity)
                }.listRowBackground(Look.raised)
                Section("Имя и ник") {
                    TextField("Как тебя показывать", text: $name)
                    TextField("Ник", text: $nick).textInputAutocapitalization(.never).autocorrectionDisabled()
                }.listRowBackground(Look.raised)
                Section("О себе") { TextField("Пара слов о себе и своей музыке", text: $bio, axis: .vertical).lineLimit(2...6) }.listRowBackground(Look.raised)
                Section("Шрифт имени") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(NameFont.all, id: \.0) { id, title in
                                Button { font = id } label: {
                                    VStack(spacing: 6) { Text((name.isEmpty ? nick : name).prefix(10)).font(NameFont.of(id, 18)).lineLimit(1).foregroundStyle(Look.text); Text(title).font(.body(12)).foregroundStyle(font == id ? store.accent : Look.dim) }
                                        .frame(width: 112, height: 64).background(Look.surface, in: .rect(cornerRadius: 14)).overlay { if font == id { RoundedRectangle(cornerRadius: 14).stroke(store.accent, lineWidth: 2) } }
                                }.buttonStyle(.plain)
                            }
                        }.padding(2)
                    }
                }.listRowBackground(Look.raised)
                Section("Telegram") { TextField("Ник в Telegram", text: $telegram).textInputAutocapitalization(.never).autocorrectionDisabled() }.listRowBackground(Look.raised)
                Section { Toggle("Помнить, что я слушаю", isOn: $history) } footer: { Text("Нужно для топов в профиле и подбора волны.") }.listRowBackground(Look.raised)
                if !error.isEmpty { Text(error).foregroundStyle(Color(hex: 0xFF8A8A)).listRowBackground(Look.raised) }
            }
            .font(.body(16)).scrollContentBackground(.hidden).background(Look.surface).foregroundStyle(Look.text)
            .navigationTitle("Профиль").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button("Сохранить", action: save) } }
            }
        }
        .onAppear { name = user["displayName"].str; nick = user["username"].str; bio = user["bio"].str; font = user["nameFont"].str; telegram = user["telegram"].str; avatar = user["avatar"].str }
        .task { if let s = try? await API.shared.get("me/settings") { history = s["listeningHistory"].bool } }
        .onChange(of: photo) {
            guard let photo else { return }
            work {
                guard let d = try await photo.loadTransferable(type: Data.self), let full = UIImage(data: d) else { throw APIError(message: "Не получилось открыть фото") }
                // a square from the middle, small enough to send quickly
                let side = min(full.size.width, full.size.height), format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let image = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 640), format: format).jpegData(withCompressionQuality: 0.88) { _ in
                    let k = 640 / side
                    full.draw(in: CGRect(x: (640 - full.size.width * k) / 2, y: (640 - full.size.height * k) / 2, width: full.size.width * k, height: full.size.height * k))
                }
                avatar = try await API.shared.call("PUT", "me/avatar", raw: image)["url"].str
                await store.refreshUser()
            }
        }
    }
    private func work(_ run: @escaping () async throws -> Void) {
        busy = true; error = ""
        Task { defer { busy = false }; do { try await run() } catch { self.error = error.localizedDescription } }
    }
    private func save() {
        work {
            var body: [String: Any] = ["displayName": String(name.trimmingCharacters(in: .whitespaces).prefix(60)), "bio": String(bio.prefix(300)), "nameFont": font, "telegram": telegram, "listeningHistory": history]
            if nick.lowercased() != user["username"].str { body["username"] = nick.lowercased() }
            try await API.shared.call("PATCH", "me", body: body)
            await store.refreshUser()
            store.say("Профиль сохранён")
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
                if found.isEmpty { Text("Никого не нашлось").font(.body(15)).foregroundStyle(Look.dim).listRowBackground(Look.surface) }
                ForEach(found) { row($0) }
            } else {
                ForEach(lists, id: \.0) { title, people in if !people.isEmpty { Section(title) { ForEach(people) { row($0) } } } }
                if lists.allSatisfy({ $0.1.isEmpty }) { Notice(icon: "person.2", title: "Пока никого", text: "Найди друга по нику в поиске сверху.").listRowBackground(Color.clear) }
            }
        }
        .scrollContentBackground(.hidden).navigationTitle("Друзья").searchable(text: $query, prompt: "Ник")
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
            lists = [("Хотят дружить", "incoming"), ("Друзья", "friends"), ("Отправлено", "outgoing")].map { ($0.0, o[$0.1].list.map { Person($0) }) }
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
                act("Принять") { try await API.shared.post("friends/requests/\(p.id)/accept") }
                Button("Отклонить", systemImage: "xmark") { store.attempt { try await API.shared.call("DELETE", "friends/requests/\(p.id)"); await load() } }.labelStyle(.iconOnly).buttonStyle(.glass)
            case "outgoing": act("Отменить") { try await API.shared.call("DELETE", "friends/requests/\(p.id)") }
            case "none": act("Добавить") { try await API.shared.post("friends/requests", ["userId": p.id]); store.say("Заявка отправлена") }
            default: if let t = p.playing { Button("Слушать", systemImage: "play.fill") { Player.shared.play([t]) }.labelStyle(.iconOnly).buttonStyle(.glass) }
            }
        }
        .contentShape(.rect).onTapGesture { Router.shared.open(.profile(p.id)) }.listRowBackground(Look.surface)
    }
    private func act(_ title: String, _ run: @escaping () async throws -> Void) -> some View {
        Button(title) { store.attempt { try await run(); query = ""; found = nil; await load() } }.font(.semi(13)).buttonStyle(.glass)
    }
}

struct ImportView: View {
    private struct Service: Hashable { let id: String, name: String, color: Int, hint: String, steps: [String] }
    private let services = [
        Service(id: "spotify", name: "Spotify", color: 0x1ED760, hint: "https://open.spotify.com/playlist/…", steps: ["Собери любимые треки в новый плейлист: на компьютере выдели все и перетащи.", "Открой меню плейлиста и сделай его публичным.", "Нажми «Поделиться», скопируй ссылку и вставь ниже."]),
        Service(id: "apple", name: "Apple Music", color: 0xFA2D48, hint: "https://music.apple.com/…/playlist/…", steps: ["Добавь песни в новый плейлист.", "Опубликуй плейлист в своём профиле Apple Music.", "Нажми «Поделиться», скопируй ссылку и вставь ниже."]),
        Service(id: "soundcloud", name: "SoundCloud", color: 0xFF5500, hint: "Ник, плейлист или ссылка", steps: ["Введи ник или название плейлиста и выбери результат.", "Или вставь ссылку на открытый плейлист."]),
        Service(id: "youtube", name: "YouTube", color: 0xFF0033, hint: "https://music.youtube.com/playlist?list=…", steps: ["Добавь понравившееся в новый плейлист с доступом по ссылке.", "Нажми «Поделиться», скопируй ссылку и вставь ниже."]),
    ]
    @State private var service = 0
    @State private var link = ""
    @State private var like = true
    @State private var progress: JSON?
    @State private var error = ""
    @State private var done: (moved: Int, total: Int, title: String, missing: [String])?
    @State private var found: [(String, String)] = []
    private let store = Store.shared
    private var direct: Bool { link.hasPrefix("http") && (services[service].id != "soundcloud" || link.contains("/sets/") || link.contains("/likes") || link.contains("on.soundcloud.com/")) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let done { result(done) } else if let progress { running(progress) } else { form }
            }.padding(20)
        }.foregroundStyle(Look.text).navigationTitle("Перенос музыки").navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder private var form: some View {
        let s = services[service]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(services.indices, id: \.self) { i in
                    Button { service = i; link = ""; found = [] } label: {
                        Text(services[i].name).font(.semi(14)).padding(.horizontal, 15).padding(.vertical, 10).background(i == service ? Color(hex: services[i].color).opacity(0.28) : Look.raised, in: .capsule)
                    }.buttonStyle(Press())
                }
            }
        }.scrollClipDisabled()
        ForEach(Array(s.steps.enumerated()), id: \.offset) { i, text in
            HStack(alignment: .top, spacing: 12) {
                Text("\(i + 1)").font(.semi(13)).foregroundStyle(Color(hex: s.color)).frame(width: 26, height: 26).background(Color(hex: s.color).opacity(0.2), in: .circle)
                Text(text).font(.body(15)).foregroundStyle(Look.soft).padding(.top, 3)
            }
        }
        HStack {
            TextField(s.hint, text: $link).font(.body(16)).textInputAutocapitalization(.never).autocorrectionDisabled()
            PasteButton(payloadType: String.self) { items in Task { @MainActor in link = items.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? link } }.labelStyle(.iconOnly).buttonBorderShape(.capsule)
        }.padding(12).background(Look.raised, in: .rect(cornerRadius: 16))
        ForEach(found, id: \.1) { name, url in Button { link = url; found = [] } label: { Label(name, systemImage: "cloud.fill").font(.semi(15)).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6) } }
        Toggle("Добавить в «Любимые»", isOn: $like).font(.semi(16))
        if !error.isEmpty { Text(error).font(.body(15)).foregroundStyle(Color(hex: 0xFF8A8A)) }
        Button(action: run) { Text("Перенести").font(.semi(17)).foregroundStyle(Look.onAccent).frame(maxWidth: .infinity).padding(.vertical, 8) }.buttonStyle(.glassProminent).disabled(!direct)
            .task(id: link) {
                guard s.id == "soundcloud", !direct, link.count > 1 else { return }
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { return }
                do { found = try await Engine.shared.call("soundCloudCollections", [link]).list.map { ($0["name"].str, $0["url"].str) } } catch { if !Task.isCancelled { self.error = "SoundCloud не ответил. Попробуй ссылку на плейлист." } }
            }
    }
    @ViewBuilder private func running(_ p: JSON) -> some View {
        let total = p["total"].int, now = p["imported"].int, lost = p["skipped"].int
        Text(total == 0 ? "Читаю плейлист…" : "Ищу треки в каталоге").font(.hero(22))
        if !p["title"].str.isEmpty { Text(p["title"].str).font(.semi(16)).foregroundStyle(Look.soft) }
        ProgressView(value: Double(now + lost), total: Double(max(1, total)))
        if total > 0 { Text("Найдено \(now) из \(total)" + (lost > 0 ? ", не нашлось \(lost)" : "")).font(.body(15)).monospacedDigit().foregroundStyle(Look.dim) }
        Text("Не закрывай приложение, пока идёт перенос.").font(.body(14)).foregroundStyle(Look.dim)
    }
    @ViewBuilder private func result(_ d: (moved: Int, total: Int, title: String, missing: [String])) -> some View {
        Text("\(d.moved)").font(.hero(64)).foregroundStyle(store.accent)
        Text("перенесено из \(d.total). Плейлист «\(d.title)» в медиатеке.").font(.semi(17))
        if !d.missing.isEmpty { Text("Не нашлись в каталоге").font(.semi(16)).padding(.top, 8); ForEach(d.missing.prefix(200), id: \.self) { Text($0).font(.body(14)).foregroundStyle(Look.dim) } }
        Button("Перенести ещё") { done = nil; link = "" }.buttonStyle(.glass)
    }
    private func run() {
        error = ""; progress = JSON(nil)
        UIApplication.shared.isIdleTimerDisabled = true
        Engine.shared.onProgress = { progress = $0 }
        Task {
            defer { progress = nil; Engine.shared.onProgress = { _ in }; UIApplication.shared.isIdleTimerDisabled = false }
            do {
                let o = try await Engine.shared.call("importLibrary", [link.trimmingCharacters(in: .whitespaces)], timeout: 1800)
                let tracks = Track.list(o["tracks"]), title = o["title"].str.isEmpty ? "Перенесённое" : o["title"].str, total = max(o["result"]["total"].int, tracks.count)
                if tracks.isEmpty { error = "В плейлисте не нашлось треков. Проверь, что он открытый."; return }
                try await API.shared.post("me/imports", ["title": title, "source": o["source"].str, "total": total, "tracks": tracks.map(\.body), "like": like])
                done = (tracks.count, total, title, o["missing"].list.map { [$0["title"].str, $0["artist"].str].filter { !$0.isEmpty }.joined(separator: ", ") })
                await store.loadLibrary()
            } catch {
                let m = error.localizedDescription
                self.error = m.contains("Unsupported import host") ? "Эту ссылку перенести нельзя: нужна ссылка Spotify, Apple Music, SoundCloud, Deezer или YouTube."
                    : m.contains("No tracks found") ? "В плейлисте нет треков. Проверь, что он открытый." : m.contains("valid absolute URL") ? "Это не похоже на ссылку." : "Не получилось: \(m)"
            }
        }
    }
}
