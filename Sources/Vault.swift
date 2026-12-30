import AVFoundation
import CryptoKit
import Foundation

/// Songs that are kept in the app lie here sealed: taken out of the phone they are only noise. The key is made on this phone,
/// lives in its keychain and never leaves it. A sealed song is opened piece by piece while it plays, nothing plain is written.
/// (An ordinary file exists only when the owner of the project makes one: Handout.swift.)
enum Vault {
    static let mark = "mef"
    private static let magic = Data("MEF1".utf8), head = 20, piece = 64 << 10, tag = 16
    private static let key: SymmetricKey = {
        if let k = Keychain.vault, let d = Data(base64Encoded: k), d.count == 32 { return SymmetricKey(data: d) }
        let k = SymmetricKey(size: .bits256)
        Keychain.vault = k.withUnsafeBytes { Data($0) }.base64EncodedString()
        return k
    }()
    static func sealed(_ u: URL) -> Bool { u.pathExtension == mark }
    private static func nonce(_ salt: Data, _ i: Int) throws -> AES.GCM.Nonce { try AES.GCM.Nonce(data: salt + withUnsafeBytes(of: UInt32(i).bigEndian) { Data($0) }) }

    /// takes the place of the plain file; what is half done is thrown away
    @discardableResult static func seal(_ plain: URL) throws -> URL {
        let to = plain.appendingPathExtension(mark), half = plain.appendingPathExtension("half"), files = FileManager.default
        let from = try FileHandle(forReadingFrom: plain)
        defer { try? from.close(); try? files.removeItem(at: half) }
        let total = try from.seekToEnd(); try from.seek(toOffset: 0)
        var salt = Data(count: 8); _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 8, $0.baseAddress!) }
        let top = magic + salt + withUnsafeBytes(of: total.bigEndian) { Data($0) }
        files.createFile(atPath: half.path(percentEncoded: false), contents: top, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        let out = try FileHandle(forWritingTo: half)
        try out.seekToEnd()
        var i = 0
        while let part = try from.read(upToCount: piece), !part.isEmpty {
            let b = try AES.GCM.seal(part, using: key, nonce: nonce(salt, i), authenticating: top)
            try out.write(contentsOf: b.ciphertext + b.tag)
            i += 1
        }
        try out.close()
        // it is believed only after it has been opened once
        guard try Reader(half).read(0..<min(Int(total), 4096)) == Data(contentsOf: plain, options: .mappedIfSafe).prefix(4096) else { throw APIError(message: tr("Не получилось сохранить")) }
        try? files.removeItem(at: to)
        try files.moveItem(at: half, to: to)
        try files.removeItem(at: plain)
        return to
    }

    final class Reader {
        let total: Int
        private let file: FileHandle, top: Data, salt: Data
        private var last: (i: Int, data: Data)?
        init(_ u: URL) throws {
            file = try FileHandle(forReadingFrom: u)
            guard let h = try file.read(upToCount: Vault.head), h.count == Vault.head, h.prefix(4) == Vault.magic else { throw APIError(message: tr("Файл повреждён")) }
            top = h; salt = h.subdata(in: 4..<12)
            total = Int(h.subdata(in: 12..<20).reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        }
        deinit { try? file.close() }
        private func part(_ i: Int) throws -> Data {
            if let last, last.i == i { return last.data }
            try file.seek(toOffset: UInt64(Vault.head + i * (Vault.piece + Vault.tag)))
            guard let raw = try file.read(upToCount: Vault.piece + Vault.tag), raw.count > Vault.tag else { throw APIError(message: tr("Файл повреждён")) }
            let d = try AES.GCM.open(.init(nonce: Vault.nonce(salt, i), ciphertext: raw.prefix(raw.count - Vault.tag), tag: raw.suffix(Vault.tag)), using: Vault.key, authenticating: top)
            last = (i, d)
            return d
        }
        func read(_ range: Range<Int>) throws -> Data {
            let r = range.clamped(to: 0..<total)
            var out = Data(capacity: r.count), at = r.lowerBound
            while at < r.upperBound {
                let i = at / Vault.piece, d = try part(i), from = at - i * Vault.piece, to = min(d.count, r.upperBound - i * Vault.piece)
                guard to > from else { break }
                out.append(d.subdata(in: from..<to))
                at += to - from
            }
            return out
        }
    }

    /// what iOS's player reads: a plain file as it is, a sealed one through here
    static func asset(_ u: URL) -> AVURLAsset {
        guard sealed(u), let door = try? Door(u) else { return AVURLAsset(url: u) }
        let a = AVURLAsset(url: URL(string: "mef-vault://song/\(u.deletingPathExtension().lastPathComponent)")!)
        a.resourceLoader.setDelegate(door, queue: door.queue)
        // the asset itself does not hold it
        objc_setAssociatedObject(a, &Door.held, door, .OBJC_ASSOCIATION_RETAIN)
        return a
    }
    private final class Door: NSObject, AVAssetResourceLoaderDelegate {
        nonisolated(unsafe) static var held = 0
        let queue = DispatchQueue(label: "vault", qos: .userInitiated)
        private let reader: Reader, mp3: Bool
        init(_ u: URL) throws { reader = try Reader(u); mp3 = u.deletingPathExtension().pathExtension == "mp3" }
        func resourceLoader(_ loader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
            if let info = request.contentInformationRequest {
                info.contentType = (mp3 ? AVFileType.mp3 : .m4a).rawValue
                info.contentLength = Int64(reader.total)
                info.isByteRangeAccessSupported = true
            }
            guard let d = request.dataRequest else { request.finishLoading(); return true }
            let to = d.requestsAllDataToEndOfResource ? reader.total : min(reader.total, Int(d.requestedOffset) + d.requestedLength)
            do {
                while Int(d.currentOffset) < to, !request.isCancelled {
                    let at = Int(d.currentOffset), part = try reader.read(at..<min(to, at + 256 << 10))
                    if part.isEmpty { break }
                    d.respond(with: part)
                }
                request.finishLoading()
            } catch { request.finishLoading(with: error) }
            return true
        }
    }

    /// For what can only read a plain file: it is there while `work` runs and is gone after it.
    static func use<T>(_ u: URL, _ work: (URL) async throws -> T) async throws -> T {
        guard sealed(u) else { return try await work(u) }
        let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), name = u.deletingPathExtension().lastPathComponent
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let to = place.appending(path: name), r = try Reader(u)
        try r.read(0..<r.total).write(to: to, options: .completeFileProtectionUntilFirstUserAuthentication)
        return try await work(to)
    }
}
