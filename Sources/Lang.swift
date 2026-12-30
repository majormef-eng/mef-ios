import SwiftUI

/// The language of the app. Every text is written in Russian in the code and looked up in shared/mef/lang/<code>.json, the same
/// dictionaries as on Android and Windows. A text nobody has translated yet stays Russian.
@Observable final class Lang: @unchecked Sendable {
    static let shared = Lang()
    /// in the order of the list; each in its own words
    static let all = [("ru", "Русский"), ("kk", "Қазақша"), ("en", "English"), ("uk", "Українська"), ("be", "Беларуская"), ("zh", "中文"), ("de", "Deutsch"), ("fr", "Français")]
    private(set) var code: String
    @ObservationIgnored fileprivate var words: [String: String]
    var name: String { Lang.all.first { $0.0 == code }?.1 ?? code }
    var locale: Locale { Locale(identifier: code == "zh" ? "zh-Hans" : code) }

    private init() {
        let d = UserDefaults.standard, phone = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "ru"
        // who had the app before keeps the language it had
        let first = d.string(forKey: "language") ?? (d.bool(forKey: "onboarded") ? "ru" : Lang.all.contains { $0.0 == phone } ? phone : "en")
        words = Lang.read(first)
        code = first
    }
    func use(_ code: String) {
        guard code != self.code else { return }
        words = Lang.read(code)
        self.code = code
        UserDefaults.standard.set(code, forKey: "language")
    }
    /// whoever reads a text while a view is made is made anew when the language changes
    fileprivate func of(_ key: String) -> String? { _ = code; return words[key] }
    private static func read(_ code: String) -> [String: String] {
        guard code != "ru", let u = Bundle.main.url(forResource: code, withExtension: "json"), let d = try? Data(contentsOf: u) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: d)) ?? [:]
    }
}

/// A text of the app as it stands in the code: `tr("До \(year) года")` is looked up as "До {0} года".
struct Phrase: ExpressibleByStringInterpolation {
    let key: String, args: [String]
    init(stringLiteral value: String) { key = value; args = [] }
    init(stringInterpolation s: StringInterpolation) { key = s.key; args = s.args }
    struct StringInterpolation: StringInterpolationProtocol {
        var key = "", args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) { key.reserveCapacity(literalCapacity + interpolationCount * 3) }
        mutating func appendLiteral(_ s: String) { key += s }
        mutating func appendInterpolation<T>(_ v: T) { key += "{\(args.count)}"; args.append(String(describing: v)) }
    }
}
func tr(_ p: Phrase) -> String { said(p.key, p.args) }
/// the same for a text that comes in a variable: from a table, from the server
func said(_ key: String, _ args: [String] = []) -> String { fill(Lang.shared.of(key) ?? key, args) }
private func fill(_ text: String, _ args: [String]) -> String {
    guard !args.isEmpty else { return text }
    // in one pass: what is put in may hold brackets of its own
    var out = "", rest = Substring(text)
    while let a = rest.firstIndex(of: "{") {
        out += rest[..<a]
        let tail = rest[rest.index(after: a)...]
        if let n = tail.first?.wholeNumberValue, tail.dropFirst().first == "}", args.indices.contains(n) { out += args[n]; rest = tail.dropFirst(2) }
        else { out += "{"; rest = tail }
    }
    return out + rest
}

/// "5 треков": the number with its word, by the rules of the language
func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String { "\(n) " + word(n, one, few, many) }
/// the word alone
func word(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
    let forms = Lang.shared.of("\(one)|\(few)|\(many)").map { $0.split(separator: "|").map(String.init) } ?? [one, few, many]
    let a = abs(n) % 10, b = abs(n) % 100
    let at = switch forms.count {
    case 1: 0
    case 2: Lang.shared.code == "fr" ? (n < 2 ? 0 : 1) : (n == 1 ? 0 : 1)
    default: a == 1 && b != 11 ? 0 : (2...4).contains(a) && !(12...14).contains(b) ? 1 : 2
    }
    return forms.isEmpty ? many : forms[min(at, forms.count - 1)]
}

/// The languages to choose from: on the first screen and in the settings.
struct LanguageList: View {
    private let lang = Lang.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                ForEach(Lang.all, id: \.0) { code, name in
                    let on = lang.code == code
                    Button { withAnimation(.smooth(duration: 0.3)) { lang.use(code) } } label: {
                        HStack {
                            Text(name).font(on ? .semi(17) : .body(17)).foregroundStyle(.white)
                            Spacer(minLength: 0)
                            Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Store.shared.accent).opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.6)
                        }.padding(.horizontal, 18).frame(height: 50).contentShape(.rect)
                    }.buttonStyle(RowPress()).accessibilityAddTraits(on ? .isSelected : [])
                    if code != Lang.all.last?.0 { Rectangle().fill(Look.line).frame(height: 0.5).padding(.leading, 18) }
                }
            }.clipShape(.rect(cornerRadius: 22, style: .continuous)).pane()
            Text("Языки добавляются").font(.body(13.5)).foregroundStyle(Look.dim).padding(.horizontal, 6)
        }.sensoryFeedback(.selection, trigger: lang.code)
    }
}
struct LanguageView: View {
    var body: some View {
        ScrollView { LanguageList().padding(.horizontal, Look.side).padding(.top, 8).padding(.bottom, 32) }
            .under().navigationTitle("Язык").navigationBarTitleDisplayMode(.inline)
    }
}
