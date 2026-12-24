import AVFoundation
import MediaPlayer
import SwiftUI

/// Plays files saved on the phone. The next tracks are fetched ahead, so music goes on with the
/// screen locked. What plays is told to iOS, which shows it on the lock screen and in the Dynamic Island.
@MainActor @Observable final class Player {
    static let shared = Player()
    enum Repeat { case off, all, one }

    private(set) var queue: [Track] = []
    private(set) var index = 0
    private(set) var playing = false
    private(set) var buffering = false
    private(set) var duration = 0.0
    private(set) var position = 0.0
    private(set) var isWave = false
    var shuffle = false
    var repeating = Repeat.off
    private(set) var sleepAt: Date?
    var track: Track? { queue.indices.contains(index) ? queue[index] : nil }
    var time: Double { let s = av.currentTime().seconds; return s.isFinite ? s : 0 }

    static let cache: URL = {
        let u = URL.cachesDirectory.appending(path: "audio")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    @ObservationIgnored private let av = AVPlayer()
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var aheadTask: Task<Void, Never>?
    @ObservationIgnored private var fetches: [String: Task<URL, Error>] = [:]
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var listened = 0.0
    @ObservationIgnored private var extending = false
    @ObservationIgnored private var resumeAfterCall = false
    @ObservationIgnored private var artwork: (String, MPMediaItemArtwork)?
    @ObservationIgnored private var pass = Pass()
    @ObservationIgnored private var rooms: Rooms { .shared }
    /// the audio of the current track is here and can start at once
    var ready: Bool { av.currentItem != nil && !buffering }
    @ObservationIgnored var volume: Float = 1 { didSet { av.volume = volume } }

    private init() {
        av.automaticallyWaitsToMinimizeStalling = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        av.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.av.rate > 0, !self.buffering else { return }
                self.position = self.time
                self.listened += 0.25
            }
        }
        let center = NotificationCenter.default
        center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] n in
            let item = n.object as? AVPlayerItem
            MainActor.assumeIsolated { if let self, item === self.av.currentItem { self.ended() } }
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
        trimCache()
    }

    // ---------- control

    func play(_ tracks: [Track], at i: Int = 0, wave: Bool = false) {
        guard tracks.indices.contains(i) else { return }
        if rooms.guest { return Store.shared.say("Музыкой управляет ведущий комнаты") }
        if rooms.room != nil, tracks[i].isLocal { return Store.shared.say("Для комнаты выбери трек из каталога") }
        report(completed: false)
        if shuffle && !wave {
            queue = [tracks[i]] + tracks.enumerated().filter { $0.offset != i }.map(\.element).shuffled()
            index = 0
        } else { queue = tracks; index = i }
        isWave = wave
        failures = 0
        load()
    }
    func playWave() {
        if rooms.guest { return Store.shared.say("Музыкой управляет ведущий комнаты") }
        Store.shared.say("Настраиваю волну…")
        Store.shared.attempt { self.play(try await Store.shared.wave(excluding: self.queue.map(\.id)), wave: true) }
    }
    func playRadio(_ t: Track) {
        Store.shared.attempt {
            let r = Track.list(try await Engine.shared.call("radio", [t.id]))
            Store.shared.shareVibe(t, r)
            self.play([t] + r.filter { $0.id != t.id })
        }
    }
    func playNext(_ t: Track) { if track == nil { play([t]) } else { queue.insert(t, at: index + 1); Store.shared.say("Сыграет следующим"); ahead(); save() } }
    func enqueue(_ t: Track) { if track == nil { play([t]) } else { queue.append(t); Store.shared.say("Добавлено в очередь"); ahead(); save() } }
    func remove(_ i: Int) { guard i != index, queue.indices.contains(i) else { return }; queue.remove(at: i); if i < index { index -= 1 }; save() }
    func jump(_ i: Int) { guard !rooms.guest, queue.indices.contains(i) else { return }; report(completed: false); index = i; load() }
    func toggle() { rooms.room != nil ? rooms.toggle() : playing ? pause() : resume() }
    func pause() { playing = false; av.pause(); info(); save() }
    func resume() {
        guard track != nil else { playWave(); return }
        if av.currentItem == nil { load(); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        playing = true
        if !buffering { av.play() }
        info()
    }
    func next() { if rooms.guest { return Store.shared.say("Музыкой управляет ведущий комнаты") }; report(completed: false); step(1) }
    func previous() {
        if rooms.guest { return }
        if time > 4 || index == 0 { seek(0) } else { report(completed: false); index -= 1; load() }
    }
    func seek(_ s: Double) {
        if rooms.guest { return }
        position = s
        if rooms.room != nil { move(s); return rooms.publish(playing, at: s) }
        move(s)
    }
    private func move(_ s: Double) {
        av.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.info() }
        }
    }

    // ---------- a room moves everyone together: its commands skip the buttons above

    func roomPause() { playing = false; av.pause(); info() }
    /// stands still; `play` says whether the music is about to start
    func roomHold(_ play: Bool) { playing = play; av.pause(); info() }
    func roomSeek(_ s: Double) { position = s; move(s) }
    func roomStart() {
        guard ready else { return }
        playing = true
        if av.rate == 0 { try? AVAudioSession.sharedInstance().setActive(true); av.play(); info() }
    }
    func roomLoad(_ t: Track, at: Double, play: Bool) {
        report(completed: false)
        queue = [t]; index = 0; isWave = false; repeating = .off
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
            for i in 1...16 { if Task.isCancelled { break }; av.volume = volume * (1 - Float(i) / 16); try? await Task.sleep(for: .milliseconds(500)) }
            if !Task.isCancelled { if rooms.room != nil { rooms.leave() }; pause(); sleepAt = nil }
            av.volume = volume
        }
    }

    // ---------- loading

    private func step(_ n: Int) {
        if index + n < queue.count { index += n; load() }
        else if repeating == .all { index = 0; load() }
        else if rooms.room != nil { rooms.publish(false) } else { pause() }
    }
    private func ended() {
        report(completed: true)
        if rooms.guest { av.pause(); return }
        if repeating == .one { move(0); position = 0; if rooms.room != nil { rooms.publish(true, at: 0) } else { av.play() } } else { step(1) }
    }

    private func load(at start: Double = 0, play: Bool = true) {
        guard let t = track else { return }
        loadTask?.cancel()
        av.pause()
        av.replaceCurrentItem(with: nil)
        playing = play
        buffering = true
        position = start
        duration = Double(t.durationMs) / 1000
        listened = 0
        info()
        save()
        // the room hears about the new track at once and waits until everyone has it
        if rooms.room?.host == true { rooms.publish(true) }
        // a little time from iOS to find the track when the screen is locked
        pass.renew()
        loadTask = Task {
            defer { if !Task.isCancelled { pass.end() } }
            do {
                let file = try await self.file(t)
                if Task.isCancelled { return }
                let item = AVPlayerItem(url: file)
                let real = (try? await item.asset.load(.duration))?.seconds ?? 0
                if Task.isCancelled { return }
                // some files report twice their length: the catalog knows the right one
                if duration > 0, real > duration * 1.5 { item.forwardPlaybackEndTime = CMTime(seconds: duration, preferredTimescale: 600) }
                else if real.isFinite, real > 0 { duration = real }
                if let sound = try? await item.asset.loadTracks(withMediaType: .audio).first { item.audioMix = Processor.mix(for: sound) }
                if Task.isCancelled { return }
                if playing { try AVAudioSession.sharedInstance().setActive(true) }
                av.replaceCurrentItem(with: item)
                if start > 0 { move(start) }
                buffering = false
                failures = 0
                // in a room the common clock starts the music
                if rooms.room != nil { rooms.align() } else if playing { av.play() }
                info()
                ahead()
                share(t)
            } catch is CancellationError {
            } catch {
                if Task.isCancelled { return }
                buffering = false
                failures += 1
                Log.add("play \(t.id): \(error.localizedDescription)")
                Store.shared.say("Не удалось включить «\(t.title)». \(error.localizedDescription)")
                // skip a broken track, but do not run through the whole queue
                if failures < 3, index + 1 < queue.count { step(1) } else { failures = 0; pause() }
            }
        }
    }

    private func file(_ t: Track) async throws -> URL {
        if let f = Store.file(t.id, in: Store.music) { return f }
        if let f = Store.file(t.id, in: Player.cache) {
            // played now: the cache drops what was not played for long
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: f.path(percentEncoded: false))
            return f
        }
        if t.isLocal { throw APIError(message: "Файла больше нет на телефоне") }
        if let running = fetches[t.id] { return try await running.value }
        let task = Task { try await Engine.shared.download(t, to: Player.cache, name: Store.fileName(t.id)) { _ in } }
        fetches[t.id] = task
        defer { fetches[t.id] = nil }
        return try await task.value
    }

    /// the next three tracks are saved in advance; a wave gets its next part
    private func ahead() {
        aheadTask?.cancel()
        aheadTask = Task {
            if isWave, !extending, queue.count - index <= 5 {
                extending = true
                if let more = try? await Store.shared.wave(excluding: queue.map(\.id)), isWave { queue += more }
                extending = false
            }
            for t in queue.dropFirst(index + 1).prefix(3) {
                if Task.isCancelled { return }
                _ = try? await file(t)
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
            files.sort { $0.date > $1.date }
            var sum = 0
            for f in files {
                sum += f.size
                if sum > limit, !keep.contains(f.url.deletingPathExtension().lastPathComponent) { try? FileManager.default.removeItem(at: f.url) }
            }
        }
    }

    // ---------- the queue survives a restart

    private struct Saved: Codable { var queue: [Track], index: Int, wave: Bool }
    private func save() {
        guard rooms.room == nil, !queue.isEmpty else { return }
        let from = max(0, index - 50), part = Array(queue[from...].prefix(300))
        UserDefaults.standard.set(try? JSONEncoder().encode(Saved(queue: part, index: index - from, wave: isWave)), forKey: "queue")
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
            MPNowPlayingInfoPropertyPlaybackRate: av.rate > 0 ? 1.0 : 0.0,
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
