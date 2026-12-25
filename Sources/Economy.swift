import Network
import SwiftUI

/// The saving mode: when it turns on, and what it gives up (Настройки → Экономия).
@MainActor @Observable final class Economy {
    static let shared = Economy()
    enum Mode: String, Codable { case off, auto, always }
    enum Preload: String, Codable, CaseIterable {
        case nothing, start, next, three
        var name: String { ["nothing": "Ничего", "start": "Начало следующего", "next": "Следующий целиком", "three": "Три следующих"][rawValue]! }
    }
    struct Settings: Codable, Equatable {
        var mode = Mode.auto
        // when "auto" turns it on
        var power = true, battery = 20, heat = true
        // what it gives up
        var frames = true, scene = true, glass = true, snow = true, motion = false
        // the internet
        var wifi = Preload.start, mobile = Preload.start, covers = true, spare = true
    }
    var set: Settings { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(set), forKey: "economy"); look() } }
    private(set) var active = false
    /// why it is on, for the settings page
    private(set) var reason = ""
    private(set) var mobile = false
    @ObservationIgnored private let network = NWPathMonitor()

    var frames: Bool { active && set.frames }
    var noScene: Bool { active && set.scene }
    var lessGlass: Bool { active && set.glass }
    var noSnow: Bool { active && set.snow }
    var calm: Bool { active && set.motion }
    /// what to fetch while a track plays
    var preload: Preload { mobile ? set.mobile : set.wifi }
    /// smaller pictures on the mobile network
    var smallCovers: Bool { mobile && set.covers }

    private init() {
        set = UserDefaults.standard.data(forKey: "economy").flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
        UIDevice.current.isBatteryMonitoringEnabled = true
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification, UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        }
        network.pathUpdateHandler = { [weak self] path in MainActor.assumeIsolated { let m = path.isExpensive || path.isConstrained; if self?.mobile != m { self?.mobile = m } } }
        network.start(queue: .main)
        look()
    }
    private func look() {
        let info = ProcessInfo.processInfo, level = UIDevice.current.batteryLevel, charging = [.charging, .full].contains(UIDevice.current.batteryState)
        var why = ""
        switch set.mode {
        case .off: break
        case .always: why = "Включена всегда"
        case .auto:
            if set.power, info.isLowPowerModeEnabled { why = "Энергосбережение iPhone включено" }
            else if set.battery > 0, level >= 0, Int(level * 100) <= set.battery, !charging { why = "Заряд \(Int(level * 100)) %" }
            else if set.heat, [.serious, .critical].contains(info.thermalState) { why = "Телефон нагрелся" }
        }
        if reason != why { reason = why }
        if active != !why.isEmpty { withAnimation(.smooth(duration: 0.5)) { active = !why.isEmpty } }
    }
}

struct EconomyView: View {
    @Bindable private var eco = Economy.shared
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        Image(systemName: eco.active ? "leaf.fill" : "leaf").font(.title2).foregroundStyle(eco.active ? Color(hex: 0x8BEFA6) : Look.soft).contentTransition(.symbolEffect(.replace)).frame(width: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(eco.active ? "Экономия работает" : "Сейчас выключена").font(.semi(17))
                            Text(eco.active ? eco.reason : eco.set.mode == .auto ? "Включится сама, когда понадобится" : "Всё рисуется в полную силу").font(.body(14)).foregroundStyle(Look.dim)
                        }
                    }
                    Picker("Режим", selection: $eco.set.mode) { Text("Выкл").tag(Economy.Mode.off); Text("Авто").tag(Economy.Mode.auto); Text("Всегда").tag(Economy.Mode.always) }.pickerStyle(.segmented)
                }.padding(16).pane(24, tint: eco.active ? Color(hex: 0x8BEFA6).opacity(0.12) : nil).cascade(0)
                if eco.set.mode == .auto {
                    Pane("Когда включать") {
                        Toggle("В режиме энергосбережения iPhone", isOn: $eco.set.power)
                        HStack { Text("При низком заряде"); Spacer(); Picker("При низком заряде", selection: $eco.set.battery) { Text("Нет").tag(0); ForEach([10, 20, 30, 50], id: \.self) { Text("\($0) %").tag($0) } } }
                        Toggle("Когда телефон нагрелся", isOn: $eco.set.heat)
                    }.cascade(1).transition(.opacity)
                }
                if eco.set.mode != .off {
                    Pane("Что упрощать", note: "Музыка и её качество не меняются.") {
                        Toggle("Волна и 3D: 30 кадров вместо 60", isOn: $eco.set.frames)
                        Toggle("Выключать 3D под музыку", isOn: $eco.set.scene)
                        Toggle("Меньше стекла", isOn: $eco.set.glass)
                        Toggle("Убирать снег", isOn: $eco.set.snow)
                        Toggle("Без каскада и движения под музыку", isOn: $eco.set.motion)
                    }.cascade(2).transition(.opacity)
                }
                Pane("Интернет", note: "Текущий трек играет сразу и докачивается по ходу. Здесь выбирается, что загрузить заранее. Эти настройки работают всегда.") {
                    choice("По Wi-Fi", $eco.set.wifi)
                    choice("По мобильной сети", $eco.set.mobile)
                    Toggle("Обложки поменьше по мобильной сети", isOn: $eco.set.covers)
                }.cascade(3)
                if eco.set != Economy.Settings() {
                    Button("Вернуть как было") { withAnimation(.smooth) { eco.set = Economy.Settings() } }.font(.semi(15)).soft()
                }
            }.padding(.horizontal, 20).padding(.vertical, 12).animation(.smooth(duration: 0.35), value: eco.set.mode)
        }
        .font(.body(16)).foregroundStyle(Look.text).navigationTitle("Экономия").navigationBarTitleDisplayMode(.inline)
    }
    private func choice(_ title: String, _ value: Binding<Economy.Preload>) -> some View {
        HStack { Text(title).lineLimit(1); Spacer(); Picker(title, selection: value) { ForEach(Economy.Preload.allCases, id: \.self) { Text($0.name).tag($0) } } }
    }
}

/// Answers of the catalog that were seen before: shown at once, while a fresh one is on its way.
enum Recall {
    private static let folder: URL = {
        let u = URL.cachesDirectory.appending(path: "pages")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    private static func file(_ key: String) -> URL { folder.appending(path: Covers.saved(key).lastPathComponent) }
    static func read(_ key: String) async -> JSON? {
        let f = file(key)
        return await Task.detached(priority: .userInitiated) {
            guard let d = try? Data(contentsOf: f) else { return nil }
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: f.path(percentEncoded: false))
            return JSON.parse(d)
        }.value
    }
    static func keep(_ key: String, _ o: JSON) {
        let f = file(key)
        Task.detached(priority: .utility) {
            guard let raw = o.raw, let d = try? JSONSerialization.data(withJSONObject: raw) else { return }
            try? d.write(to: f, options: .atomic)
            // the last three hundred pages are plenty
            let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            guard all.count > 330 else { return }
            let dated = all.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }.sorted { $0.1 > $1.1 }
            for (old, _) in dated.dropFirst(300) { try? FileManager.default.removeItem(at: old) }
        }
    }
    static var size: Int { Store.size(folder) }
    static func clear() { for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) } }
}

/// The first second: the letter draws itself while the catalog and YouTube's player get ready behind it.
struct Splash: View {
    /// stays, to be looked at in the simulator
    var hold = false
    let done: () -> Void
    @State private var part = 0.0
    @State private var gone = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let accent = Store.shared.accent
        ZStack {
            Look.canvas.ignoresSafeArea()
            RadialGradient(colors: [accent.opacity(0.26 * part), .clear], center: .center, startRadius: 0, endRadius: 280).ignoresSafeArea()
            ZStack {
                Letter().trim(from: 0, to: part).stroke(accent, style: StrokeStyle(lineWidth: 17, lineCap: .round, lineJoin: .round))
                Ellipse().fill(accent).frame(width: 41, height: 29).rotationEffect(.degrees(-24)).position(x: 91.9, y: 91.4).scaleEffect(part > 0.96 ? 1 : 0, anchor: .init(x: 0.82, y: 0.846)).animation(.spring(duration: 0.4, bounce: 0.5), value: part > 0.96)
            }.frame(width: 112, height: 108).scaleEffect(gone ? 1.5 : 1)
        }
        .opacity(gone ? 0 : 1).accessibilityHidden(true)
        .task {
            withAnimation(still ? nil : .easeInOut(duration: 0.7)) { part = 1 }
            let born = Date.now
            try? await Task.sleep(for: .seconds(still ? 0.2 : 0.95))
            // the home page is worth a moment more, but nobody waits for the network
            while Store.shared.chart.isEmpty, Store.shared.forYou.isEmpty, Date.now.timeIntervalSince(born) < 1.8 { try? await Task.sleep(for: .milliseconds(50)) }
            if hold { return }
            withAnimation(.easeIn(duration: 0.32)) { gone = true }
            try? await Task.sleep(for: .milliseconds(330))
            done()
        }
    }
    private struct Letter: Shape {
        func path(in r: CGRect) -> Path {
            let s = 3.7, x = { (v: Double) in (v - 1.2) * s }, y = { (v: Double) in (v - 4.1) * s }
            var p = Path()
            p.move(to: CGPoint(x: x(3.5), y: y(28.5))); p.addLine(to: CGPoint(x: x(3.5), y: y(12.8)))
            p.addArc(center: CGPoint(x: x(9.9), y: y(12.8)), radius: 6.4 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            p.addLine(to: CGPoint(x: x(16.3), y: y(28.5))); p.move(to: CGPoint(x: x(16.3), y: y(12.8)))
            p.addArc(center: CGPoint(x: x(22.7), y: y(12.8)), radius: 6.4 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            p.addLine(to: CGPoint(x: x(29.1), y: y(27.7)))
            return p
        }
    }
}
