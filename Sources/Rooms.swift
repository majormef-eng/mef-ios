import AVFoundation
import SwiftUI

/// Listening together: up to 100 phones and computers hear one track at the same moment.
/// The same protocol as on Android (ListeningRooms.kt), the server starts everyone at once.
@MainActor @Observable final class Rooms {
    static let shared = Rooms()
    struct Room: Equatable {
        var code: String, host: Bool, count: Int
        var volume = 100, status = tr("Подключение…"), running = false, held = false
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
    /// the last answers: how long each took and what it said about the server's clock
    @ObservationIgnored private var answers: [(took: Double, ahead: Double)] = []
    @ObservationIgnored private var leapt = 0.0
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var pass = Pass()

    var guest: Bool { room.map { !$0.host } ?? false }
    /// goes on while the phone sleeps, unlike the uptime
    private var clockNow: Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }
    /// how far this phone was from the room at the last look, in seconds
    @ObservationIgnored private(set) var off = 0.0
    private func credentials() -> [String: Any] { ["code": room?.code ?? "", "token": token] }

    func invite(_ id: String) {
        guard room?.host == true else { return }
        var body = credentials()
        body["userId"] = id
        Store.shared.attempt {
            _ = try await self.api.post("rooms/invite", body)
            Store.shared.say(tr("Приглашение отправлено"))
        }
    }
    func enter(_ code: String? = nil) {
        guard !busy, room == nil else { return }
        busy = true
        error = ""
        session = Task {
            do {
                let r = try await api.post("rooms/" + (code == nil ? "create" : "join"), code.map { ["code": $0] } ?? [:])
                try Task.checkCancellation()
                token = r["token"].str
                generation = -1; sequence = 0; accepted = 0; answers = []; leapt = 0
                room = Room(code: r["code"].str, host: code == nil, count: r["count"].int)
                busy = false
                if code == nil { publish(player.playing) } else { player.roomPause() }
                watch = Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { align() } } }
                try await sync()
            } catch is CancellationError {} catch {
                self.error = error.localizedDescription
                if room != nil { Store.shared.say(tr("Комната закрыта")) }
                leave()
            }
            busy = false
        }
    }
    func leave() {
        let body = credentials(), was = room
        room = nil
        session?.cancel(); sender?.cancel(); timer?.cancel(); watch?.cancel()
        sender = nil; pending = nil
        busy = false; desired = false; startAt = 0
        pass.end()
        player.pace(Float(max(75,min(150,UserDefaults.standard.object(forKey: "tempo") as? Int ?? 100))) / 100)
        guard let was else { return }
        player.volume = 1
        if !was.host { player.roomPause() }
        Task { _ = try? await api.post("rooms/leave", body) }
    }

    /// play / pause from any button, the lock screen included
    func toggle() {
        guard var r = room else { return }
        if r.host { player.track == nil ? player.playWave() : publish(!desired); return }
        guard r.running else { Store.shared.say(tr("Воспроизведение запускает ведущий")); return }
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
        player.pace(1)
        desired = play && player.track?.isLocal == false
        target = max(0, at ?? player.time)
        player.roomHold(desired)
        room?.running = desired
        room?.status = desired ? tr("Подготовка…") : tr("Пауза")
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
                    if attempts >= 3 { self.error = error.localizedDescription; Store.shared.say(tr("Комната закрыта: \(error.localizedDescription)")); leave(); return }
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
                room?.status = tr("Восстанавливаем связь…")
                try await Task.sleep(for: .seconds(1))
                continue
            }
            try Task.checkCancellation()
            guard var r = room else { return }
            failures = 0
            let received = clockNow
            let sample = min(3, max(0, received - sent - Double(reply["waited"].int) / 1000))
            latency = latency == 0 ? sample : (latency * 3 + sample) / 4
            if reply["time"].int > 0 {
                answers.append((sample, Double(reply["time"].int) / 1000 - received + sample / 2))
                if answers.count > 20 { answers.removeFirst() }
            }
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
            r.status = track == nil ? tr("Выбери трек из каталога") : waiting ? tr("Готовы \(reply["ready"].int) из \(r.count)")
                : startIn > 0 ? tr("Общий старт…") : playing ? tr("Играет") : tr("Пауза")
            room = r
            player.volume = Float(r.volume) / 100
            if !r.host, let track, player.track?.id != track.id {
                startAt = 0
                timer?.cancel()
                player.roomLoad(track, at: at, play: r.running && !r.held)
            }
            if playing {
                // The quickest of the answers knows the server's clock best. By that clock the start does not move from one
                // answer to the next, so the song is not pushed about because the net was slow for a moment.
                if let best = answers.min(by: { $0.took < $1.took }), reply["at"].int > 0 {
                    target = Double(reply["start"].int) / 1000
                    startAt = Double(reply["at"].int) / 1000 - best.ahead
                } else { target = at; startAt = received + startIn - latency / 2 }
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
    /// Keeps this phone on the common clock. A little behind or ahead is mended by playing a touch faster or slower, nobody
    /// hears it. A leap makes a gap and has to gather sound again, so it is only for a long way, and never twice in a row.
    func align() {
        guard let r = room, !r.held, startAt > 0, player.ready else { return }
        // what counts is what is heard: wireless headphones are late by themselves
        let now = clockNow, elapsed = now - startAt, expected = target + elapsed + min(0.4, AVAudioSession.sharedInstance().outputLatency)
        guard elapsed >= 0, player.duration <= 0 || expected < player.duration else { return }
        let gap = expected - player.time
        off = gap
        if abs(gap) > (player.running ? 1.2 : 0.35), now - leapt > (player.running ? 6 : 1.5) { leapt = now; player.pace(1); player.roomSeek(expected, lead: gap > 0 ? 0.25 : 0) }
        else { player.pace(Rooms.pace(gap)) }
        player.roomStart()
    }
    /// how fast to play with this much to catch up on: the last hundredths are left alone
    nonisolated static func pace(_ gap: Double) -> Float { abs(gap) < 0.025 ? 1 : Float(1 + min(0.04, max(-0.04, gap / 4))) }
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
                Text(rooms.room == nil ? tr("Слушать вместе") : tr("Комната")).font(.hero(28)).tracking(-0.7).padding(.top, 30)
                if let r = rooms.room { active(r) } else { entry }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
        }.foregroundStyle(Look.text).presentationDragIndicator(.visible).toasts()
    }
    @ViewBuilder private var entry: some View {
        Text(tr("Слушайте вместе с телефона и компьютера, до 100 человек. Аккаунт не нужен, музыкой управляет тот, кто создал комнату.")).font(.body(15)).foregroundStyle(Look.soft)
        Button { rooms.enter() } label: { Text(tr("Создать комнату")).font(.semi(17)).foregroundStyle(Look.onAccent).frame(maxWidth: .infinity).padding(.vertical, 8) }.main()
        Text(tr("или войди по коду")).font(.body(13)).foregroundStyle(Look.dim).frame(maxWidth: .infinity)
        TextField(tr("8 цифр"), text: $code).keyboardType(.numberPad).font(.bold(24)).multilineTextAlignment(.center).padding(14).pane(12)
            .onChange(of: code) { code = String(code.filter { ("0"..."9").contains($0) }.prefix(8)) }
        Button { rooms.enter(code) } label: { Group { if rooms.busy { ProgressView() } else { Text(tr("Подключиться")).font(.semi(17)) } }.frame(maxWidth: .infinity).padding(.vertical, 8) }
            .soft().disabled(code.count != 8 || rooms.busy)
        if !rooms.error.isEmpty { Text(rooms.error).font(.body(14)).foregroundStyle(Color(hex: 0xFF8A8A)) }
    }
    @ViewBuilder private func active(_ r: Rooms.Room) -> some View {
        Text(r.host ? tr("Ты ведущий. В комнате \(plural(r.count, "слушатель", "слушателя", "слушателей"))") : tr("Ты слушатель. Всего \(r.count) из 100")).font(.body(15)).foregroundStyle(Look.soft)
        HStack {
            Text(r.code).font(.system(size: 34, weight: .bold)).monospacedDigit().tracking(1)
            Spacer()
            Button(tr("Скопировать"), systemImage: "doc.on.doc") { UIPasteboard.general.string = r.code; store.say(tr("Код скопирован")) }.labelStyle(.iconOnly).soft()
            ShareLink(item: tr("Слушаем вместе в MEF Music. Код комнаты: \(r.code)")) { Image(systemName: "square.and.arrow.up") }.soft()
        }.padding(16).pane()
        HStack(spacing: 12) {
            if let t = player.track { Cover(url: t.cover).frame(width: 52); VStack(alignment: .leading, spacing: 3) { Text(t.title).font(.semi(16)); Text(r.status).font(.body(13)).foregroundStyle(Look.dim) }.lineLimit(1) }
            else { Text(r.status).font(.body(15)) }
            Spacer()
            Button { rooms.toggle() } label: { Image(systemName: r.running && !r.held ? "pause.fill" : "play.fill").font(.title2).frame(width: 44, height: 44) }.accessibilityLabel(r.running && !r.held ? tr("Пауза") : tr("Играть"))
        }
        if r.host {
            Text(tr("Включай треки в приложении как обычно: их услышат все.")).font(.body(14)).foregroundStyle(Look.dim)
            Text(tr("Громкость комнаты, \(Int(drag ?? Double(r.volume))) %")).font(.semi(15))
            Slider(value: Binding(get: { drag ?? Double(r.volume) }, set: { drag = $0 }), in: 0...100) { editing in if !editing, let d = drag { rooms.volume(Int(d)); drag = nil } }
                .accessibilityLabel(tr("Громкость комнаты"))
        }
        Button(role: .destructive) { rooms.leave(); dismiss() } label: { Text(r.host ? tr("Закрыть комнату") : tr("Выйти из комнаты")).font(.semi(16)).frame(maxWidth: .infinity).padding(.vertical, 6) }.soft()
    }
}
