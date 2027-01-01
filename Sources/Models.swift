import CryptoKit
import Foundation

/// Lenient reading of the api's answers: a missing field is an empty value, never a crash.
struct JSON {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }
    static func parse(_ data: Data) -> JSON { JSON(try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) }
    subscript(_ key: String) -> JSON { JSON((raw as? [String: Any])?[key]) }
    var list: [JSON] { (raw as? [Any])?.map { JSON($0) } ?? [] }
    var str: String { (raw as? String) ?? (raw as? NSNumber)?.stringValue ?? "" }
    var int: Int { (raw as? NSNumber)?.intValue ?? Int(raw as? String ?? "") ?? 0 }
    var bool: Bool { (raw as? NSNumber)?.boolValue ?? false }
    var exists: Bool { raw != nil }
}

struct Track: Identifiable, Hashable, Codable {
    var id: String
    var title = ""
    var artist = ""
    var artistId = ""
    var albumId = ""
    var albumTitle = ""
    var cover = ""
    var durationMs = 0
    var explicit = false

    init?(_ o: JSON) {
        id = o["id"].str
        if id.isEmpty { return nil }
        title = o["title"].str; artist = o["artist"].str; artistId = o["artistId"].str
        albumId = o["albumId"].str; albumTitle = o["albumTitle"].str; cover = o["cover"].str
        durationMs = o["durationMs"].int; explicit = o["explicit"].bool
    }
    init(local id: String, title: String, artist: String, cover: String, durationMs: Int) {
        self.id = id; self.title = title; self.artist = artist; self.cover = cover; self.durationMs = durationMs
    }
    /// a file from this phone: the server knows nothing about it
    var isLocal: Bool { id.hasPrefix("local-") }
    var body: [String: Any] {
        ["id": id, "title": title, "artist": artist, "artistId": artistId, "albumId": albumId,
         "albumTitle": albumTitle, "cover": cover, "durationMs": durationMs, "explicit": explicit]
    }
    static func list(_ o: JSON) -> [Track] {
        var seen = Set<String>()
        return o.list.compactMap { Track($0) }.filter { seen.insert($0.id).inserted }
    }
}

struct Album: Identifiable, Hashable {
    var id: String, title: String, artist: String, cover: String, year: Int
    var tracks: [Track] = []
    init?(_ o: JSON) {
        id = o["id"].str
        if id.isEmpty { return nil }
        title = o["title"].str; artist = o["artist"].str; cover = o["cover"].str; year = o["year"].int
        tracks = Track.list(o["tracks"])
    }
    init(id: String, title: String = "") { self.id = id; self.title = title; artist = ""; cover = ""; year = 0 }
}

struct Playlist: Identifiable, Hashable {
    var id: String, title: String, cover: String, count: Int, mine: Bool
    var tracks: [Track] = []
    /// private, link or public; empty while an old answer is shown
    var visibility = "", saved = false, link = ""
    /// one's own, or a friend's that was taken: it is filled together. `yours`: the songs this person has put into it.
    var canRename = false, canAdd = false, yours: Set<String> = []
    /// who made it, when it was somebody else
    var owner = "", ownerId = "", ownerAvatar = ""
    init?(_ o: JSON) {
        id = o["id"].str
        if id.isEmpty { return nil }
        title = o["title"].str; cover = o["cover"].str; count = o["count"].int; mine = o["mine"].bool
        tracks = Track.list(o["tracks"])
        visibility = o["visibility"].str; saved = o["saved"].bool; link = o["link"].str
        canRename = o["canRename"].bool; canAdd = o["canAdd"].bool; yours = Set(o["yours"].list.map(\.str))
        owner = o["owner"].str; ownerId = o["ownerId"].str; ownerAvatar = o["ownerAvatar"].str
    }
}

struct Artist {
    var id: String, name: String, cover: String, listeners: String, bio: String
    var tracks: [Track], albums: [Album], singles: [Album]
    /// what the artist has made of the page: a banner, a picture beside the name, songs of its own
    var banner: String, avatar: String, own: [Track]
    var face: String { banner.isEmpty ? cover : banner }
    init(_ o: JSON) {
        banner = o["banner"].str; avatar = o["avatar"].str; own = Track.list(o["own"])
        id = o["id"].str; name = o["name"].str; cover = o["cover"].str; listeners = o["listeners"].str; bio = o["bio"].str
        tracks = Track.list(o["tracks"]); albums = o["albums"].list.compactMap { Album($0) }; singles = o["singles"].list.compactMap { Album($0) }
    }
}

struct User: Equatable {
    var id: String, email: String, username: String, displayName: String, avatar: String
    /// pages of artists this account looks after, apart from its own profile
    var artists: [Star]
    var name: String { displayName.isEmpty ? username : displayName }
    init?(_ o: JSON) {
        id = o["id"].str
        if id.isEmpty { return nil }
        email = o["email"].str; username = o["username"].str; displayName = o["displayName"].str; avatar = o["avatar"].str
        artists = o["artists"].list.compactMap { Star($0) }
    }
}

struct Person: Identifiable {
    var id: String, username: String, displayName: String, avatar: String, relation: String, playing: Track?
    var owner: Bool { id == Person.projectOwner }
    static let projectOwner = "43f80c2d-90a7-4ca0-8f10-812af4203c14"
    var name: String { displayName.isEmpty ? username : displayName }
    init(_ o: JSON) {
        id = o["id"].str; username = o["username"].str; displayName = o["displayName"].str
        avatar = o["avatar"].str; relation = o["relation"].str; playing = Track(o["nowPlaying"])
    }
}

/// Music around one artist: the wave in the style of somebody you listen to a lot.
struct Mix: Identifiable, Hashable, Codable {
    var id: String, title: String, cover: String, names: String
    /// the server knows who is played next to whom
    init?(_ o: JSON) {
        id = o["id"].str; title = o["label"].str; cover = o["cover"].str
        names = o["with"].list.map(\.str).filter { !$0.isEmpty }.prefix(3).joined(separator: ", ")
        if id.isEmpty || cover.isEmpty { return nil }
    }
    init(id: String, title: String, cover: String, names: String) { self.id = id; self.title = title; self.cover = cover; self.names = names }
    /// The artists you play most, each with the cover of a song you know and with those you hear next to them.
    static func make(_ artists: [String], from songs: [Track]) -> [Mix] {
        func first(_ t: Track) -> String { t.artist.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? t.artist }
        var out: [Mix] = [], used = Set<String>()
        for name in artists {
            guard let at = songs.firstIndex(where: { first($0).lowercased() == name.lowercased() && !$0.cover.isEmpty && !used.contains($0.cover) }) else { continue }
            used.insert(songs[at].cover)
            var near: [String] = []
            for step in 1..<40 {
                for i in [at + step, at - step] where songs.indices.contains(i) {
                    let other = first(songs[i])
                    if other.lowercased() != name.lowercased(), !other.isEmpty, !near.contains(other) { near.append(other) }
                }
                if near.count >= 2 { break }
            }
            out.append(Mix(id: name, title: name, cover: songs[at].cover, names: near.prefix(2).joined(separator: ", ")))
            if out.count == 8 { break }
        }
        return out
    }
}
/// Something opened from the search: it waits there for the next time.
struct Found: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case track, album, artist, playlist }
    var kind: Kind, id: String, title: String, cover: String
    var track: Track? = nil
    static func read() -> [Found] { UserDefaults.standard.data(forKey: "found").flatMap { try? JSONDecoder().decode([Found].self, from: $0) } ?? [] }
    static func keep(_ list: [Found]) { UserDefaults.standard.set(try? JSONEncoder().encode(Array(list.prefix(14))), forKey: "found") }
}
struct LyricWord: Hashable {
    var start: Int, end: Int, text: String
    /// when every letter begins, from the server that has listened to the voice
    var letters: [Int] = []
}
struct LyricLine: Identifiable, Hashable {
    var id: Int, start: Int, end: Int, text: String, words: [LyricWord]
    /// a stretch without words, shown as a note that fills up
    var note = false
    var translation = ""
    /// The lines with a note wherever nobody sings: before the first words and in long breaks (the rules of Lyrics.kt on Windows).
    static func staged(_ lines: [LyricLine]) -> [LyricLine] {
        var out: [LyricLine] = [], sung = 0
        for (i, l) in lines.enumerated() {
            // some lyrics mark a break with a sign of their own instead of words
            if l.text.allSatisfy({ "♪♫♬🎵🎶 ()[]".contains($0) }) {
                let next = lines.dropFirst(i + 1).first?.start ?? l.start
                if next - l.start >= 3000, out.last?.note != true { out.append(LyricLine(id: out.count, start: out.isEmpty ? 0 : l.start, end: next, text: "", words: [], note: true)) }
                sung = max(sung, next)
                continue
            }
            if l.start - sung >= (out.isEmpty ? 3000 : 9000) { out.append(LyricLine(id: out.count, start: out.isEmpty ? 0 : sung + 250, end: l.start, text: "", words: [], note: true)) }
            // without word timings nobody knows the end of a line: nine seconds at most
            sung = max(sung, l.words.isEmpty ? min(l.end, l.start + 9000) : max(l.end, l.words.last!.end))
            var next = l
            next.id = out.count
            out.append(next)
        }
        return out
    }
}
struct Lyrics {
    var lines: [LyricLine] = []
    var plain = ""
    var instrumental = false
    /// the same lines without the words, and what the server is doing about the words
    var byLine: [LyricLine] = []
    var wordSync = false
    var align = ""
    /// nobody has written these words down: the server has listened to the song
    var heard = false

    init(_ o: JSON) {
        heard = o["heard"].bool
        instrumental = o["instrumental"].bool
        plain = o["plain"].str
        let words = o["words"].list
        align = o["align"].str
        byLine = Lyrics.lrc(o["synced"].str)
        if !words.isEmpty {
            lines = words.enumerated().map { i, l in
                LyricLine(id: i, start: l["t"].int, end: l["e"].int, text: l["text"].str,
                          words: l["words"].list.map { w in LyricWord(start: w["t"].int, end: w["e"].int, text: w["text"].str, letters: w["c"].list.map(\.int)) }, translation:l["translation"].str)
            }
            var previous = -1, previousEnd = -1
            for index in lines.indices {
                let line = lines[index]
                let parts = line.text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                var start = previous, end = previousEnd
                let valid = !heard && o["sync"].str != "line" && line.text.contains { $0.isLetter || $0.isNumber }
                    && line.words.map(\.text) == parts && line.words.allSatisfy { word in
                        guard word.start > start, word.end > word.start, word.end > end, word.start >= end - 60 else { return false }
                        start = word.start
                        end = word.end
                        return true
                    }
                if valid {
                    previous = start
                    previousEnd = end
                    wordSync = true
                } else { lines[index].words = [] }
            }
            if byLine.isEmpty || lines.contains(where: { !$0.translation.isEmpty }) {
                byLine = lines.map { line in
                    var row = line
                    row.words = []
                    return row
                }
            }
            if !wordSync { lines = byLine }
        } else { lines = byLine }
    }
    /// [mm:ss.xx] lines, possibly several stamps in front of one text
    static func lrc(_ raw: String) -> [LyricLine] {
        var found: [(Int, String)] = []
        for row in raw.split(whereSeparator: \.isNewline) {
            var rest = Substring(row), stamps: [Int] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<close].split(separator: ":")
                if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) { stamps.append(Int((m * 60 + s) * 1000)) }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { for s in stamps { found.append((s, text)) } }
        }
        found.sort { $0.0 < $1.0 }
        return found.enumerated().map { i, l in
            LyricLine(id: i, start: l.0, end: i + 1 < found.count ? found[i + 1].0 : l.0 + 6000, text: l.1, words: [])
        }
    }
}

func clock(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let s = Int(seconds)
    return String(format: "%d:%02d", s / 60, s % 60)
}

func sizeText(_ bytes: Int) -> String { bytes >= 1 << 30 ? String(format: tr("%.1f ГБ"), Double(bytes) / Double(1 << 30)) : bytes >= 1 << 20 ? tr("\(bytes >> 20) МБ") : tr("\(bytes >> 10) КБ") }

enum Covers {
    static let folder: URL = {
        let u = URL.applicationSupportDirectory.appending(path: "covers")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    /// the picture of a downloaded track, for the time without internet
    static func saved(_ s: String) -> URL { folder.appending(path: SHA256.hash(data: Data(s.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()) }

    /// a bigger version of a catalog cover
    static func url(_ s: String, _ size: Int) -> URL? {
        if s.hasPrefix("saved:") { return folder.appending(path: String(s.dropFirst(6))) }
        if s.contains("googleusercontent.com") || s.contains("ggpht.com"), let r = s.range(of: "=(w\\d+-h\\d+|s\\d+)[^/]*$", options: .regularExpression) {
            return URL(string: s.replacingCharacters(in: r, with: "=w\(size)-h\(size)-l90-rj"))
        }
        return URL(string: s.contains("sndcdn.com") ? s.replacingOccurrences(of: "-large.", with: "-t500x500.") : s)
    }
}
