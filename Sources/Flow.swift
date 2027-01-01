import AVFoundation
import os

/// YouTube's sound file: an index at the front, then parts of about ten seconds. iOS's own player reads such a
/// file to its end before the first sound, so the parts are taken out here and decoded one after another.
struct Parts {
    struct Part { var at: Int, size: Int, start: Int, frames: Int }
    var rate = 44100.0, channels = 2, frames = 1024, cookie = Data(), list: [Part] = [], front = 0
    var seconds: Double { Double((list.last.map { $0.start + $0.frames }) ?? 0) / rate }

    static func u32(_ d: Data, _ i: Int) -> Int { i + 4 <= d.count ? d.withUnsafeBytes { Int(UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: i, as: UInt32.self))) } : 0 }
    static func u16(_ d: Data, _ i: Int) -> Int { i + 2 <= d.count ? Int(d[d.startIndex + i]) << 8 | Int(d[d.startIndex + i + 1]) : 0 }
    static func boxes(_ d: Data, _ from: Int, _ to: Int) -> [(name: String, at: Int, body: Int, end: Int)] {
        var out: [(String, Int, Int, Int)] = [], i = from
        while i + 8 <= to {
            let n = u32(d, i), name = String(decoding: d[(d.startIndex + i + 4)..<(d.startIndex + i + 8)], as: UTF8.self)
            guard n >= 8 else { break }
            out.append((name, i, i + 8, i + n))
            i += n
        }
        return out.map { (name: $0.0, at: $0.1, body: $0.2, end: $0.3) }
    }

    /// nil when the file is something else than AAC-LC in parts: it is then played the old way, whole
    init?(head raw: Data) {
        let d = Data(raw)
        let top = Parts.boxes(d, 0, d.count)
        guard let moov = top.first(where: { $0.name == "moov" }), let sidx = top.first(where: { $0.name == "sidx" }), sidx.end <= d.count else { return nil }
        func find(_ path: [String], _ from: Int, _ to: Int) -> (name: String, at: Int, body: Int, end: Int)? {
            guard let b = Parts.boxes(d, from, to).first(where: { $0.name == path[0] }) else { return nil }
            return path.count == 1 ? b : find(Array(path.dropFirst()), b.body, b.end)
        }
        guard let stsd = find(["trak", "mdia", "minf", "stbl", "stsd"], moov.body, moov.end),
              let mp4a = Parts.boxes(d, stsd.body + 8, stsd.end).first(where: { $0.name == "mp4a" }),
              let esds = Parts.boxes(d, mp4a.body + 28, mp4a.end).first(where: { $0.name == "esds" }) else { return nil }
        channels = Parts.u16(d, mp4a.body + 16)
        rate = Double(Parts.u16(d, mp4a.body + 24))
        cookie = d.subdata(in: esds.body + 4..<esds.end)
        guard let config = Parts.config(cookie), config.type == 2, (1...2).contains(channels), rate > 0 else { return nil }
        // the index: version, reference id, time scale, then sizes and lengths
        let long = d[sidx.body] == 1, scale = Double(Parts.u32(d, sidx.body + 8)), base = sidx.body + (long ? 28 : 20)
        let first = long ? Parts.u32(d, sidx.body + 24) : Parts.u32(d, sidx.body + 16)
        var at = sidx.end + first, start = 0.0
        for i in 0..<Parts.u16(d, base + 2) {
            let e = base + 4 + i * 12, size = Parts.u32(d, e) & 0x7FFF_FFFF, length = Double(Parts.u32(d, e + 4)) / scale * rate
            list.append(Part(at: at, size: size, start: Int(start.rounded()), frames: Int(length.rounded())))
            at += size; start += length
        }
        front = sidx.at
        if list.isEmpty { return nil }
    }
    /// the decoder's own settings inside the descriptor
    private static func config(_ d: Data) -> (type: Int, rate: Int)? {
        let b = [UInt8](d)
        var i = 0
        while i + 2 < b.count {
            let tag = b[i]
            var j = i + 1, n = 0
            while j < b.count { n = n << 7 | Int(b[j] & 0x7F); j += 1; if b[j - 1] & 0x80 == 0 { break } }
            switch tag {
            case 3: i = j + 3
            case 4: i = j + 13
            case 5: return j < b.count ? (Int(b[j] >> 3), 0) : nil
            default: i = j + n
            }
        }
        return nil
    }
    /// where every packet of a part lies in the file
    static func packets(_ moof: Data, at: Int) -> [Range<Int>]? {
        let d = Data(moof)
        guard let traf = boxes(d, 8, d.count).first(where: { $0.name == "traf" }) else { return nil }
        let inside = boxes(d, traf.body, traf.end)
        guard let tfhd = inside.first(where: { $0.name == "tfhd" }) else { return nil }
        let hf = u32(d, tfhd.body) & 0xFFFFFF
        var i = tfhd.body + 8
        if hf & 1 != 0 { i += 8 }
        if hf & 2 != 0 { i += 4 }
        if hf & 8 != 0 { i += 4 }
        let same = hf & 0x10 != 0 ? u32(d, i) : 0
        var out: [Range<Int>] = []
        for trun in inside where trun.name == "trun" {
            let f = u32(d, trun.body) & 0xFFFFFF, count = u32(d, trun.body + 4)
            var i = trun.body + 8, place = at + d.count + 8
            if f & 1 != 0 { place = at + u32(d, i); i += 4 }
            if f & 4 != 0 { i += 4 }
            for _ in 0..<count {
                if f & 0x100 != 0 { i += 4 }
                var size = same
                if f & 0x200 != 0 { size = u32(d, i); i += 4 }
                if f & 0x400 != 0 { i += 4 }
                if f & 0x800 != 0 { i += 4 }
                out.append(place..<place + size)
                place += size
            }
        }
        return out
    }
}

/// Turns packets into sound with the equalizer in it. Used by one task at a time.
private final class Decoder {
    private let from: AVAudioFormat, to: AVAudioFormat, converter: AVAudioConverter, processor = Processor()
    init?(_ p: Parts) {
        var a = AudioStreamBasicDescription(mSampleRate: p.rate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1024, mBytesPerFrame: 0,
                                            mChannelsPerFrame: UInt32(p.channels), mBitsPerChannel: 0, mReserved: 0)
        guard let from = AVAudioFormat(streamDescription: &a), let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: p.rate, channels: AVAudioChannelCount(p.channels), interleaved: true),
              let c = AVAudioConverter(from: from, to: to) else { return nil }
        c.magicCookie = p.cookie
        self.from = from; self.to = to; converter = c
        processor.prepare(to.streamDescription.pointee)
    }
    func decode(_ data: Data, _ packets: [Range<Int>]) throws -> AVAudioPCMBuffer {
        let base = packets[0].lowerBound, input = AVAudioCompressedBuffer(format: from, packetCapacity: AVAudioPacketCount(packets.count), maximumPacketSize: packets.map(\.count).max() ?? 1)
        data.copyBytes(to: input.data.assumingMemoryBound(to: UInt8.self), count: data.count)
        input.byteLength = UInt32(data.count)
        input.packetCount = AVAudioPacketCount(packets.count)
        for (i, p) in packets.enumerated() { input.packetDescriptions?[i] = AudioStreamPacketDescription(mStartOffset: Int64(p.lowerBound - base), mVariableFramesInPacket: 0, mDataByteSize: UInt32(p.count)) }
        guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount((packets.count + 3) * 1024)) else { throw APIError(message: tr("Нет памяти для звука")) }
        var given = false, error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return input
        }
        if let error { throw error }
        return out
    }
    func shape(_ b: AVAudioPCMBuffer) { processor.process(UnsafeMutableAudioBufferListPointer(b.mutableAudioBufferList), Int(b.frameLength), watch: false) }
    func sample(_ b: AVAudioPCMBuffer, at time: CMTime) throws -> CMSampleBuffer {
        var out: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(to.sampleRate)), presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var status = CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: to.formatDescription,
                                          sampleCount: CMItemCount(b.frameLength), sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &out)
        guard status == noErr, let out else { throw APIError(status: Int(status), message: tr("Звук не собрался (\(status))")) }
        status = CMSampleBufferSetDataBufferFromAudioBufferList(out, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: b.audioBufferList)
        guard status == noErr else { throw APIError(status: Int(status), message: tr("Звук не собрался (\(status))")) }
        return out
    }
}

/// Plays a track while its pieces arrive.
@MainActor final class Flow {
    let stream: Stream, parts: Parts
    /// the music waits for the network
    private(set) var waiting = true
    var onWait: (Bool) -> Void = { _ in }
    var onTick: () -> Void = {}
    var onEnd: () -> Void = {}
    var onFail: (Error) -> Void = { _ in }
    var volume: Float = 1 { didSet { renderer.volume = volume } }
    var time: Double { let t = clock.currentTime().seconds; return t.isFinite ? t : 0 }
    var sounding: Bool { clock.rate > 0 }
    private let clock = AVSampleBufferRenderSynchronizer()
    private let renderer = AVSampleBufferAudioRenderer()
    private var wanted = false
    private var pump: Task<Void, Never>?
    private var again: Task<Void, Never>?
    private var ready = 0.0
    private var done = false
    private var over = false
    private var ticks: [Any] = []
    private var watch: [NSObjectProtocol] = []
    /// where a song that is over is put away
    private static let away = DispatchQueue(label: "away", qos: .userInitiated)
    /// what sounds now, for the wave and the 3D scene
    private let heard = OSAllocatedUnfairLock(initialState: (from: 0, samples: [Float]()))

    init(_ stream: Stream) async throws {
        self.stream = stream
        let head = try await stream.bytes(0..<min(stream.total, 65536))
        guard let parts = Parts(head: head) else { throw APIError(message: tr("Другой формат")) }
        self.parts = parts
        let clock = clock, renderer = renderer
        // these three wait for iOS's sound service: not on the screen's thread
        await Task.detached(priority: .userInitiated) {
            clock.delaysRateChangeUntilHasSufficientMediaData = false
            renderer.audioTimePitchAlgorithm = .timeDomain
            clock.addRenderer(renderer)
        }.value
        ticks.append(clock.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } })
        let heard = heard, rate = parts.rate
        ticks.append(clock.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: DispatchQueue(label: "pulse")) { t in
            guard Pulse.watched else { return }
            let at = Int(t.seconds * rate)
            let now = heard.withLock { h -> ArraySlice<Float>? in let i = at - h.from; return i >= 0 && i + 1024 <= h.samples.count ? h.samples[i..<i + 1024] : nil }
            if let now { Pulse.feed(now, rate) }
        })
        // iOS throws the prepared sound away when headphones come or go
        watch.append(NotificationCenter.default.addObserver(forName: .AVSampleBufferAudioRendererWasFlushedAutomatically, object: renderer, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { self.seek(self.time) } }
        })
    }
    func close() {
        pump?.cancel(); again?.cancel()
        clock.rate = 0
        watch.forEach(NotificationCenter.default.removeObserver)
        let clock = clock, renderer = renderer, old = ticks
        ticks = []
        Flow.away.async { old.forEach(clock.removeTimeObserver); renderer.flush() }
    }

    func play() { wanted = true; if over { seek(0) } else if !waiting { clock.rate = speed } }
    func pause() { wanted = false; clock.rate = 0 }
    /// a touch faster or slower, in the same key
    func tone(_ linked: Bool) { renderer.audioTimePitchAlgorithm = linked ? .varispeed : .timeDomain }
    func pace(_ v: Float) { speed = v; if clock.rate > 0 { clock.rate = v } }
    private var speed: Float = 1
    func seek(_ to: Double) {
        let to = min(max(0, to), max(0, parts.seconds - 0.2))
        pump?.cancel()
        renderer.flush()
        clock.setRate(0, time: CMTime(seconds: to, preferredTimescale: 44100))
        done = false; over = false; ready = to
        hold(true)
        run(from: to)
    }
    /// joins the common clock of a room without a break: a little ahead or behind is mended in place
    func join(_ at: Double) {
        let ahead = at - time
        if waiting { return }
        if ahead > 0, ahead < ready - time - 0.3 { clock.setRate(wanted ? speed : 0, time: CMTime(seconds: at, preferredTimescale: 44100)) }
        else if ahead < 0, ahead > -4 {
            clock.rate = 0
            again?.cancel()
            again = Task { try? await Task.sleep(for: .seconds(-ahead)); if !Task.isCancelled, wanted, !waiting { clock.rate = speed } }
        } else { seek(ahead > 0 ? at + 0.7 : at) }
    }
    /// the equalizer moved: what is prepared is made again
    func remake() {
        guard !done || ready > time else { return }
        again?.cancel()
        again = Task { try? await Task.sleep(for: .milliseconds(140)); if !Task.isCancelled { seek(time) } }
    }

    private func hold(_ on: Bool) {
        guard waiting != on else { return }
        waiting = on
        clock.rate = !on && wanted ? speed : 0
        onWait(on)
    }
    private func tick() {
        let t = time
        if renderer.status == .failed { let e = renderer.error ?? APIError(message: tr("Звук остановился")); pause(); onFail(e); return }
        if done, !over, t >= ready - 0.04 { over = true; clock.rate = 0; onEnd(); return }
        if !done, !waiting, t > ready - 0.06 { hold(true) }
        onTick()
    }
    private func landed(_ until: Double, last: Bool) {
        ready = max(ready, until)
        done = last
        if waiting, last || ready - time > 0.45 { hold(false) }
    }

    private func run(from start: Double) {
        let stream = stream, parts = parts, renderer = renderer, clock = clock, heard = heard
        heard.withLock { $0 = (Int(start * parts.rate), []) }
        pump = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                guard let decoder = Decoder(parts) else { throw APIError(message: tr("Нет декодера")) }
                let wanted = Int(start * parts.rate)
                var index = parts.list.lastIndex { $0.start <= wanted } ?? 0
                // one packet earlier warms the decoder up
                var skip = max(0, (wanted - parts.list[index].start) / 1024 - 1), stamp = -1
                while index < parts.list.count {
                    let part = parts.list[index]
                    let front = try await stream.bytes(part.at..<part.at + 8)
                    let moof = try await stream.bytes(part.at..<part.at + Parts.u32(front, 0))
                    guard let packets = Parts.packets(moof, at: part.at), !packets.isEmpty else { throw APIError(message: tr("Кусок не читается")) }
                    if stamp < 0 { stamp = part.start + min(skip, packets.count) * 1024 }
                    var i = min(skip, packets.count)
                    skip = 0
                    while i < packets.count {
                        // two seconds ahead are enough, and the equalizer answers quickly
                        while Double(stamp) / parts.rate - clock.currentTime().seconds > 2.2 { try await Task.sleep(for: .milliseconds(80)) }
                        try Task.checkCancellation()
                        let some = Array(packets[i..<min(packets.count, i + 12)])
                        i += some.count
                        let data = try await stream.bytes(some[0].lowerBound..<some[some.count - 1].upperBound)
                        let sound = try decoder.decode(data, some), n = Int(sound.frameLength)
                        if n == 0 { continue }
                        heard.withLock { h in
                            let p = sound.floatChannelData![0], c = parts.channels
                            if h.samples.isEmpty { h.from = stamp }
                            for k in 0..<n { h.samples.append(c == 2 ? (p[k * 2] + p[k * 2 + 1]) / 2 : p[k]) }
                            let old = h.samples.count - Int(parts.rate * 4)
                            if old > 0 { h.samples.removeFirst(old); h.from += old }
                        }
                        decoder.shape(sound)
                        try Task.checkCancellation()
                        renderer.enqueue(try decoder.sample(sound, at: CMTime(value: CMTimeValue(stamp), timescale: CMTimeScale(parts.rate))))
                        stamp += n
                        let until = Double(stamp) / parts.rate, last = index == parts.list.count - 1 && i >= packets.count
                        await self?.landed(until, last: last)
                    }
                    index += 1
                }
            } catch is CancellationError {} catch { if !Task.isCancelled { await self?.stop(error) } }
        }
    }
    private func stop(_ error: Error) { pause(); onFail(error) }
}
