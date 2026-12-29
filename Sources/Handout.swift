import AVFoundation
import UIKit

/// A song as a file of its own, with its name, its artist and its cover inside: to send it to somebody or to put it into "Файлы".
/// Only the owner of the project has this, see `Store.handOut`.
enum Handout {
    private static let folder = URL.temporaryDirectory.appending(path: "handout")
    static func clean() { try? FileManager.default.removeItem(at: folder) }
    /// an empty place for the next file
    static func place() throws -> URL {
        let u = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    /// what a file may be called everywhere, also on Windows
    static func name(_ t: Track) -> String {
        let all = t.artist.isEmpty ? t.title : "\(t.artist) - \(t.title)"
        let kept = all.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)).joined(separator: " ")
        let one = kept.split(separator: " ").joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return one.isEmpty ? "Трек" : String(one.prefix(90))
    }
    static func make(_ t: Track, from source: URL, cover: Data?, in place: URL) async throws -> URL {
        let kind = source.pathExtension.lowercased(), named = place.appending(path: name(t))
        if kind == "mp3" {
            let to = named.appendingPathExtension("mp3")
            try (tag(t, cover) + bare(Data(contentsOf: source, options: .mappedIfSafe))).write(to: to)
            return to
        }
        // the sound itself is not touched: it only gets an ordinary box with a label on it
        if ["m4a", "mp4", "m4b"].contains(kind), let session = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPresetPassthrough) {
            let to = named.appendingPathExtension("m4a")
            session.metadata = labels(t, cover)
            do { try await session.export(to: to, as: .m4a); return to }
            catch is CancellationError { throw CancellationError() }
            catch { try? FileManager.default.removeItem(at: to) }
        }
        let to = named.appendingPathExtension(kind)
        try FileManager.default.copyItem(at: source, to: to)
        return to
    }
    private static func labels(_ t: Track, _ cover: Data?) -> [AVMetadataItem] {
        func item(_ id: AVMetadataIdentifier, _ value: NSCopying & NSObjectProtocol, _ type: CFString) -> AVMetadataItem {
            let i = AVMutableMetadataItem()
            i.identifier = id; i.value = value; i.dataType = type as String; i.extendedLanguageTag = "und"
            return i
        }
        var all = [item(.commonIdentifierTitle, t.title as NSString, kCMMetadataBaseDataType_UTF8), item(.commonIdentifierArtist, t.artist as NSString, kCMMetadataBaseDataType_UTF8)]
        if !t.albumTitle.isEmpty { all.append(item(.commonIdentifierAlbumName, t.albumTitle as NSString, kCMMetadataBaseDataType_UTF8)) }
        if let cover { all.append(item(.commonIdentifierArtwork, cover as NSData, kCMMetadataBaseDataType_JPEG)) }
        return all
    }

    // ---------- mp3: its label stands before the sound (ID3 2.3)

    private static func tag(_ t: Track, _ cover: Data?) -> Data {
        func size(_ n: Int, _ bits: Int) -> Data { Data([3, 2, 1, 0].map { UInt8(n >> ($0 * bits) & (1 << bits - 1)) }) }
        func frame(_ id: String, _ body: Data) -> Data { Data(id.utf8) + size(body.count, 8) + Data([0, 0]) + body }
        func text(_ id: String, _ s: String) -> Data { s.isEmpty ? Data() : frame(id, Data([1, 0xFF, 0xFE]) + (s.data(using: .utf16LittleEndian) ?? Data())) }
        var all = text("TIT2", t.title) + text("TPE1", t.artist) + text("TALB", t.albumTitle)
        if let cover { all += frame("APIC", Data([0]) + Data("image/jpeg".utf8) + Data([0, 3, 0]) + cover) }
        return Data("ID3".utf8) + Data([3, 0, 0]) + size(all.count, 7) + all
    }
    /// without the label it came with
    private static func bare(_ d: Data) -> Data {
        guard d.count > 10, d.prefix(3) == Data("ID3".utf8) else { return d }
        let h = [UInt8](d.prefix(10)), n = 10 + h[6...9].reduce(0) { $0 << 7 | Int($1 & 0x7F) } + (h[5] & 0x10 != 0 ? 10 : 0)
        return n < d.count ? d.dropFirst(n) : d
    }

    /// the system's own page: AirDrop, messengers, "Сохранить в Файлы"
    @MainActor static func show(_ file: URL) {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard var top = window?.rootViewController else { return clean() }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let page = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        page.popoverPresentationController?.sourceView = top.view
        page.completionWithItemsHandler = { _, _, _, _ in clean() }
        top.present(page, animated: true)
    }
}

extension Store {
    /// a song as a file to give away: for the owner of the project and nobody else
    func handOut(_ t: Track) {
        guard isOwner else { return say("Это может только владелец проекта") }
        guard !handing else { return say("Файл уже готовится") }
        handing = true
        say("Готовлю файл…")
        Task {
            let began = Date()
            defer { handing = false; loading[t.id] = nil }
            do {
                Handout.clean()
                let file = try await handout(t)
                // the page with the actions leaves first
                let rest = 0.7 - Date().timeIntervalSince(began)
                if rest > 0 { try await Task.sleep(for: .seconds(rest)) }
                guard isOwner else { return Handout.clean() }
                Handout.show(file)
            } catch { Handout.clean(); Log.add("handout \(t.id): \(error.localizedDescription)"); say("Не удалось подготовить файл. \(error.localizedDescription)") }
        }
    }
    func handout(_ t: Track) async throws -> URL {
        let place = try Handout.place()
        var source = Store.file(t.id, in: Store.music) ?? Store.file(t.id, in: Player.cache)
        if source == nil {
            let raw = try Handout.place()
            source = try await Engine.shared.download(t, to: raw, name: "sound") { [weak self] p in self?.loading[t.id] = p }
        }
        let cover = t.cover.isEmpty ? nil : await Images.shared.load(t.cover, 900)?.jpegData(compressionQuality: 0.88)
        return try await Handout.make(t, from: source!, cover: cover, in: place)
    }
}
