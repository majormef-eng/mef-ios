import Foundation
import Security

struct APIError: LocalizedError {
    var status = 0
    var message: String
    var errorDescription: String? { message }
}

/// The signed-in session lives in the keychain.
enum Keychain {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "mef", kSecAttrAccount as String: "token"]
    static var token: String? {
        get {
            var q = query; q[kSecReturnData as String] = true
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
            return String(data: d, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            var q = query
            q[kSecValueData as String] = Data(newValue.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(q as CFDictionary, nil)
        }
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
