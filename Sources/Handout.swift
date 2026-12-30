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
        return one.isEmpty ? tr("Трек") : String(one.prefix(90))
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
    @MainActor static func show(_ files: [URL]) {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard var top = window?.rootViewController else { return clean() }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let page = UIActivityViewController(activityItems: files, applicationActivities: nil)
        page.popoverPresentationController?.sourceView = top.view
        page.completionWithItemsHandler = { _, _, _, _ in clean() }
        top.present(page, animated: true)
    }
}

extension Store {
    /// Songs as files to give away: for the owner of the project and nobody else. The server is asked every time, by the
    /// key of the account that is signed in; without its yes nothing is made.
    func handOut(_ t: Track) { handOut([t]) }
    func handOut(_ list: [Track]) {
        guard isOwner else { return say(tr("Это может только владелец проекта")) }
        guard !handing else { return say(tr("Файлы уже готовятся")) }
        let list = list.filter { !Silence.shared.pale($0) }
        guard !list.isEmpty else { return }
        handing = true
        say(list.count == 1 ? tr("Готовлю файл…") : tr("Готовлю файлы: \(list.count)"))
        Task {
            let began = Date(), pass = Pass()
            var files: [URL] = [], failed = 0
            defer { handing = false; list.forEach { loading[$0.id] = nil }; pass.end() }
            do {
                Handout.clean()
                #if !targetEnvironment(simulator)
                guard try await API.shared.post("me/handout")["ok"].bool else { throw APIError(message: tr("Сервер не подтвердил, что это ты")) }
                #endif
                for (i, t) in list.enumerated() {
                    pass.renew()
                    if i > 0, i % 10 == 0 { say(tr("Готово \(i) из \(list.count)")) }
                    do { files.append(try await handout(t)) }
                    catch let e where !(e is CancellationError) { if list.count == 1 { throw e }; failed += 1; Log.add("handout \(t.id): \(e.localizedDescription)"); Silence.shared.add(t, e, quiet: true) }
                    loading[t.id] = nil
                }
                guard isOwner, !files.isEmpty else { return Handout.clean() }
                // the page with the actions leaves first
                let rest = 0.7 - Date().timeIntervalSince(began)
                if rest > 0 { try await Task.sleep(for: .seconds(rest)) }
                if failed > 0 { say(tr("Не получилось: \(failed), остальные готовы")) }
                Handout.show(files)
            } catch { Handout.clean(); Log.add("handout: \(error.localizedDescription)"); say((error as? APIError)?.status == 403 ? tr("Это может только владелец проекта") : tr("Не удалось подготовить файл. Попробуй ещё раз")) }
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
        return try await Vault.use(source!) { try await Handout.make(t, from: $0, cover: cover, in: place) }
    }
}
