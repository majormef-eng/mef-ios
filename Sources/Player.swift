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

    private init() {
        av.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.playing, !self.buffering else { return }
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
                if began { self.resumeAfterCall = self.playing; self.pause() }
                else if resume, self.resumeAfterCall { self.resume() }
            }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            // headphones pulled out
            let gone = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            MainActor.assumeIsolated { if gone { self?.pause() } }
        }
        commands()
        cleanCache()
    }

    // ---------- control

    func play(_ tracks: [Track], at i: Int = 0, wave: Bool = false) {
        guard tracks.indices.contains(i) else { return }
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
        Store.shared.say("Настраиваю волну…")
        Store.shared.attempt { self.play(try await Store.shared.wave(excluding: self.queue.map(\.id)), wave: true) }
    }
    func playRadio(_ t: Track) {
        Store.shared.attempt {
            let r = Track.list(try await Engine.shared.call("radio", [t.id]))
            self.play([t] + r.filter { $0.id != t.id })
        }
    }
    func playNext(_ t: Track) { if track == nil { play([t]) } else { queue.insert(t, at: index + 1); Store.shared.say("Сыграет следующим"); ahead() } }
    func enqueue(_ t: Track) { if track == nil { play([t]) } else { queue.append(t); Store.shared.say("Добавлено в очередь"); ahead() } }
    func jump(_ i: Int) { guard queue.indices.contains(i) else { return }; report(completed: false); index = i; load() }
    func toggle() { playing ? pause() : resume() }
    func pause() { playing = false; av.pause(); info() }
    func resume() {
        guard track != nil else { playWave(); return }
        if av.currentItem == nil { load(); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        playing = true
        if !buffering { av.play() }
        info()
    }
    func next() { report(completed: false); step(1) }
    func previous() {
        if time > 4 || index == 0 { seek(0) } else { report(completed: false); index -= 1; load() }
    }
    func seek(_ s: Double) {
        position = s
        av.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.info() }
        }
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
            try? await Task.sleep(for: .seconds(minutes * 60))
            if Task.isCancelled { return }
            pause()
            sleepAt = nil
        }
    }

    // ---------- loading

    private func step(_ n: Int) {
        if index + n < queue.count { index += n; load() }
        else if repeating == .all { index = 0; load() }
        else { pause() }
    }
    private func ended() {
        report(completed: true)
        if repeating == .one { seek(0); av.play() } else { step(1) }
    }

    private func load() {
        guard let t = track else { return }
        loadTask?.cancel()
        av.pause()
        av.replaceCurrentItem(with: nil)
        playing = true
        buffering = true
        position = 0
        duration = Double(t.durationMs) / 1000
        listened = 0
        info()
        // a little time from iOS to find the track when the screen is locked
        let pass = UIApplication.shared.beginBackgroundTask()
        loadTask = Task {
            defer { UIApplication.shared.endBackgroundTask(pass) }
            do {
                let file = try await self.file(t)
                if Task.isCancelled { return }
                let item = AVPlayerItem(url: file)
                let real = (try? await item.asset.load(.duration))?.seconds ?? 0
                if Task.isCancelled { return }
                // some files report twice their length: the catalog knows the right one
                if duration > 0, real > duration * 1.5 { item.forwardPlaybackEndTime = CMTime(seconds: duration, preferredTimescale: 600) }
                else if real.isFinite, real > 0 { duration = real }
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                try AVAudioSession.sharedInstance().setActive(true)
                av.replaceCurrentItem(with: item)
                buffering = false
                failures = 0
                if playing { av.play() }
                info()
                ahead()
                share(t)
            } catch is CancellationError {
            } catch {
                if Task.isCancelled { return }
                buffering = false
                failures += 1
                Store.shared.say("Не удалось включить «\(t.title)»")
                // skip a broken track, but do not run through the whole queue
                if failures < 3, index + 1 < queue.count { step(1) } else { failures = 0; pause() }
            }
        }
    }

    private func file(_ t: Track) async throws -> URL {
        if let f = Store.file(t.id, in: Store.music) ?? Store.file(t.id, in: Player.cache) { return f }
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
        }
    }
    private func cleanCache() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Player.cache, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for f in files where ((try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now) < .now - 3 * 86400 {
            try? FileManager.default.removeItem(at: f)
        }
    }

    // ---------- the server: plays teach the wave, friends see what is on

    private func report(completed: Bool) {
        guard let t = track, listened >= 5 else { listened = 0; return }
        let body: [String: Any] = ["track": t.body, "played": Int(listened * 1000), "duration": Int(duration * 1000), "completed": completed,
                                   "skipped": !completed && listened < duration * 0.5, "context": isWave ? "wave" : "direct"]
        listened = 0
        Task { _ = try? await API.shared.post("events/play", body) }
    }
    private func share(_ t: Track) {
        guard API.shared.token != nil else { return }
        Task { _ = try? await API.shared.post("me/now", ["track": t.body]) }
    }

    // ---------- lock screen and Dynamic Island

    private func info() {
        guard let t = track else { return }
        var i: [String: Any] = [
            MPMediaItemPropertyTitle: t.title, MPMediaItemPropertyArtist: t.artist, MPMediaItemPropertyAlbumTitle: t.albumTitle,
            MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: playing && !buffering ? 1.0 : 0.0,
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
        on(c.playCommand) { $0.resume() }
        on(c.pauseCommand) { $0.pause() }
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
