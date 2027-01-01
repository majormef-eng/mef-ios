import AVFoundation
import MediaToolbox
import SwiftUI
import os

struct SoundSettings: Codable, Equatable {
    var enabled = false
    var boost = 1.0
    var bass = 0.0
    var bands = Array(repeating: 0.0, count: 10)
    var preset = "flat"
}

/// The equalizer, the bass and the loudness up to 200 %: the same numbers as on Android (SoundFx.kt).
@MainActor @Observable final class Sound {
    static let shared = Sound()
    nonisolated static let freqs: [Double] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    nonisolated static let maxDb = 12.0
    static var presets: [(id: String, name: String, bands: [Double])] { [
        ("flat", tr("Обычный"), [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), ("bass", tr("Бас"), [6, 5, 3.5, 1.5, 0, 0, 0, 0, 0, 0]),
        ("vocal", tr("Вокал"), [-2, -1, 0, 2, 3.5, 4, 3, 1, 0, -1]), ("rock", tr("Рок"), [4, 3, 1, -1, -2, 0, 2, 3, 4, 4]),
        ("edm", tr("Электро"), [5, 4, 2, 0, -2, 1, 0, 2, 4, 5]), ("acoustic", tr("Акустика"), [3, 2, 1, 1, 2, 2, 3, 3, 2, 1]),
        ("loud", tr("Громко"), [4, 3, 1, 0, 0, 0, 1, 2, 3, 3]),
    ] }
    var now: SoundSettings { didSet {
        let s = now
        Processor.shared.withLock { $0 = (version: $0.version + 1, settings: s) }
        UserDefaults.standard.set(try? JSONEncoder().encode(now), forKey: "sound")
        onChange()
    } }
    /// sound already decoded ahead is made again with the new settings
    @ObservationIgnored var onChange: () -> Void = {}
    private init() {
        var s = UserDefaults.standard.data(forKey: "sound").flatMap { try? JSONDecoder().decode(SoundSettings.self, from: $0) } ?? SoundSettings()
        if s.bands.count != 10 { s = SoundSettings() }
        now = s
        let saved = s
        Processor.shared.withLock { $0 = (version: 1, settings: saved) }
    }
}

private struct Biquad {
    var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    static func peaking(_ rate: Double, _ f: Double, _ db: Double) -> Biquad {
        let a = pow(10, db / 40), w = 2 * Double.pi * f / rate, alpha = sin(w) / 2.2, a0 = 1 + alpha / a
        return Biquad(b0: Float((1 + alpha * a) / a0), b1: Float(-2 * cos(w) / a0), b2: Float((1 - alpha * a) / a0), a1: Float(-2 * cos(w) / a0), a2: Float((1 - alpha / a) / a0))
    }
    static func lowShelf(_ rate: Double, _ f: Double, _ db: Double) -> Biquad {
        let a = pow(10, db / 40), w = 2 * Double.pi * f / rate, c = cos(w)
        let alpha = sin(w) / 2 * sqrt((a + 1 / a) * (1 / 0.9 - 1) + 2), sq = 2 * sqrt(a) * alpha
        let a0 = (a + 1) + (a - 1) * c + sq
        return Biquad(b0: Float(a * ((a + 1) - (a - 1) * c + sq) / a0), b1: Float(2 * a * ((a - 1) - (a + 1) * c) / a0), b2: Float(a * ((a + 1) - (a - 1) * c - sq) / a0),
                      a1: Float(-2 * ((a - 1) + (a + 1) * c) / a0), a2: Float(((a + 1) + (a - 1) * c - sq) / a0))
    }
}

/// Sits inside the player and changes the samples on their way out. Lives on the audio thread.
final class Processor {
    static let space = OSAllocatedUnfairLock<Float>(initialState: Float(min(100,max(0,UserDefaults.standard.integer(forKey:"roomMix"))))/100)
    private var echo = [Float]()
    private var taps = [Int]()
    private var head = [Int](repeating:0,count:8)
    private var stride = 0
    private var wet: Float = 0
    private func diffuse(_ x: Float, _ ch: Int) -> Float {
        let base = ch*stride
        var sum: Float = 0
        for k in 0..<4 {
            let pos = base+k*stride/4+head[ch]%taps[k]
            let tail = echo[pos]
            echo[pos] = x + tail*(0.69-Float(k)*0.047)
            sum += tail
        }
        head[ch] += 1
        return x*(1-0.35*wet)+sum*(0.15*wet)
    }
    static let shared = OSAllocatedUnfairLock<(version: Int, settings: SoundSettings)>(initialState: (0, SoundSettings()))
    private var rate = 44100.0
    private var built = -1
    private var on = false
    private var gain: Float = 1
    private var filters: [Biquad] = []
    private var memory = [Float](repeating: 0, count: 11 * 8 * 2)

    func prepare(_ format: AudioStreamBasicDescription) {
        rate = format.mSampleRate
        taps = [0.0297,0.0371,0.0411,0.0437].map { max(1,Int($0*min(384000,rate))) }
        stride = 4*taps[3]
        echo = [Float](repeating:0,count:8*stride)
        built = -1
        for i in memory.indices { memory[i] = 0 }
    }
    private func rebuild() {
        guard let now = Processor.shared.withLockIfAvailable({ $0 }), now.version != built else { return }
        built = now.version
        let s = now.settings
        gain = Float(min(2, max(1, s.boost)))
        filters = s.bass > 0.05 ? [.lowShelf(rate, 110, s.bass)] : []
        for (f, db) in zip(Sound.freqs, s.bands) where abs(db) > 0.05 && f < rate * 0.475 { filters.append(.peaking(rate, f, db)) }
        on = s.enabled && (gain > 1.001 || !filters.isEmpty)
    }
    func process(_ list: UnsafeMutableAudioBufferListPointer, _ frames: Int, watch: Bool = true) {
        rebuild()
        if let value = Processor.space.withLockIfAvailable({ $0 }) {
            if value == 0 && wet != 0 { for j in echo.indices { echo[j] = 0 } }
            wet = value
        }
        let reverb = wet > 0 && stride > 0
        if on || reverb {
            var channel = 0
            for b in list {
                let step = Int(b.mNumberChannels)
                guard let data = b.mData?.assumingMemoryBound(to: Float.self), step > 0 else { continue }
                for c in 0..<step where channel < 8 {
                    for (i, f) in filters.enumerated() where on {
                        let m = (i * 8 + channel) * 2
                        var z1 = memory[m], z2 = memory[m + 1]
                        for n in 0..<frames {
                            let x = data[n * step + c], y = f.b0 * x + z1
                            z1 = f.b1 * x - f.a1 * y + z2
                            z2 = f.b2 * x - f.a2 * y
                            data[n * step + c] = y
                        }
                        memory[m] = z1.isFinite ? z1 : 0; memory[m + 1] = z2.isFinite ? z2 : 0
                    }
                    // a soft limiter bends the peaks instead of cutting them
                    for n in 0..<frames {
                        var x = data[n * step + c] * (on ? gain : 1)
                        if reverb { x = diffuse(x.isFinite ? x : 0, channel) }
                        let a = abs(x)
                        if a > 0.85 { x = (0.85 + 0.15 * tanh((a - 0.85) / 0.15)) * (x < 0 ? -1 : 1) }
                        data[n * step + c] = x.isFinite ? x : 0
                    }
                    channel += 1
                }
            }
        }
        if watch { Pulse.feed(list, frames, rate) }
    }

    /// the mix of a player item with this processor in it; nil leaves the sound as it is
    static func mix(for track: AVAssetTrack) -> AVAudioMix? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: Unmanaged.passRetained(Processor()).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in Unmanaged<Processor>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in Unmanaged<Processor>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().prepare(format.pointee) },
            unprepare: { _ in },
            process: { tap, frames, _, list, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, list, flagsOut, nil, framesOut) == noErr else { return }
                Unmanaged<Processor>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().process(UnsafeMutableAudioBufferListPointer(list), framesOut.pointee)
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr, let tap else { return nil }
        let input = AVMutableAudioMixInputParameters(track: track)
        input.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [input]
        return mix
    }
}

/// What the music is doing: bass, middle, highs and 32 bands, 0...1 (AudioPulse.kt). The wave, the 3D
/// scene and the buttons move to it.
enum Pulse {
    struct Level { var bass: Float = 0, mid: Float = 0, high: Float = 0, kick: Float = 0, bands = [Float](repeating: 0, count: 32) }
    private struct Frame { var id = 0, bass: Float = 0, mid: Float = 0, high: Float = 0, bands = [Float](repeating: 0, count: 32) }
    /// off in the background: nobody looks
    nonisolated(unsafe) static var watched = true
    private static let latest = OSAllocatedUnfairLock(initialState: Frame())
    private static let n = 1024
    nonisolated(unsafe) private static var window = [Float](repeating: 0, count: n)
    nonisolated(unsafe) private static var re = [Float](repeating: 0, count: n)
    nonisolated(unsafe) private static var im = [Float](repeating: 0, count: n)
    nonisolated(unsafe) private static var filled = 0
    nonisolated(unsafe) private static var peak: Float = 0.05
    nonisolated(unsafe) private static var serial = 0
    private static let hann = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n - 1))) }
    private static let edges = (0...32).map { 30 * pow(16000.0 / 30, Double($0) / 32) }

    static var count: Int { serial }
    static func feed(_ list: UnsafeMutableAudioBufferListPointer, _ frames: Int, _ rate: Double) {
        guard watched, let first = list.first, let a = first.mData?.assumingMemoryBound(to: Float.self) else { return }
        let step = Int(max(1, first.mNumberChannels))
        let b = list.count > 1 ? list[1].mData?.assumingMemoryBound(to: Float.self) : nil
        for i in 0..<frames {
            window[filled] = b.map { (a[i * step] + $0[i * step]) / 2 } ?? a[i * step]
            filled += 1
            if filled == n {
                analyse(rate)
                for k in 0..<n / 2 { window[k] = window[k + n / 2] }
                filled = n / 2
            }
        }
    }
    /// 1024 mono samples that sound right now
    static func feed(_ samples: ArraySlice<Float>, _ rate: Double) {
        guard watched, samples.count == n else { return }
        for (i, v) in samples.enumerated() { window[i] = v }
        analyse(rate)
        filled = 0
    }
    private static func analyse(_ rate: Double) {
        for i in 0..<n { re[i] = window[i] * hann[i]; im[i] = 0 }
        fft()
        let bin = rate / Double(n)
        func energy(_ from: Double, _ to: Double) -> Float {
            let a = min(n / 2 - 1, max(1, Int(from / bin))), z = min(n / 2 - 1, max(a, Int(to / bin)))
            var s: Float = 0
            for i in a...z { s += (re[i] * re[i] + im[i] * im[i]).squareRoot() }
            return s / Float(z - a + 1)
        }
        var f = Frame()
        for k in 0..<32 { f.bands[k] = energy(edges[k], edges[k + 1]) }
        f.bass = energy(35, 140); f.mid = energy(300, 2000) * 1.6; f.high = energy(4000, 12000) * 3
        // quiet and loud songs both use the full range
        let loudest = max(f.bass, f.mid, f.bands.max() ?? 0)
        peak = max(peak * 0.995, loudest.isFinite ? loudest : 0, 0.02)
        func norm(_ v: Float) -> Float { let r = log(1 + 6 * max(0, v) / peak) / log(Float(7)); return r.isFinite ? min(1, max(0, r)) : 0 }
        f.bass = norm(f.bass); f.mid = norm(f.mid); f.high = norm(f.high)
        for k in 0..<32 { f.bands[k] = norm(f.bands[k] * (1 + Float(k) * 0.08)) }
        serial += 1
        f.id = serial
        _ = latest.withLockIfAvailable { $0 = f }
    }
    private static func fft() {
        var j = 0
        for i in 1..<n {
            var bit = n >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j ^= bit
            if i < j { re.swapAt(i, j); im.swapAt(i, j) }
        }
        var len = 2
        while len <= n {
            let angle = -2 * Double.pi / Double(len), wr = Float(cos(angle)), wi = Float(sin(angle)), half = len / 2
            for i in stride(from: 0, to: n, by: len) {
                var cr: Float = 1, ci: Float = 0
                for k in i..<i + half {
                    let ar = re[k + half] * cr - im[k + half] * ci, ai = re[k + half] * ci + im[k + half] * cr
                    re[k + half] = re[k] - ar; im[k + half] = im[k] - ai
                    re[k] += ar; im[k] += ai
                    (cr, ci) = (cr * wr - ci * wi, cr * wi + ci * wr)
                }
            }
            len <<= 1
        }
    }

    // ---------- the screen's side: rises fast, falls slowly

    /// Follows the sound softly. Everybody who draws has one of their own: they draw at different times and on different threads.
    struct Ear {
        private var level = Level(), read = 0.0, seen = 0, before: Float = 0
        mutating func listen() -> Level {
            let t = CACurrentMediaTime()
            guard t - read > 0.004 else { return level }
            let dt = Float(min(0.1, t - read))
            read = t
            let f = Pulse.latest.withLock { $0 }
            let fresh = f.id != seen
            seen = f.id
            func follow(_ cur: Float, _ target: Float, _ hold: Float) -> Float {
                let to = fresh ? target : cur * hold
                return min(1, max(0, cur + (to - cur) * min(1, dt * (to > cur ? 28 : 5))))
            }
            level.bass = follow(level.bass, f.bass, 0.97); level.mid = follow(level.mid, f.mid, 0.97); level.high = follow(level.high, f.high, 0.97)
            for k in 0..<32 { level.bands[k] = follow(level.bands[k], f.bands[k], 0.96) }
            let hit = fresh ? f.bass : level.bass
            if hit - before > 0.12, hit > 0.45 { level.kick = 1 }
            level.kick = max(0, level.kick - dt * 3.2)
            before = hit
            return level
        }
    }
    @MainActor private static var ear = Ear()
    @MainActor static var now: Level { ear.listen() }
}
