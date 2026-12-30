import SwiftUI

/// Songs that would not play. They go pale in every list instead of an error; the server looks for itself when YouTube gives
/// them out again (server/src/silent.js) and they come back on their own. What is closed only because of its age limit asks
/// for the person's own YouTube.
@MainActor @Observable final class Silence {
    static let shared = Silence()
    private struct Rest: Codable { var age: Bool; /* the server hears it: the fault is here, a short rest is enough */ var until: Date? }
    private var resting: [String: Rest] = [:]
    /// the song that needs one's own YouTube: a window asks for it
    var asks: Track?
    @ObservationIgnored private var asked: Set<String> = []
    private init() {
        resting = UserDefaults.standard.data(forKey: "silent").flatMap { try? JSONDecoder().decode([String: Rest].self, from: $0) } ?? [:]
        Task { while true { await look(); try? await Task.sleep(for: .seconds(300)) } }
    }
    func pale(_ t: Track) -> Bool {
        guard let r = resting[t.id] else { return false }
        return !(r.age && YouTube.shared.on) && !Store.shared.isSaved(t)
    }
    /// it did not play just now
    func add(_ t: Track, _ error: Error, quiet: Bool = false) {
        // without the net nothing plays: that says nothing about the song
        guard !t.isLocal, Economy.shared.online else { return }
        let age = (error as? APIError)?.code == "AGE_RESTRICTED"
        withAnimation(.easeOut(duration: 0.35)) { resting[t.id] = Rest(age: age, until: nil) }
        keep()
        if age, !quiet, !YouTube.shared.on, asked.insert(t.id).inserted { asks = t }
        Task { if let o = try? await API.shared.post("tracks/silent", ["id": t.id, "reason": age ? "age" : "gone"]) { take(t.id, o["state"].str) } }
    }
    /// a pale song was touched: the server is asked at once
    func touch(_ t: Track, _ play: @escaping () -> Void) {
        if resting[t.id]?.age == true { asks = t; return }
        Task {
            guard let o = try? await API.shared.post("tracks/silent", ["id": t.id, "reason": "gone"]) else { return play() }
            if o["state"].str == "plays" { drop([t.id]); play() }
            else { take(t.id, o["state"].str); Store.shared.say(tr("Пока недоступна. Вернётся сама, когда снова заиграет")) }
        }
    }
    func plays(_ t: Track) { if resting[t.id] != nil { drop([t.id]) } }
    private func take(_ id: String, _ state: String) {
        guard resting[id] != nil else { return }
        switch state {
        case "plays": resting[id]?.until = .now + 900
        case "age": if resting[id]?.age == false { withAnimation(.easeOut(duration: 0.35)) { resting[id]?.age = true } }
        default: break
        }
        keep()
    }
    private func look() async {
        drop(resting.filter { ($0.value.until ?? .distantFuture) < .now }.map(\.key))
        let ids = resting.filter { $0.value.until == nil }.map(\.key)
        guard !ids.isEmpty, let o = try? await API.shared.post("tracks/state", ["ids": Array(ids.prefix(200))]) else { return }
        drop(ids.filter { o["states"][$0].str == "plays" })
    }
    private func drop(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        withAnimation(.easeOut(duration: 0.6)) { for i in ids { resting[i] = nil } }
        keep()
    }
    private func keep() { UserDefaults.standard.set(try? JSONEncoder().encode(resting), forKey: "silent") }
}

extension Silence {
    /// what stands under a pale song instead of nothing
    func word(_ t: Track) -> String? { pale(t) ? (closed(t) ? "18+" : tr("Недоступен")) : nil }
    func closed(_ t: Track) -> Bool { resting[t.id]?.age == true }
}

extension View {
    /// a song that rests is seen, but not loud
    func pale(_ t: Track) -> some View { modifier(Pale(track: t)) }
}
private struct Pale: ViewModifier {
    let track: Track
    func body(content: Content) -> some View { content.opacity(Silence.shared.pale(track) ? 0.34 : 1) }
}

/// Instead of an error: what is needed for this song, and the button that does it.
struct NeedsYouTube: View {
    let track: Track
    let close: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            Cover(url: track.cover, size: 400, corner: 16).frame(width: 104)
                .overlay(alignment: .bottomTrailing) { Image(systemName: "lock.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.black).frame(width: 36, height: 36).background(.white, in: .circle).offset(x: 11, y: 11) }.padding(.top, 34)
            Text(tr("Нужен твой YouTube")).font(.bold(24)).tracking(-0.6).padding(.top, 26)
            Text(tr("«\(track.title)» YouTube открывает только взрослым. Подключи свой аккаунт один раз, и такие песни заиграют.")).font(.body(16)).foregroundStyle(Look.soft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            Spacer(minLength: 18)
            PlayButton(title: tr("Подключить YouTube"), icon: "play.rectangle.fill", wide: true) { close(); Router.shared.after { $0.open(.youtube) } }
            Button(action: close) { Text(tr("Позже")).font(.medium(16)).foregroundStyle(Look.soft).frame(maxWidth: .infinity).frame(height: 46).contentShape(.rect) }.buttonStyle(Press())
        }.foregroundStyle(.white).padding(.horizontal, 24).padding(.bottom, 4)
    }
}
