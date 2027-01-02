import AVFoundation
import MediaPlayer
import SwiftUI

/// Plays tracks while they download (Flow.swift) and files saved on the phone. The start of the next track
/// is fetched ahead, so music goes on without a gap, also with the screen locked. What plays is told to iOS, which shows it on the lock screen and in the Dynamic Island.
@MainActor @Observable final class Player {
    static let shared = Player()
    enum Repeat { case off, all, one }

    private(set) var queue: [Track] = [] { didSet { Mark.plays(track?.id ?? "") } }
    private(set) var index = 0 { didSet { Mark.plays(track?.id ?? "") } }
    @ObservationIgnored private var ownership: Task<Void,Never>?
    private(set) var playing = false {
        didSet {
            guard playing != oldValue else { return }
            ownership?.cancel()
            guard playing, rooms.room == nil, Keychain.token != nil else { return }
            ownership = Task { @MainActor [weak self] in
                var claim = true
                while !Task.isCancelled, self?.playing == true, self?.rooms.room == nil {
                    var status: [String:Any] = ["claim":claim]
                    if let player = self, let t = player.track, !t.isLocal {
                        status["trackId"] = t.id
                        status["positionMs"] = Int(min(86400,max(0,player.time))*1000)
                        status["rate"] = player.buffering ? 0 : player.speed
                    }
                    if let r = try? await API.shared.post("me/playback", status) {
                        guard !Task.isCancelled, self?.rooms.room == nil else { return }
                        claim = false
                        if r["pause"].bool { self?.pause(); return }
                    }
                    try? await Task.sleep(for: .milliseconds(4500))
                }
            }
        }
    }
    private(set) var buffering = false
    private(set) var duration = 0.0
    private(set) var position = 0.0
    private(set) var isWave = false
    var shuffle = false
    var repeating = Repeat.off
    private(set) var sleepAt: Date?
    var track: Track? { queue.indices.contains(index) ? queue[index] : nil }
    var time: Double { if let flow { return flow.time }; let s = av.currentTime().seconds; return s.isFinite ? s : 0 }

    static let cache: URL = {
        let u = URL.cachesDirectory.appending(path: "audio")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    @ObservationIgnored private let av = AVPlayer()
    /// plays the current track while it arrives; nil when a file plays
    @ObservationIgnored private var flow: Flow?
    @ObservationIgnored private var streams: [String: Stream] = [:]
    @ObservationIgnored private var opens: [String: Task<Engine.Sound, Error>] = [:]
    @ObservationIgnored private var beat = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var aheadTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var listened = 0.0
    @ObservationIgnored private var resumeAfterCall = false
    @ObservationIgnored private var artwork: (String, MPMediaItemArtwork)?
    @ObservationIgnored private var pass = Pass()
    @ObservationIgnored private var rooms: Rooms { .shared }
    /// the audio of the current track is here and can start at once
    var ready: Bool { loaded && !buffering }
    private var loaded: Bool { flow != nil || av.currentItem != nil }
    private var sounding: Bool { flow?.sounding ?? (av.rate > 0) }
    @ObservationIgnored var volume: Float = 1 { didSet { level(volume) } }
    private func level(_ v: Float) { av.volume = v; flow?.volume = v }
    private func start() { if let flow { flow.play() } else { av.rate = speed } }
    var running: Bool { sounding }
    /// a touch faster or slower, for a room that has to stay together
    private var linkedTone: Bool { rooms.room == nil && UserDefaults.standard.bool(forKey:"linkedTone") }
    func applyTone() {
        av.currentItem?.audioTimePitchAlgorithm = linkedTone ? .varispeed : .timeDomain
        flow?.tone(linkedTone)
    }
    func pace(_ v: Float) {
        guard abs(v - speed) > 0.002 else { return }
        speed = v
        if let flow { flow.pace(v) } else if av.rate > 0 { av.rate = v }
    }
    @ObservationIgnored private(set) var speed: Float = Float(max(75,min(150,UserDefaults.standard.object(forKey: "tempo") as? Int ?? 100))) / 100
    private func halt() { av.pause(); flow?.pause() }

    private init() {
        av.automaticallyWaitsToMinimizeStalling = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        av.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.flow == nil, self.av.rate > 0, !self.buffering else { return }
                self.position = self.time
                self.listened += 0.25
            }
        }
        let center = NotificationCenter.default
        center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] n in
            let item = n.object as? AVPlayerItem
            MainActor.assumeIsolated { if let self, item === self.av.currentItem { self.ended() } }
        }
        center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] n in
            let item = n.object as? AVPlayerItem, error = n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            MainActor.assumeIsolated { if let self, item === self.av.currentItem { self.recover(error ?? APIError(message: tr("Звук остановился"))) } }
        }
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            let resume = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume)
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.rooms.room != nil { if began { self.rooms.interrupted() }; return }
                if began { self.resumeAfterCall = self.playing; self.pause() }
                else if resume, self.resumeAfterCall { self.resume() }
            }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            // headphones pulled out
            let gone = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            MainActor.assumeIsolated { if gone, let self { self.rooms.room != nil ? self.rooms.interrupted() : self.pause() } }
        }
        commands()
        restore()
        Sound.shared.onChange = { [weak self] in self?.flow?.remake() }
        trimCache()
    }

    // ---------- control

    private var autoRadio = false
    private var follow: String?
    func play(_ tracks: [Track], at i: Int = 0, wave: Bool = false, radio: Bool = false, offset: Double = 0, follow: String? = nil) {
        guard tracks.indices.contains(i) else { return }
        if rooms.guest { return Store.shared.say(tr("Музыкой управляет ведущий комнаты")) }
        if rooms.room != nil, tracks[i].isLocal { return Store.shared.say(tr("Для комнаты выбери трек из каталога")) }
        report(completed: false)
        if shuffle && !wave {
            queue = [tracks[i]] + tracks.enumerated().filter { $0.offset != i }.map(\.element).shuffled()
            index = 0
        } else { queue = tracks; index = i }
        isWave = wave; autoRadio = radio; self.follow = follow
        failures = 0
        load(at: max(0,offset))
    }
    func playWave() {
        if rooms.guest { return Store.shared.say(tr("Музыкой управляет ведущий комнаты")) }
        Store.shared.say(tr("Настраиваю волну…"))
        Store.shared.attempt { self.play(try await Store.shared.wave(excluding: self.queue.map(\.id)), wave: true) }
    }
    func playRadio(_ t: Track) {
        Store.shared.attempt {
            let r = Track.list(try await Engine.shared.call("radio", [t.id]))
            Store.shared.shareVibe(t, r)
            let clean = try await Store.shared.allowed([t] + r.filter { $0.id != t.id }, ranked:true)
            if clean.isEmpty { return Store.shared.say(tr("Волна пока пуста")) }
            self.play(clean, radio:true)
        }
    }
    func refineQueue() async {
        guard (isWave || autoRadio), rooms.room == nil, let current = track else { return }
        let snapshot = queue
        guard let fresh = try? await Store.shared.allowed(snapshot), track?.id == current.id,
              queue == snapshot, isWave || autoRadio, rooms.room == nil else { return }
        let ids = Set(fresh.map(\.id))
        if !ids.contains(current.id) {
            if fresh.isEmpty { pause(); queue = []; index = 0; isWave = false; autoRadio = false; UserDefaults.standard.removeObject(forKey:"queue") }
            else {
                let go = snapshot.dropFirst(index+1).first { ids.contains($0.id) } ?? fresh[0]
                play(fresh, at: fresh.firstIndex(of:go) ?? 0, wave:isWave, radio:autoRadio)
            }
        } else {
            index = fresh.firstIndex(of:current) ?? 0
            queue = fresh; ahead(); save()
        }
    }
    func playNext(_ t: Track) { if track == nil { play([t]) } else { queue.insert(t, at: index + 1); Store.shared.say(tr("Сыграет следующим")); ahead(); save() } }
    func enqueue(_ t: Track) { if track == nil { play([t]) } else { queue.append(t); Store.shared.say(tr("Добавлено в очередь")); ahead(); save() } }
    /// a whole list goes to the end of the queue
    func enqueue(_ list: [Track]) {
        guard !list.isEmpty else { return }
        if track == nil { return play(list) }
        queue += list
        Store.shared.say(tr("В очередь добавлено: \(plural(list.count, "трек", "трека", "треков"))"))
        ahead(); save()
    }
    func remove(_ i: Int) { guard i != index, queue.indices.contains(i) else { return }; queue.remove(at: i); if i < index { index -= 1 }; save() }
    func jump(_ i: Int) { guard !rooms.guest, queue.indices.contains(i) else { return }; report(completed: false); index = i; load() }
    func toggle() { rooms.room != nil ? rooms.toggle() : playing ? pause() : resume() }
    func pause() { playing = false; halt(); info(); save() }
    func resume() {
        guard track != nil else { playWave(); return }
        if !loaded { load(); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        playing = true
        // still gathering sound after a jump on pause: it must know that it is wanted, or it stays silent when it has enough
        if let flow { flow.play() } else if !buffering { start() }
        info()
    }
    func next() { if rooms.guest { return Store.shared.say(tr("Музыкой управляет ведущий комнаты")) }; report(completed: false); step(1) }
    func previous() {
        if rooms.guest { return }
        if time > 4 || index == 0 { seek(0) } else { report(completed: false); index -= 1; load() }
    }
    /// the track before, wherever this one is: a swipe says it clearly
    func back() { if rooms.guest || index == 0 { return }; report(completed: false); index -= 1; load() }
    func seek(_ s: Double) {
        if rooms.guest { return }
        position = s
        if rooms.room != nil { move(s); return rooms.publish(playing, at: s) }
        move(s)
    }
    private func move(_ s: Double) {
        if let flow { flow.seek(s); info(); return }
        av.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.info() }
        }
    }

    // ---------- a room moves everyone together: its commands skip the buttons above

    func roomPause() { playing = false; halt(); info() }
    /// stands still; `play` says whether the music is about to start
    func roomHold(_ play: Bool) { playing = play; halt(); info() }
    /// `lead`: how long a whole file needs for the leap itself; music in pieces moves in place and needs none
    func roomSeek(_ s: Double, lead: Double = 0) { position = s; if let flow, playing { flow.join(s); info() } else { move(s + lead) } }
    func roomStart() {
        guard ready else { return }
        playing = true
        if !sounding { try? AVAudioSession.sharedInstance().setActive(true); start(); info() }
    }
    func roomLoad(_ t: Track, at: Double, play: Bool) {
        report(completed: false)
        queue = [t]; index = 0; isWave = false; follow = nil; repeating = .off
        load(at: at, play: play)
    }

    func toggleShuffle() {
        shuffle.toggle()
        if shuffle, index + 1 < queue.count { queue = Array(queue[...index]) + queue[(index + 1)...].shuffled(); ahead() }
    }
    func cycleRepeat() { repeating = repeating == .off ? .all : repeating == .all ? .one : .off }
    func sleep(minutes: Int) {
        sleepTask?.cancel()
        sleepAt = minutes > 0 ? .now + Double(minutes) * 60 : nil
        guard minutes > 0 else { return }
        sleepTask = Task {
            try? await Task.sleep(for: .seconds(minutes * 60 - 8))
            // the music fades out over the last seconds
            for i in 1...16 { if Task.isCancelled { break }; level(volume * (1 - Float(i) / 16)); try? await Task.sleep(for: .milliseconds(500)) }
            if !Task.isCancelled { if rooms.room != nil { rooms.leave() }; pause(); sleepAt = nil }
            level(volume)
        }
    }

    // ---------- loading

    private func step(_ n: Int) {
        // what is known not to play is passed over without a word
        let to = queue.indices.first { $0 >= index + n && !Silence.shared.pale(queue[$0]) } ?? index + n
        if to < queue.count { index = to; load() }
        else if repeating == .all { index = 0; load() }
        else if rooms.room != nil { rooms.publish(false) } else { pause() }
    }
    private func ended() {
        report(completed: true)
        if rooms.guest { halt(); return }
        if repeating == .one { move(0); position = 0; if rooms.room != nil { rooms.publish(true, at: 0) } else { start() } } else { step(1) }
    }

    /// `whole`: the piece by piece way let us down, the track is taken as one file
    private func load(at from: Double = 0, play: Bool = true, whole: Bool = false) {
        guard let t = track else { return }
        loadTask?.cancel()
        halt()
        flow?.close()
        flow = nil
        if av.currentItem != nil { av.replaceCurrentItem(with: nil) }
        playing = play
        buffering = true
        position = from
        duration = Double(t.durationMs) / 1000
        if from == 0 { listened = 0 }
        info()
        save()
        // the room hears about the new track at once and waits until everyone has it
        if rooms.room?.host == true, from == 0 { rooms.publish(true) }
        // a little time from iOS to find the track when the screen is locked
        pass.renew()
        let born = Date.now
        loadTask = Task {
            defer { if !Task.isCancelled { pass.end() } }
            do {
                if rooms.room == nil, !t.isLocal,
                   let id = UserDefaults.standard.string(forKey: Store.shared.replacementKey(t)),
                   let url = Store.file(id,in:Store.music) {
                    try await begin(AVURLAsset(url:url),at:from)
                } else {
                switch whole ? .file(try await entire(t)) : try await open(t) {
                case .file(let f): try await begin(Vault.asset(f), at: from)
                case .stream(let s) where s.target.pathExtension == "m4a":
                    do { try await begin(s, at: from) }
                    catch let e where !(e is CancellationError) && !Task.isCancelled {
                        Log.add("not in pieces: \(e.localizedDescription)")
                        flow?.close(); flow = nil
                        try await begin(AVURLAsset(url: try await s.file()), at: from)
                    }
                case .stream(let s):
                    s.want(.whole)
                    try await begin(s.item(), at: from, known: true)
                }
                }
                if Task.isCancelled { return }
                Log.add("sounds \(t.id) after \(Int(Date.now.timeIntervalSince(born) * 1000)) ms")
                // iOS takes its time to give us the loudspeaker: the screen does not wait for it
                if playing { await Task.detached(priority: .userInitiated) { try? AVAudioSession.sharedInstance().setActive(true) }.value }
                if Task.isCancelled { return }
                buffering = false
                failures = 0
                Silence.shared.plays(t)
                // in a room the common clock starts the music
                if rooms.room != nil { rooms.align() } else if playing { start() }
                info()
                ahead()
                share(t)
                Store.shared.prepareText(t)
            } catch is CancellationError {
            } catch {
                if Task.isCancelled { return }
                Log.add("play \(t.id): \(error.localizedDescription)")
                if !whole, !t.isLocal, streams[t.id] != nil { streams.removeValue(forKey: t.id)?.close(); return load(at: from, play: playing, whole: true) }
                buffering = false
                failures += 1
                if !Economy.shared.online { Store.shared.say(tr("Нет интернета. Скачанная музыка есть в медиатеке")) }
                else {
                    Silence.shared.add(t, error)
                    if Silence.shared.asks == nil { Store.shared.say(t.isLocal ? error.localizedDescription : tr("«\(t.title)» сейчас недоступна")) }
                }
                // skip a broken track, but do not run through the whole queue
                if failures < 3, index + 1 < queue.count { step(1) } else { failures = 0; if rooms.room?.host == true { rooms.publish(false) } else { pause() } }
            }
        }
    }
    /// iOS's own player: files, and SoundCloud's mp3 while it arrives
    private func begin(_ asset: AVURLAsset, at from: Double, known: Bool = false) async throws {
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = linkedTone ? .varispeed : .timeDomain
        if let sound = try await asset.loadTracks(withMediaType: .audio).first { item.audioMix = Processor.mix(for: sound) }
        if !known || duration <= 0 {
            let real = (try? await asset.load(.duration))?.seconds ?? 0
            // some files report twice their length: the catalog knows the right one
            if duration > 0, real > duration * 1.5 { item.forwardPlaybackEndTime = CMTime(seconds: duration, preferredTimescale: 600) }
            else if real.isFinite, real > 0 { duration = real }
        }
        try Task.checkCancellation()
        av.replaceCurrentItem(with: item)
        if from > 0 { move(from) }
        for _ in 0..<800 where item.status == .unknown { try await Task.sleep(for: .milliseconds(25)) }
        if item.status == .failed { throw item.error ?? APIError(message: tr("Файл не читается")) }
    }
    /// our own player: sound that is still arriving
    private func begin(_ s: Stream, at from: Double) async throws {
        let f = try await Flow(s)
        try Task.checkCancellation()
        var failure: Error?
        f.volume = volume
        f.onFail = { failure = $0 }
        flow = f
        f.tone(linkedTone)
        f.pace(speed)
        duration = f.parts.seconds
        f.seek(from)
        s.want(.whole)
        for _ in 0..<1600 where f.waiting && failure == nil { try await Task.sleep(for: .milliseconds(25)) }
        if let failure { throw failure }
        if f.waiting { throw APIError(message: tr("Сеть слишком медленная")) }
        f.onFail = { [weak self] e in self?.recover(e) }
        f.onEnd = { [weak self] in self?.ended() }
        f.onWait = { [weak self] on in
            guard let self else { return }
            buffering = on
            if !on, rooms.room != nil { rooms.align() }
            info()
        }
        f.onTick = { [weak self] in
            guard let self, flow === f, f.sounding else { return }
            listened += 0.1
            beat += 1
            if beat % 3 == 0 { position = f.time }
        }
    }
    /// the sound broke off in the middle: the same place again, out of a whole file
    private func recover(_ error: Error) {
        guard let t = track else { return }
        Log.add("recover \(t.id) at \(Int(time)): \(error.localizedDescription)")
        failures += 1
        if failures > 2 { failures = 0; pause(); Store.shared.say(tr("Музыка остановилась. Нажми, чтобы продолжить")); return }
        let at = time
        streams.removeValue(forKey: t.id)?.close()
        load(at: at, play: playing, whole: true)
    }

    private static func saved(_ t: Track) -> URL? {
        if let f = Store.file(t.id, in: Store.music) { return f }
        guard let f = Store.file(t.id, in: Player.cache) else { return nil }
        // played now: the cache drops what was not played for long
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: f.path(percentEncoded: false))
        return f
    }
    private func open(_ t: Track) async throws -> Engine.Sound {
        if let f = Player.saved(t) { return .file(f) }
        if t.isLocal { throw APIError(message: tr("Файла больше нет на телефоне")) }
        if let s = streams[t.id] { return .stream(s) }
        if let running = opens[t.id] { return try await running.value }
        let task = Task { try await Engine.shared.open(t, to: Player.cache, name: Store.fileName(t.id)) }
        opens[t.id] = task
        defer { opens[t.id] = nil }
        let sound = try await task.value
        if case .stream(let s) = sound { streams[t.id] = s }
        return sound
    }
    /// the whole track on the phone, whatever way it comes
    func file(_ t: Track) async throws -> URL {
        switch try await open(t) {
        case .file(let f): return f
        case .stream(let s): return try await s.file()
        }
    }
    /// a source that does not give pieces: first the whole file, then the music
    private func entire(_ t: Track) async throws -> URL {
        if let f = Player.saved(t) { return f }
        if t.isLocal { throw APIError(message: tr("Файла больше нет на телефоне")) }
        return try await Engine.shared.download(t, to: Player.cache, name: Store.fileName(t.id)) { _ in }
    }
    #if targetEnvironment(simulator)
    func inject(_ t: Track, _ s: Stream) { streams[t.id] = s }
    #endif
    /// a track that is playing in pieces right now
    func arriving(_ t: Track) -> Stream? { streams[t.id] }
    /// everything for the first touch of "play" while the app opens
    func prepare() {
        guard !playing, let t = track, !loaded else { return }
        Task { if case .stream(let s)? = try? await open(t) { s.want(.start) } }
    }

    /// first the rest of the current track, then the start of the next one; a wave gets its next part
    private func ahead() {
        aheadTask?.cancel()
        let near = Set(queue.dropFirst(index).prefix(4).map(\.id))
        for (id, s) in streams where !near.contains(id) { s.close(); streams[id] = nil }
        aheadTask = Task {
            if (isWave || follow != nil), rooms.room == nil, repeating == .off, queue.count - index <= 5 {
                let snapshot = queue
                if let more = try? await Store.shared.wave(excluding: snapshot.map(\.id), style: follow, continuation: follow != nil),
                   !Task.isCancelled, rooms.room == nil, queue == snapshot {
                    queue += more
                }
            }
            if let t = track { _ = try? await file(t) }
            let plan = Economy.shared.preload
            for (i, t) in queue.dropFirst(index + 1).prefix(plan == .three ? 3 : 1).enumerated() {
                if Task.isCancelled || plan == .nothing { return }
                if plan == .start, i == 0 { if case .stream(let s)? = try? await open(t) { s.want(.start) } } else { _ = try? await file(t) }
            }
            trimCache()
        }
    }
    /// what was played stays on the phone up to the limit from the settings
    func trimCache() {
        let limit = Store.shared.cacheLimit << 20, keep = Set(queue.dropFirst(index).prefix(5).map { Store.fileName($0.id) })
        Task.detached(priority: .utility) {
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
            var files = ((try? FileManager.default.contentsOfDirectory(at: Player.cache, includingPropertiesForKeys: Array(keys))) ?? []).map { url in
                let v = try? url.resourceValues(forKeys: keys)
                return (url: url, size: v?.fileSize ?? 0, date: v?.contentModificationDate ?? .distantPast)
            }
            // pieces left by an app that was closed in the middle of a track
            for f in files where f.url.pathExtension == "part" && f.date < .now - 86400 { try? FileManager.default.removeItem(at: f.url) }
            files.removeAll { $0.url.pathExtension == "part" }
            files.sort { $0.date > $1.date }
            var sum = 0
            for f in files {
                sum += f.size
                if sum > limit, !keep.contains(f.url.deletingPathExtension().lastPathComponent) { try? FileManager.default.removeItem(at: f.url) }
            }
        }
    }

    // ---------- the queue survives a restart

    private struct Saved: Codable, Sendable { var queue: [Track], index: Int, wave: Bool }
    private func save() {
        guard rooms.room == nil, !queue.isEmpty else { return }
        let from = max(0, index - 50), part = Array(queue[from...].prefix(300))
        let saved = Saved(queue: part, index: index - from, wave: isWave)
        Task.detached(priority: .utility) { UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "queue") }
    }
    private func restore() {
        guard let d = UserDefaults.standard.data(forKey: "queue"), let s = try? JSONDecoder().decode(Saved.self, from: d), s.queue.indices.contains(s.index) else { return }
        queue = s.queue; index = s.index; isWave = s.wave
        duration = Double(s.queue[s.index].durationMs) / 1000
    }

    // ---------- the server: plays teach the wave, friends see what is on

    private func report(completed: Bool) {
        guard let t = track, listened >= 5 else { listened = 0; return }
        let body: [String: Any] = ["track": t.body, "played": Int(listened * 1000), "duration": Int(duration * 1000), "completed": completed,
                                   "skipped": !completed && listened < duration * 0.5, "context": isWave ? "wave" : "direct"]
        listened = 0
        if t.isLocal { return }
        Task { _ = try? await API.shared.post("events/play", body) }
    }
    private func share(_ t: Track) {
        guard API.shared.token != nil, !t.isLocal else { return }
        Task { _ = try? await API.shared.post("me/now", ["track": t.body]) }
    }

    // ---------- lock screen and Dynamic Island

    private func info() {
        guard let t = track else { return }
        var i: [String: Any] = [
            MPMediaItemPropertyTitle: t.title, MPMediaItemPropertyArtist: t.artist, MPMediaItemPropertyAlbumTitle: t.albumTitle,
            MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: sounding ? 1.0 : 0.0,
        ]
        if let a = artwork, a.0 == t.id { i[MPMediaItemPropertyArtwork] = a.1 }
        else {
            Task {
                guard let image = await Images.shared.load(t.cover, 600), track?.id == t.id else { return }
                artwork = (t.id, Player.art(image))
                info()
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
    }
    /// iOS asks for the picture on its own thread
    nonisolated private static func art(_ image: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: image.size) { _ in image } }

    private func commands() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ run: @escaping @MainActor (Player) -> Void) {
            command.addTarget { _ in
                Task { @MainActor in run(Player.shared) }
                return .success
            }
        }
        on(c.playCommand) { if !$0.playing { $0.toggle() } }
        on(c.pauseCommand) { if $0.playing { $0.toggle() } }
        on(c.togglePlayPauseCommand) { $0.toggle() }
        on(c.nextTrackCommand) { $0.next() }
        on(c.previousTrackCommand) { $0.previous() }
        c.changePlaybackPositionCommand.addTarget { e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let s = e.positionTime
            Task { @MainActor in Player.shared.seek(s) }
            return .success
        }
    }
}
