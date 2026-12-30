import SwiftUI

/// The people: what they hear right now, one room for everybody, and everyone you know here.
struct FriendsHome: View {
    @State private var friends: [Person] = []
    @State private var incoming: [Person] = []
    @State private var outgoing: [Person] = []
    @State private var gifts: [Gift] = []
    /// a playlist a friend has sent
    private struct Gift: Identifiable {
        let id: String, title: String, cover: String, count: Int, from: Person
        init?(_ o: JSON) { id = o["id"].str; title = o["title"].str; cover = o["cover"].str; count = o["count"].int; from = Person(o["from"]); if id.isEmpty { return nil } }
    }
    @State private var loaded = false
    @State private var room = false
    private let store = Store.shared
    private let player = Player.shared
    private var listening: [Person] { friends.filter { $0.playing != nil } }
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if !listening.isEmpty {
                    Heading(tr("Слушают сейчас"))
                    Shelf(items: listening) { p in
                        Button { if let t = p.playing { player.play([t]) } } label: {
                            Pick(cover: p.playing?.cover ?? "", width: 168) {
                                HStack(spacing: 9) {
                                    Avatar(url: p.avatar, name: p.name, side: 32)
                                    VStack(alignment: .leading, spacing: 0) { Text(p.name).font(.semi(14.5)); Text(p.playing?.title ?? "").font(.body(12.5)).foregroundStyle(.white.opacity(0.72)) }.lineLimit(1)
                                }
                            }
                        }.buttonStyle(Press()).accessibilityLabel(tr("Включить то, что слушает \(p.name)"))
                    }
                }
                if !gifts.isEmpty {
                    Heading(tr("Тебе прислали"))
                    Shelf(items: gifts) { g in
                        NavigationLink(value: Page.playlist(g.id, g.title, g.cover)) { Card(title: g.title, note: tr("от \(g.from.name)"), cover: g.cover, side: 148) }.buttonStyle(Press())
                            .contextMenu { Button(tr("Убрать"), systemImage: "xmark", role: .destructive) { withAnimation(.smooth(duration: 0.3)) { gifts.removeAll { $0.id == g.id } }; store.attempt { try await API.shared.call("DELETE", "playlists/\(g.id)/send") } } }
                    }
                }
                together.padding(.horizontal, Look.side).padding(.top, listening.isEmpty && gifts.isEmpty ? 12 : 28)
                if store.user == nil {
                    Notice(icon: "person.2", title: tr("Друзья в MEF"), text: tr("Войди, и здесь будет видно, что слушают друзья."))
                    PlayButton(title: tr("Войти"), icon: "person.fill") { store.showAuth = true }
                } else {
                    if !incoming.isEmpty { Heading(tr("Хотят дружить")); ForEach(incoming) { row($0) } }
                    if !friends.isEmpty { Heading(tr("Все друзья")); ForEach(friends) { row($0) } }
                    if !outgoing.isEmpty { Heading(tr("Отправлено")); ForEach(outgoing) { row($0) } }
                    if loaded, friends.isEmpty, incoming.isEmpty, outgoing.isEmpty { Notice(icon: "person.2", title: tr("Пока никого"), text: tr("Найди друга по нику: нажми плюс сверху.")) }
                    else if !loaded { Waiting(rows: 4).padding(.top, 24) }
                }
            }.padding(.bottom, 28)
        }
        .navigationTitle(tr("Друзья")).toolbarTitleDisplayMode(.inlineLarge)
        .toolbar { if store.user != nil { ToolbarItem(placement: .topBarTrailing) { Button(tr("Найти друга"), systemImage: "plus") { Router.shared.open(.friends) } } } }
        .refreshable { await load() }
        .task(id: store.user?.id) {
            // what friends hear changes while you look
            while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(25)) }
        }
        .onAppear { if store.unread > 0 { store.unread = 0; Task { _ = try? await API.shared.post("notifications/read") } } }
        .sheet(isPresented: $room) { RoomView().presentationDetents([.medium, .tall]).sheetBack() }
    }
    private var together: some View {
        let r = Rooms.shared.room
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(r == nil ? tr("Слушать вместе") : tr("Комната \(r!.code)")).font(.bold(18)).tracking(-0.4)
                Text(r.map { "\($0.status), \(plural($0.count, "слушатель", "слушателя", "слушателей"))" } ?? tr("Одна музыка на всех, секунда в секунду")).font(.body(14)).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { room = true } label: { Text(r == nil ? tr("Начать") : tr("Открыть")).font(.semi(15)).foregroundStyle(.black).padding(.horizontal, 17).frame(height: 38).background(.white, in: .capsule).contentShape(.capsule) }.buttonStyle(Press())
        }.foregroundStyle(.white).padding(18).pane()
    }
    private func load() async {
        #if targetEnvironment(simulator)
        if !Tour.words.friends.isEmpty { friends = Tour.words.friends; loaded = true; return }
        #endif
        guard store.user != nil else { friends = []; incoming = []; outgoing = []; gifts = []; return }
        guard let o = try? await API.shared.get("friends") else { loaded = true; return }
        let new = o["friends"].list.map { Person($0) }
        withAnimation(.smooth(duration: 0.3)) {
            friends = new; incoming = o["incoming"].list.map { Person($0) }; outgoing = o["outgoing"].list.map { Person($0) }; gifts = o["shared"].list.compactMap { Gift($0) }; loaded = true
        }
    }
    private func row(_ p: Person) -> some View {
        HStack(spacing: 12) {
            Button { Router.shared.open(.profile(p.id)) } label: {
                HStack(spacing: 12) {
                    Avatar(url: p.avatar, name: p.name, side: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) { Text(p.name).font(.medium(16)).tracking(-0.15); if p.owner { Crown(side: 12) } }
                        Text(p.playing.map { "\($0.title), \($0.artist)" } ?? "@" + p.username).font(.body(13.5)).foregroundStyle(p.playing == nil ? Look.dim : .white.opacity(0.72))
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }.contentShape(.rect)
            }.buttonStyle(Press())
            switch p.relation {
            case "incoming":
                act(tr("Принять"), main: true) { try await API.shared.post("friends/requests/\(p.id)/accept") }
                Button { store.attempt { try await API.shared.call("DELETE", "friends/requests/\(p.id)"); await load() } } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.dim).frame(width: 36, height: 36).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel(tr("Отклонить"))
            case "outgoing": act(tr("Отменить"), main: false) { try await API.shared.call("DELETE", "friends/requests/\(p.id)") }
            default: Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.28))
            }
        }.foregroundStyle(.white).padding(.horizontal, Look.side).frame(height: 64)
    }
    private func act(_ title: String, main: Bool, _ run: @escaping () async throws -> JSON) -> some View {
        Button { store.attempt { _ = try await run(); await load() } } label: { Text(title).font(.semi(14)).foregroundStyle(main ? .black : .white).padding(.horizontal, 14).frame(height: 34).background(main ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.14)), in: .capsule).contentShape(.capsule) }.buttonStyle(Press())
    }
}
