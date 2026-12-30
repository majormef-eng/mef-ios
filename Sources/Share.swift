import SwiftUI

/// Who may see a playlist.
@MainActor enum Access {
    struct Level { let id: String, name: String, icon: String }
    static let all = [Level(id: "private", name: "Только я", icon: "lock.fill"), Level(id: "link", name: "По ссылке", icon: "link"), Level(id: "public", name: "Для всех, есть в поиске", icon: "globe")]
    static func of(_ id: String) -> Level? { all.first { $0.id == id } }
    /// the owner of the project opens the page of an artist for somebody
    static func grant(_ a: Star, to nick: String) async throws {
        try await API.shared.call("PUT", "admin/artists", body: ["artist": a.body, "username": nick.trimmingCharacters(in: .whitespaces)])
        Store.shared.say(tr("Доступ выдан"))
        await Store.shared.refreshUser()
    }
}

/// Three rows to choose from.
private struct Levels: View {
    @Binding var level: String
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Access.all, id: \.id) { a in
                let on = level == a.id
                Button { withAnimation(.smooth(duration: 0.25)) { level = a.id } } label: {
                    HStack(spacing: 14) {
                        Image(systemName: a.icon).font(.system(size: 17)).frame(width: 26).foregroundStyle(on ? Store.shared.accent : .white.opacity(0.7))
                        Text(said(a.name)).font(.body(16.5)).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Store.shared.accent).opacity(on ? 1 : 0)
                    }.padding(.horizontal, 16).frame(height: 50).contentShape(.rect)
                }.buttonStyle(RowPress()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.clipShape(.rect(cornerRadius: 18, style: .continuous)).pane(18)
    }
}

struct NewPlaylist: View {
    @State private var title = ""
    @State private var level = "private"
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss
    private let store = Store.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Новый плейлист")).font(.bold(24)).tracking(-0.6)
            TextField(tr("Название"), text: $title).font(.body(17)).focused($typing).padding(.horizontal, 16).frame(height: 52).pane(14)
            Text(tr("Кто видит")).font(.semi(16)).padding(.top, 4)
            Levels(level: $level)
            let name = title.trimmingCharacters(in: .whitespaces)
            Button {
                dismiss()
                store.attempt { try await API.shared.post("me/playlists", ["title": String(name.prefix(100)), "visibility": level]); await store.loadLibrary() }
            } label: { Text(tr("Создать")).font(.semi(17)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 50).background(.white, in: .capsule).contentShape(.capsule) }.buttonStyle(Press()).disabled(name.isEmpty).opacity(name.isEmpty ? 0.45 : 1).padding(.top, 4)
        }.foregroundStyle(Look.text).padding(.horizontal, 20).padding(.top, 32).frame(maxHeight: .infinity, alignment: .top).onAppear { typing = true }
    }
}

/// A playlist to a friend, straight into the app, or as a link to anybody.
struct ShareSheet: View {
    let id: String, title: String, cover: String
    @State var visibility: String
    let mine: Bool
    var changed: () -> Void = {}
    @State private var friends: [Person]?
    @State private var sent: Set<String> = []
    @State private var asking = false
    @State private var link: URL?
    @State private var query = ""
    @State private var found: [Person] = []
    @State private var adding = false
    private let store = Store.shared
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Cover(url: cover, corner: 9).frame(width: 60)
                    VStack(alignment: .leading, spacing: 2) { Text(tr("Поделиться")).font(.bold(20)).tracking(-0.4); Text(title).font(.body(15)).foregroundStyle(Look.dim).lineLimit(1) }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 14)
                row(tr("Отправить ссылку"), "link") { visibility == "private" ? (asking = true) : give() }
                row(adding ? tr("Скрыть поиск") : tr("Добавить друга"), "person.badge.plus") { withAnimation(.smooth(duration: 0.3)) { adding.toggle(); query = "" } }
                if adding {
                    TextField(tr("Ник"), text: $query).font(.body(16)).textInputAutocapitalization(.never).autocorrectionDisabled().padding(.horizontal, 16).frame(height: 48).pane(14).padding(.horizontal, 20).padding(.vertical, 6)
                    ForEach(found) { p in person(p) { act(p) } }
                }
                Text(tr("Друзья")).font(.semi(16)).foregroundStyle(Look.dim).padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 4)
                if store.user == nil { Text(tr("Войди в аккаунт, чтобы отправить другу.")).font(.body(15)).foregroundStyle(Look.dim).padding(.horizontal, 20).padding(.vertical, 8) }
                else if let friends {
                    if friends.isEmpty { Text(tr("Друзей пока нет. Найди их по нику выше.")).font(.body(15)).foregroundStyle(Look.dim).padding(.horizontal, 20).padding(.vertical, 8) }
                    ForEach(friends) { p in
                        let done = sent.contains(p.id)
                        person(p) {
                            Button { send(p) } label: { Text(done ? tr("Отправлено") : tr("Отправить")).font(.semi(14)).foregroundStyle(done ? .white : .black).padding(.horizontal, 14).frame(height: 34).background(done ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(.white), in: .capsule).contentShape(.capsule) }.buttonStyle(Press()).disabled(done)
                        }
                    }
                } else { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
            }.foregroundStyle(Look.text).padding(.bottom, 24)
        }.scrollBounceBehavior(.basedOnSize)
        .task { await load() }
        .task(id: query) {
            let q = query.trimmingCharacters(in: CharacterSet(charactersIn: " @"))
            guard q.count >= 2 else { found = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            if let o = try? await API.shared.get("users/search", ["q": q]) { found = o.list.map { Person($0) } }
        }
        .alert(tr("Открыть доступ по ссылке?"), isPresented: $asking) {
            Button(tr("Открыть")) { store.attempt { try await API.shared.call("PATCH", "playlists/\(id)", body: ["visibility": "link"]); visibility = "link"; changed(); await store.loadLibrary(); give() } }
            Button(tr("Отмена"), role: .cancel) {}
        } message: { Text(tr("Сейчас плейлист видишь только ты. По ссылке его сможет открыть любой, у кого она есть.")) }
        .sheet(item: $link) { SystemShare(url: $0).presentationDetents([.medium, .large]) }
    }
    private func give() { link = URL(string: "\(API.base)/p/\(id)") }
    private func load() async {
        guard store.user != nil else { return }
        do { friends = try await API.shared.get("friends")["friends"].list.map { Person($0) } } catch is CancellationError {} catch { friends = friends ?? []; store.say(error.localizedDescription) }
    }
    private func send(_ p: Person) {
        withAnimation(.smooth(duration: 0.25)) { _ = sent.insert(p.id) }
        Task {
            do { try await API.shared.post("playlists/\(id)/send", ["userId": p.id]) }
            catch { withAnimation { _ = sent.remove(p.id) }; store.say(error.localizedDescription) }
        }
    }
    @ViewBuilder private func act(_ p: Person) -> some View {
        switch p.relation {
        case "friend": Text(tr("В друзьях")).font(.body(14)).foregroundStyle(Look.dim)
        case "outgoing": Text(tr("Заявка отправлена")).font(.body(14)).foregroundStyle(Look.dim)
        default:
            Button {
                store.attempt {
                    let r = try await API.shared.post("friends/requests", ["userId": p.id])["relation"].str
                    if let i = found.firstIndex(where: { $0.id == p.id }) { found[i].relation = r }
                    if r == "friend" { await load() }
                }
            } label: { Text(p.relation == "incoming" ? tr("Принять") : tr("Добавить")).font(.semi(14)).foregroundStyle(.black).padding(.horizontal, 14).frame(height: 34).background(.white, in: .capsule).contentShape(.capsule) }.buttonStyle(Press())
        }
    }
    private func person<Tail: View>(_ p: Person, @ViewBuilder _ tail: () -> Tail) -> some View {
        HStack(spacing: 12) {
            Avatar(url: p.avatar, name: p.name, side: 44)
            VStack(alignment: .leading, spacing: 1) { Text(p.name).font(.medium(16)); Text("@" + p.username).font(.body(13)).foregroundStyle(Look.dim) }.lineLimit(1)
            Spacer(minLength: 0)
            tail()
        }.padding(.horizontal, 20).frame(height: 60)
    }
    private func row(_ name: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { HStack(spacing: 16) { Image(systemName: icon).font(.system(size: 20)).foregroundStyle(.white.opacity(0.78)).frame(width: 28).contentTransition(.symbolEffect(.replace)); Text(name).font(.body(17)).tracking(-0.2); Spacer() }.padding(.horizontal, 20).frame(height: 52).contentShape(.rect) }.buttonStyle(RowPress())
    }
}
extension URL: @retroactive Identifiable { public var id: String { absoluteString } }
struct SystemShare: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ v: UIActivityViewController, context: Context) {}
}
