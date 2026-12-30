import AVFoundation

/// A track that plays while it downloads. Pieces land in a file, and the piece somebody waits for comes before
/// the others. Flow.swift reads YouTube's sound from here; iOS's own player gets SoundCloud's mp3 the same way.
/// A whole track moves to the cache.
final class Stream: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    typealias Read = @Sendable (Range<Int>) async throws -> Data
    enum Goal: Int { case start, whole }
    let total: Int, target: URL
    private let read: Read
    private let work = DispatchQueue(label: "stream", qos: .userInitiated)
    private let part: URL
    private var handle: FileHandle?
    // all below lives on `work`
    private var have = IndexSet()
    private var requests: [AVAssetResourceLoadingRequest] = []
    private var goal = Goal.start
    private var loop: Task<Void, Never>?
    private var fetching = 0..<0
    private var round = 0
    /// where the listener is: the rest arrives from there on
    private var cursor = 0
    private var closed = false
    private var waiters: [CheckedContinuation<URL, Error>] = []
    private var wants: [(range: Range<Int>, give: CheckedContinuation<Data, Error>)] = []
    /// enough to begin: about ten seconds of sound
    static let first = 176 << 10

    init(total: Int, target: URL, seed: Data = Data(), read: @escaping Read) throws {
        self.total = total; self.target = target; self.read = read
        part = target.deletingPathExtension().appendingPathExtension(UUID().uuidString.prefix(6) + ".part")
        FileManager.default.createFile(atPath: part.path(percentEncoded: false), contents: nil, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        handle = try FileHandle(forUpdating: part)
        super.init()
        if !seed.isEmpty { try handle?.write(contentsOf: seed); have.insert(integersIn: 0..<min(seed.count, total)) }
    }
    deinit { try? handle?.close(); try? FileManager.default.removeItem(at: part) }

    func item() -> AVURLAsset {
        let asset = AVURLAsset(url: URL(string: "mef-stream://track/\(target.lastPathComponent)")!)
        asset.resourceLoader.setDelegate(self, queue: work)
        return asset
    }
    /// `.start` takes only the first piece, `.whole` everything
    func want(_ goal: Goal) { work.async { [self] in if goal.rawValue > self.goal.rawValue { self.goal = goal }; run() } }
    func close() {
        work.async { [self] in
            closed = true
            loop?.cancel()
            requests.forEach { $0.finishLoading(with: CancellationError()) }
            requests = []
            fail(CancellationError())
        }
    }
    private func fail(_ error: Error) {
        waiters.forEach { $0.resume(throwing: error) }
        waiters = []
        wants.forEach { $0.give.resume(throwing: error) }
        wants = []
    }
    /// bytes, as soon as they are here
    func bytes(_ range: Range<Int>) async throws -> Data {
        let range = range.clamped(to: 0..<total)
        return try await withCheckedThrowingContinuation { c in
            work.async { [self] in
                if closed { return c.resume(throwing: CancellationError()) }
                wants.append((range, c))
                cursor = range.lowerBound
                answer()
                if !wants.isEmpty, loop != nil, !(fetching.lowerBound..<fetching.upperBound + (256 << 10)).contains(range.lowerBound) { loop?.cancel(); loop = nil; round += 1 }
                run()
            }
        }
    }
    private func piece(_ range: Range<Int>) -> Data? {
        guard have.contains(integersIn: range), let handle, (try? handle.seek(toOffset: UInt64(range.lowerBound))) != nil,
              let data = try? handle.read(upToCount: range.count), data.count == range.count else { return nil }
        return data
    }
    /// the finished file
    func file() async throws -> URL {
        try await withCheckedThrowingContinuation { c in
            work.async { [self] in
                if whole { c.resume(returning: target) } else if closed { c.resume(throwing: CancellationError()) }
                else { waiters.append(c); goal = .whole; run() }
            }
        }
    }
    /// how much is here, 0...1
    func share() async -> Double { await withCheckedContinuation { c in work.async { [self] in c.resume(returning: Double(have.count) / Double(max(1, total))) } } }
    private var whole: Bool { have.contains(integersIn: 0..<total) }

    // ---------- what the player asks

    func resourceLoader(_ loader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        if let info = request.contentInformationRequest {
            info.contentType = (target.pathExtension == "mp3" ? AVFileType.mp3 : .m4a).rawValue
            info.contentLength = Int64(total)
            info.isByteRangeAccessSupported = true
        }
        requests.append(request)
        answer()
        run()
        return true
    }
    func resourceLoader(_ loader: AVAssetResourceLoader, didCancel request: AVAssetResourceLoadingRequest) { requests.removeAll { $0 === request } }

    private func end(_ d: AVAssetResourceLoadingDataRequest) -> Int { d.requestsAllDataToEndOfResource ? total : min(total, Int(d.requestedOffset) + d.requestedLength) }
    private func answer() {
        wants.removeAll { want in
            guard let data = want.range.isEmpty ? Data() : piece(want.range) else { return false }
            want.give.resume(returning: data)
            return true
        }
        requests.removeAll { request in
            guard !request.isCancelled, let d = request.dataRequest else { if !request.isFinished { request.finishLoading() }; return true }
            let to = end(d)
            while Int(d.currentOffset) < to {
                let at = Int(d.currentOffset)
                guard let range = have.rangeView(of: at..<to).first, range.lowerBound == at else { return false }
                let n = min(range.count, 256 << 10)
                guard let handle, (try? handle.seek(toOffset: UInt64(at))) != nil, let data = try? handle.read(upToCount: n), !data.isEmpty else { return false }
                d.respond(with: data)
            }
            request.finishLoading()
            return true
        }
    }

    // ---------- what is fetched next

    private func next() -> Range<Int>? {
        // the newest first: after a jump the player waits for the new place
        if let want = wants.last { return gap(from: want.range.lowerBound, size: max(128 << 10, want.range.count)) }
        for request in requests.reversed() {
            guard let d = request.dataRequest else { continue }
            let at = Int(d.currentOffset), to = end(d)
            if at < to { return gap(from: at, size: 128 << 10) }
        }
        if goal == .start { return have.contains(integersIn: 0..<min(total, Stream.first)) ? nil : gap(from: 0, size: Stream.first) }
        // a slow network still gets its pieces often, a fast one does not waste time on many small requests
        if whole { return nil }
        let size = min(1 << 20, max(256 << 10, have.count))
        return gap(from: cursor, size: size) ?? gap(from: 0, size: size)
    }
    private func gap(from: Int, size: Int) -> Range<Int>? {
        guard from < total else { return nil }
        var missing = IndexSet(integersIn: from..<total)
        missing.subtract(have)
        guard let range = missing.rangeView.first else { return nil }
        return range.lowerBound..<min(range.upperBound, range.lowerBound + size)
    }
    private func run() {
        guard loop == nil, !closed, let range = next() else { return }
        fetching = range
        let round = round
        loop = Task { [weak self, read] in
            var data: Data?, failure: Error?
            // a tunnel or a lift: about half a minute of patience
            for attempt in 0..<12 {
                if attempt > 0 { try? await Task.sleep(for: .seconds(min(3, Double(attempt) * 0.7))) }
                if Task.isCancelled { return }
                do { data = try await read(range); break } catch { failure = error }
            }
            guard let self else { return }
            let got = data, error = failure
            self.work.async { if self.round == round { self.landed(range, got, error) } }
        }
    }
    private func landed(_ range: Range<Int>, _ data: Data?, _ failure: Error?) {
        loop = nil
        guard !closed else { return }
        guard let data, !data.isEmpty else {
            let error = failure ?? APIError(message: tr("Загрузка оборвалась"))
            Log.add("stream at \(range.lowerBound): \(error.localizedDescription)")
            requests.forEach { $0.finishLoading(with: error) }
            requests = []
            fail(error)
            goal = .start
            return
        }
        do {
            try handle?.seek(toOffset: UInt64(range.lowerBound))
            try handle?.write(contentsOf: data)
        } catch { Log.add("stream write: \(error.localizedDescription)"); return }
        have.insert(integersIn: range.lowerBound..<min(total, range.lowerBound + data.count))
        answer()
        if whole { finish() } else { run() }
    }
    private func finish() {
        // the open file keeps working for the player under its new name
        try? FileManager.default.removeItem(at: target)
        do { try FileManager.default.moveItem(at: part, to: target) } catch { Log.add("stream move: \(error.localizedDescription)") }
        waiters.forEach { $0.resume(returning: target) }
        waiters = []
    }
}
