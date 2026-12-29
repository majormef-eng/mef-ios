import Foundation
import Security

struct APIError: LocalizedError {
    var status = 0
    var code = ""
    var message: String
    var errorDescription: String? { message }
    /// What the catalog said, in the words of the app. Its own words go into the report about an error and are never shown.
    static func catalog(_ e: JSON) -> APIError {
        let said = e["message"].str
        let plain = said.range(of: "[а-яё]", options: [.regularExpression, .caseInsensitive]) != nil && !said.localizedCaseInsensitiveContains("liner")
        return APIError(status: e["status"].int, code: e["code"].str, message: plain ? said : "Не получилось загрузить. Попробуй ещё раз")
    }
}

/// The signed-in session and the entrance to YouTube live in the keychain.
enum Keychain {
    static var token: String? { get { read("token") } set { write("token", newValue) } }
    static var youtube: String? { get { read("youtube") } set { write("youtube", newValue) } }
    /// what the songs in the app are sealed with
    static var vault: String? { get { read("vault") } set { write("vault", newValue) } }
    private static func query(_ account: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "mef", kSecAttrAccount as String: account] }
    private static func read(_ account: String) -> String? {
        var q = query(account); q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    private static func write(_ account: String, _ value: String?) {
        SecItemDelete(query(account) as CFDictionary)
        guard let value else { return }
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
}

/// mef's own server, the same api as on Android and Windows.
@MainActor final class API {
    static let shared = API()
    static let base = "https://mef.mefmajor.win"
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    var token: String? = Keychain.token { didSet { Keychain.token = token } }
    private let device: String = {
        if let d = UserDefaults.standard.string(forKey: "device") { return d }
        let d = UUID().uuidString.lowercased()
        UserDefaults.standard.set(d, forKey: "device")
        return d
    }()

    @discardableResult
    func call(_ method: String, _ path: String, query: [String: String] = [:], body: [String: Any]? = nil, raw: Data? = nil) async throws -> JSON {
        var parts = URLComponents(string: API.base + "/v1/" + path)!
        if !query.isEmpty {
            parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        var r = URLRequest(url: parts.url!, timeoutInterval: raw == nil ? 30 : 180)
        r.httpMethod = method
        r.setValue(device, forHTTPHeaderField: "X-Mef-Device")
        r.setValue(API.version + " ios", forHTTPHeaderField: "X-Mef-Version")
        if let token { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if method != "GET" {
            r.setValue(raw == nil ? "application/json" : "application/octet-stream", forHTTPHeaderField: "Content-Type")
            r.httpBody = try raw ?? JSONSerialization.data(withJSONObject: body ?? [:])
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: r) }
        catch let e as URLError where e.code == .cancelled { throw CancellationError() }
        catch { throw APIError(message: "Нет соединения с сервером") }
        // thousands of likes are read away from the screen's thread
        let json = data.count > 20_000 ? await Task.detached(priority: .userInitiated) { JSON.parse(data) }.value : JSON.parse(data)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let text = json["error"]["message"].str
            throw APIError(status: status, message: text.isEmpty ? "Ошибка сервера" : text)
        }
        return json
    }
    func get(_ path: String, _ query: [String: String] = [:]) async throws -> JSON { try await call("GET", path, query: query) }
    @discardableResult func post(_ path: String, _ body: [String: Any] = [:]) async throws -> JSON { try await call("POST", path, body: body) }
}
