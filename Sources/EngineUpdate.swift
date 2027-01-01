import CryptoKit
import Foundation

/// New search code from the server, without a new app (publish-engine.py). Only code signed with our key
/// runs, and one that does not start is thrown away: the app then goes back to the code it came with.
enum EngineUpdate {
    static let api = 1
    private static let key = "6FpkoelrKh+jhaYUhqx6C5WXXC3qSoO3HfqDIFJbmUA="
    static let source = "https://diplomanastasia.mefmajor.win/liner-updates/ios/mef/"
    private static let file = URL.applicationSupportDirectory.appending(path: "engine-\(api).js")
    private static let note = URL.applicationSupportDirectory.appending(path: "engine-\(api).json")
    private static let own = Bundle.main.url(forResource: "engine", withExtension: "js")!
    private static let ownBuild = Int((try? String(contentsOf: Bundle.main.url(forResource: "build", withExtension: "txt")!, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0

    /// the newest code on this phone
    static func best() -> (code: String, build: Int, own: Bool) {
        if let o = try? JSON.parse(Data(contentsOf: note)), o["build"].int > ownBuild, let d = try? Data(contentsOf: file), valid(o, d) {
            return (String(decoding: d, as: UTF8.self), o["build"].int, false)
        }
        return ((try? String(contentsOf: own, encoding: .utf8)) ?? "", ownBuild, true)
    }
    private static func valid(_ o: JSON, _ code: Data) -> Bool {
        let sha = SHA256.hash(data: code).map { String(format: "%02x", $0) }.joined()
        guard sha == o["sha256"].str, let raw = Data(base64Encoded: key), let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              let sign = Data(base64Encoded: o["signature"].str) else { return false }
        return pub.isValidSignature(sign, for: Data("mef-engine:\(api):\(o["build"].int):\(sha)".utf8))
    }
    /// true when newer code than `build` was saved
    static func fetch(newerThan build: Int) async -> Bool {
        do {
            let o = JSON.parse(try await get("engine-\(api).json"))
            guard o["build"].int > build, !UserDefaults.standard.badEngines.contains(o["build"].int), o["file"].str.hasPrefix("engine-") else { return false }
            let code = try await get(o["file"].str)
            guard valid(o, code) else { Log.add("engine update: wrong signature"); return false }
            try code.write(to: file, options: .atomic)
            try JSONSerialization.data(withJSONObject: o.raw ?? [:]).write(to: note, options: .atomic)
            Log.add("engine \(o["build"].int) saved")
            return true
        } catch { return false }
    }
    static func reject(_ build: Int) {
        Log.add("engine \(build) did not start")
        UserDefaults.standard.badEngines.append(build)
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: note)
    }

    // ---------- the app itself

    struct Release { var version: String, build: Int, notes: String; var required: Bool }
    /// a newer app on the download page (publish.py)
    static func cachedRelease() -> Release? {
        guard let data = UserDefaults.standard.data(forKey: "requiredRelease") else { return nil }
        let release = parseRelease(data)
        return release?.required == true ? release : nil
    }
    static func release() async throws -> Release? {
        let data = try await get("version.json")
        guard JSON.parse(data)["build"].int > 0 else { throw APIError(message: tr("Нет файла")) }
        let release = parseRelease(data)
        UserDefaults.standard.set(release?.required == true ? data : nil, forKey: "requiredRelease")
        return release
    }
    private static func parseRelease(_ data: Data) -> Release? {
        let v = JSON.parse(data)
        let mine = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
        let build = v["build"].int, minimum = v["minimumBuild"].int
        guard build > mine else { return nil }
        return Release(version: v["version"].str, build: build, notes: v["notes"].str, required: minimum > mine && minimum <= build)
    }
    private static func get(_ name: String) async throws -> Data {
        var r = URLRequest(url: URL(string: source + name)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        r.setValue("MEF", forHTTPHeaderField: "User-Agent")
        let (d, response) = try await URLSession.shared.data(for: r)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError(message: tr("Нет файла")) }
        return d
    }
}
private extension UserDefaults {
    var badEngines: [Int] { get { array(forKey: "badEngines") as? [Int] ?? [] } set { set(newValue, forKey: "badEngines") } }
}
