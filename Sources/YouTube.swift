import SwiftUI

/// The entrance to YouTube, for the tracks it plays only to a grown-up's account. A code is entered on Google's own page;
/// the app never sees the password. The key of the entrance lies in the keychain.
@MainActor @Observable final class YouTube {
    static let shared = YouTube()
    struct Code { var text: String; var link: URL }
    private(set) var on = Keychain.youtube != nil
    private(set) var name = ""
    private(set) var email = ""
    private(set) var busy = false
    var code: Code?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var known = false

    func start() {
        guard !busy, code == nil else { return }
        busy = true
        waiting = Task {
            defer { if !Task.isCancelled { busy = false; code = nil } }
            guard let c = try? await Engine.shared.call("youtubeStart", []), let link = URL(string: c["link"].str), ["www.google.com", "www.youtube.com"].contains(link.host() ?? "") else {
                if !Task.isCancelled { Store.shared.say(tr("Google не ответил. Попробуй ещё раз")) }
                return
            }
            guard !Task.isCancelled else { return }
            busy = false; code = Code(text: c["code"].str, link: link)
            let every = min(max(Double(c["every"].int) / 1000, 2), 30)
            while true {
                try? await Task.sleep(for: .seconds(every))
                if Task.isCancelled { return }
                // without the net, or while Safari is in front, the code still waits
                guard let r = try? await Engine.shared.call("youtubeClaim", []), !Task.isCancelled else { continue }
                switch r["status"].str {
                case "signed_in": Keychain.youtube = r["token"].str; show(r); share(); Store.shared.say(tr("YouTube подключён на всех твоих устройствах")); return
                case "expired": Store.shared.say(tr("Код устарел. Получи новый")); return
                case "denied": Store.shared.say(tr("Google отклонил вход")); return
                default: break
                }
            }
        }
    }
    func cancel() { waiting?.cancel(); waiting = nil; busy = false; code = nil }
    private func show(_ r: JSON) { known = true; on = true; name = r["name"].str; email = r["email"].str }

    /// who is signed in there, asked once
    func look() async {
        guard on, !known else { return }
        known = true
        guard let r = try? await Engine.shared.call("youtubeAccount", []) else { known = false; return }
        if r["signedIn"].bool { show(r) } else { forget(); Store.shared.say(tr("Вход в YouTube больше не действует")) }
    }
    /// The entrance is one for the account of MEF: what was done on another device is done here too.
    func sync() async {
        guard let me = Store.shared.user?.id else { return }
        let owner = UserDefaults.standard.string(forKey: "youtubeOf")
        // somebody else's entrance stays with them
        if let owner, owner != me { forget(); _ = try? await Engine.shared.call("youtubeOut", []) }
        guard let r = try? await API.shared.get("me/youtube") else { return }
        let token = r["token"].str
        if !r["known"].bool { if on { share() }; return }
        UserDefaults.standard.set(me, forKey: "youtubeOf")
        if token.isEmpty { if on { forget(); _ = try? await Engine.shared.call("youtubeOut", []) } }
        else if token != Keychain.youtube {
            Keychain.youtube = token; on = true; known = false
            _ = try? await Engine.shared.call("youtubeSession", [token])
            await look()
        }
    }
    private func share() {
        guard let me = Store.shared.user?.id, let token = Keychain.youtube else { return }
        UserDefaults.standard.set(me, forKey: "youtubeOf")
        Task { _ = try? await API.shared.call("PUT", "me/youtube", body: ["token": token]) }
    }
    func out() {
        forget(); Store.shared.say(tr("YouTube отключён на всех твоих устройствах"))
        if Store.shared.user != nil { Task { _ = try? await API.shared.call("DELETE", "me/youtube") } }
        Task { _ = try? await Engine.shared.call("youtubeOut", []) }
    }
    private func forget() { Keychain.youtube = nil; on = false; known = false; name = ""; email = "" }
    #if targetEnvironment(simulator)
    func picture(_ code: Code?, on: Bool) { self.code = code; self.on = on; known = true; name = on ? "MEF" : ""; email = on ? "mef@example.com" : "" }
    #endif
}

struct YouTubeView: View {
    private let youtube = YouTube.shared
    @Environment(\.openURL) private var open
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let code = youtube.code {
                    Text(tr("Открой страницу Google, войди и введи этот код. Он уже будет скопирован.")).foregroundStyle(Look.soft)
                    Text(code.text).font(.bold(32)).lineLimit(1).minimumScaleFactor(0.6).textSelection(.enabled).frame(maxWidth: .infinity).padding(.vertical, 24).padding(.horizontal, 12).pane()
                    PlayButton(title: tr("Открыть Google"), icon: "arrow.up.right", wide: true) { UIPasteboard.general.string = code.text; open(code.link) }
                    HStack { Text(tr("Жду подтверждения…")).foregroundStyle(Look.dim); Spacer(); Button(tr("Отменить")) { youtube.cancel() }.font(.semi(15)).soft() }
                } else if youtube.on {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(youtube.name.isEmpty ? tr("Подключён") : youtube.name).font(.semi(18))
                        if !youtube.email.isEmpty { Text(youtube.email).font(.body(15)).foregroundStyle(Look.dim) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(16).pane()
                    Text(tr("Треки 18+ теперь играют, если возраст в аккаунте подтверждён.")).foregroundStyle(Look.soft)
                    Button(tr("Отключить")) { youtube.out() }.font(.semi(15)).soft()
                } else {
                    Text(tr("Треки 18+ YouTube включает только взрослому аккаунту. Подключи свой, и они будут играть. Достаточно войти на одном устройстве. Пароль MEF не узнает.")).foregroundStyle(Look.soft)
                    PlayButton(title: youtube.busy ? tr("Подключаю…") : tr("Подключить YouTube"), icon: "play.rectangle.fill", wide: true) { youtube.start() }
                }
            }.padding(.horizontal, Look.side).padding(.top, 12).padding(.bottom, 32).animation(.smooth(duration: 0.3), value: youtube.code?.text).animation(.smooth(duration: 0.3), value: youtube.on)
        }
        .font(.body(16)).foregroundStyle(Look.text).navigationTitle("YouTube").navigationBarTitleDisplayMode(.inline).task { await youtube.look() }
    }
}
