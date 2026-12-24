import SwiftUI

/// Listening together: up to 100 phones and computers hear one track at the same moment.
/// The same protocol as on Android (ListeningRooms.kt), the server starts everyone at once.
@MainActor @Observable final class Rooms {
    static let shared = Rooms()
    struct Room: Equatable {
        var code: String, host: Bool, count: Int
        var volume = 100, status = "Подключение…", running = false, held = false
    }
    private(set) var room: Room?
    private(set) var error = ""
    private(set) var busy = false
    @ObservationIgnored private let api = API.shared
    @ObservationIgnored private var player: Player { .shared }
    @ObservationIgnored private var session: Task<Void, Never>?
    @ObservationIgnored private var sender: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var token = ""
    @ObservationIgnored private var generation = -1
    @ObservationIgnored private var sequence = 0
    @ObservationIgnored private var accepted = 0
    @ObservationIgnored private var desired = false
    @ObservationIgnored private var pending: [String: Any]?
    @ObservationIgnored private var target = 0.0
    @ObservationIgnored private var startAt = 0.0
    @ObservationIgnored private var pass = Pass()

    var guest: Bool { room.map { !$0.host } ?? false }
    private var clockNow: Double { ProcessInfo.processInfo.systemUptime }
    private func credentials() -> [String: Any] { ["code": room?.code ?? "", "token": token] }

    func enter(_ code: String? = nil) {
        guard !busy, room == nil else { return }
        busy = true
        error = ""
        session = Task {
            do {
                let r = try await api.post("rooms/" + (code == nil ? "create" : "join"), code.map { ["code": $0] } ?? [:])
                try Task.checkCancellation()
                token = r["token"].str
                generation = -1; sequence = 0; accepted = 0
                room = Room(code: r["code"].str, host: code == nil, count: r["count"].int)
                busy = false
                if code == nil { publish(player.playing) } else { player.roomPause() }
                try await sync()
            } catch is CancellationError {} catch {
                self.error = error.localizedDescription
                if room != nil { Store.shared.say("Комната закрыта") }
                leave()
            }
            busy = false
        }
    }
    func leave() {
        let body = credentials(), was = room
        room = nil
        session?.cancel(); sender?.cancel(); timer?.cancel()
        sender = nil; pending = nil
        busy = false; desired = false; startAt = 0
        pass.end()
        guard let was else { return }
        player.volume = 1
        if !was.host { player.roomPause() }
        Task { _ = try? await api.post("rooms/leave", body) }
    }

    /// play / pause from any button, the lock screen included
    func toggle() {
        guard var r = room else { return }
        if r.host { player.track == nil ? player.playWave() : publish(!desired); return }
        guard r.running else { Store.shared.say("Воспроизведение запускает ведущий"); return }
        r.held.toggle()
        room = r
        if r.held { player.roomPause() } else { align() }
    }
    func interrupted() { guard let r = room else { return }; if r.host { publish(false) } else { leave() } }
    func volume(_ v: Int) {
        guard room?.host == true else { return }
        room?.volume = v
        player.volume = Float(v) / 100
        send(volumeOnly: sequence == accepted)
    }
    /// the host's new track, seek or pause: everyone stops, gets ready and starts together
    func publish(_ play: Bool, at: Double? = nil) {
        guard room?.host == true else { return }
        timer?.cancel()
        startAt = 0
        desired = play && player.track?.isLocal == false
        target = max(0, at ?? player.time)
        player.roomHold(desired)
        room?.running = desired
        room?.status = desired ? "Подготовка…" : "Пауза"
        send(volumeOnly: false)
    }
    private func send(volumeOnly: Bool) {
        sequence += 1
        let track = player.track.flatMap { $0.isLocal ? nil : $0.body }
        pending = credentials().merging(["sequence": sequence, "volumeOnly": volumeOnly, "ready": player.ready, "track": track ?? NSNull(),
            "position": Int(target * 1000), "playing": desired, "volume": room?.volume ?? 100]) { $1 }
        guard sender == nil else { return }
        sender = Task {
            var attempts = 0
            while let body = pending, !Task.isCancelled {
                pending = nil
                do {
                    let r = try await api.post("rooms/publish", body)
                    if Task.isCancelled { return }
                    accepted = body["sequence"] as? Int ?? 0
                    generation = r["generation"].int
                    attempts = 0
                } catch {
                    if Task.isCancelled { return }
                    attempts += 1
                    if attempts >= 3 { self.error = error.localizedDescription; Store.shared.say("Комната закрыта: \(error.localizedDescription)"); leave(); return }
                    if pending == nil { pending = body }
                    try? await Task.sleep(for: .milliseconds(600))
                }
            }
            sender = nil
        }
    }

    private func sync() async throws {
        var version = -1, latency = 0.0, failures = 0
        while true {
            try Task.checkCancellation()
            // silence between tracks must not put the app to sleep behind a locked screen
            pass.renew()
            let sent = clockNow, reply: JSON
            do {
                reply = try await api.post("rooms/sync", credentials().merging(["version": version, "generation": generation,
                    "ready": player.ready, "latency": Int(latency * 1000)]) { $1 })
            } catch let e as APIError {
                failures += 1
                if e.status == 404 || failures >= 6 { throw e }
                room?.status = "Восстанавливаем связь…"
                try await Task.sleep(for: .seconds(1))
                continue
            }
            try Task.checkCancellation()
            guard var r = room else { return }
            failures = 0
            let received = clockNow
            let sample = min(3, max(0, received - sent - Double(reply["waited"].int) / 1000))
            latency = latency == 0 ? sample : (latency * 3 + sample) / 4
            let revision = reply["generation"].int
            if r.host, sequence != accepted || revision < generation {
                version = -1
                try await Task.sleep(for: .milliseconds(30))
                continue
            }
            version = reply["version"].int
            let changed = revision != generation
            generation = revision
            let track = Track(reply["track"]), waiting = reply["waiting"].bool, playing = reply["playing"].bool
            let at = Double(reply["position"].int) / 1000, startIn = Double(reply["startIn"].int) / 1000
            r.count = reply["count"].int
            r.volume = reply["volume"].int
            r.running = waiting || playing
            r.status = track == nil ? "Выбери трек из каталога" : waiting ? "Готовы \(reply["ready"].int) из \(r.count)"
                : startIn > 0 ? "Общий старт…" : playing ? "Играет" : "Пауза"
            room = r
            player.volume = Float(r.volume) / 100
            if !r.host, let track, player.track?.id != track.id {
                startAt = 0
                timer?.cancel()
                player.roomLoad(track, at: at, play: r.running && !r.held)
            }
            if playing {
                target = at
                startAt = received + startIn - latency / 2
                timer?.cancel()
                timer = Task {
                    let wait = startAt - clockNow
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                    if !Task.isCancelled { align() }
                }
            } else {
                startAt = 0
                timer?.cancel()
                player.roomHold(waiting && !r.held)
                if !r.host, track != nil, changed || abs(player.time - at) > 0.2 { player.roomSeek(at) }
            }
        }
    }
    /// puts this phone on the common clock
    func align() {
        guard let r = room, !r.held, startAt > 0, player.ready else { return }
        let elapsed = clockNow - startAt, expected = target + elapsed
        guard elapsed >= 0, player.duration <= 0 || expected < player.duration else { return }
        if abs(player.time - expected) > 0.22 { player.roomSeek(expected) }
        player.roomStart()
    }
}

/// A little more time from iOS while no sound is playing.
@MainActor final class Pass {
    private var id = UIBackgroundTaskIdentifier.invalid
    func renew() { end(); id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() } }
    func end() { if id != .invalid { UIApplication.shared.endBackgroundTask(id); id = .invalid } }
}

struct RoomView: View {
    private let rooms = Rooms.shared
    private let player = Player.shared
    private let store = Store.shared
    @State private var code = ""
    @State private var drag: Double?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Комната").font(.hero(26)).padding(.top, 30)
                if let r = rooms.room { active(r) } else { entry }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
        }.foregroundStyle(Look.text).background(Look.surface).presentationDragIndicator(.visible)
    }
    @ViewBuilder private var entry: some View {
        Text("Слушайте вместе с телефона и компьютера, до 100 человек. Аккаунт не нужен, музыкой управляет тот, кто создал комнату.").font(.body(15)).foregroundStyle(Look.soft)
        Button { rooms.enter() } label: { Text("Создать комнату").font(.semi(17)).foregroundStyle(Look.onAccent).frame(maxWidth: .infinity).padding(.vertical, 8) }.buttonStyle(.glassProminent)
        Text("или войди по коду").font(.body(13)).foregroundStyle(Look.dim).frame(maxWidth: .infinity)
        TextField("8 цифр", text: $code).keyboardType(.numberPad).font(.bold(24)).multilineTextAlignment(.center).padding(16).background(Look.raised, in: .rect(cornerRadius: 16))
            .onChange(of: code) { code = String(code.filter { ("0"..."9").contains($0) }.prefix(8)) }
        Button { rooms.enter(code) } label: { Group { if rooms.busy { ProgressView() } else { Text("Подключиться").font(.semi(17)) } }.frame(maxWidth: .infinity).padding(.vertical, 8) }
            .buttonStyle(.glass).disabled(code.count != 8 || rooms.busy)
        if !rooms.error.isEmpty { Text(rooms.error).font(.body(14)).foregroundStyle(Color(hex: 0xFF8A8A)) }
    }
    @ViewBuilder private func active(_ r: Rooms.Room) -> some View {
        Text(r.host ? "Ты ведущий. В комнате \(plural(r.count, "слушатель", "слушателя", "слушателей"))" : "Ты слушатель. Всего \(r.count) из 100").font(.body(15)).foregroundStyle(Look.soft)
        HStack {
            Text(r.code).font(.system(size: 34, weight: .bold, design: .monospaced)).foregroundStyle(store.accent)
            Spacer()
            Button("Скопировать", systemImage: "doc.on.doc") { UIPasteboard.general.string = r.code; store.say("Код скопирован") }.labelStyle(.iconOnly).buttonStyle(.glass)
            ShareLink(item: "Слушаем вместе в MEF Music. Код комнаты: \(r.code)") { Image(systemName: "square.and.arrow.up") }.buttonStyle(.glass)
        }.padding(16).background(Look.raised, in: .rect(cornerRadius: 18))
        HStack(spacing: 12) {
            if let t = player.track { Cover(url: t.cover).frame(width: 52); VStack(alignment: .leading, spacing: 3) { Text(t.title).font(.semi(16)); Text(r.status).font(.body(13)).foregroundStyle(Look.dim) }.lineLimit(1) }
            else { Text(r.status).font(.body(15)) }
            Spacer()
            Button { rooms.toggle() } label: { Image(systemName: r.running && !r.held ? "pause.fill" : "play.fill").font(.title2).frame(width: 44, height: 44) }.accessibilityLabel(r.running && !r.held ? "Пауза" : "Играть")
        }
        if r.host {
            Text("Включай треки в приложении как обычно: их услышат все.").font(.body(14)).foregroundStyle(Look.dim)
            Text("Громкость комнаты, \(Int(drag ?? Double(r.volume))) %").font(.semi(15))
            Slider(value: Binding(get: { drag ?? Double(r.volume) }, set: { drag = $0 }), in: 0...100) { editing in if !editing, let d = drag { rooms.volume(Int(d)); drag = nil } }
                .accessibilityLabel("Громкость комнаты")
        }
        Button(role: .destructive) { rooms.leave(); dismiss() } label: { Text(r.host ? "Закрыть комнату" : "Выйти из комнаты").font(.semi(16)).frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.glass)
    }
}
