import SwiftUI

/// The palette of all three apps: keep in step with Theme.kt (Android) and Mobile.kt (Windows).
enum Look {
    static let canvas = Color(hex: 0x150E1A)
    static let surface = Color(hex: 0x1F1626)
    static let raised = Color(hex: 0x2B2034)
    static let text = Color(hex: 0xFBF4F9)
    static let soft = Color(hex: 0xCBBDCC)
    static let dim = Color(hex: 0xA494A8)
    static let accents: [(String, Int)] = [("Розовый", 0xFF9ECF), ("Красный", 0xFF7B7B), ("Оранжевый", 0xFFB36B), ("Жёлтый", 0xFFE07A), ("Фисташковый", 0xDCF4CA),
        ("Зелёный", 0x8BEFA6), ("Бирюзовый", 0x7FE3DD), ("Голубой", 0x8CCBFF), ("Синий", 0x8E9BFF), ("Фиолетовый", 0xC6A2FF)]
    static let visuals = ["Глаз", "Планета", "Океан", "Вихрь", "Сердце", "Новогодняя ель"]
    static let onAccent = Color(hex: 0x150E1A)
}

extension Color {
    init(hex: Int) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}
extension Font {
    static func hero(_ size: CGFloat) -> Font { .custom("MefHero", size: size, relativeTo: .largeTitle) }
    static func body(_ size: CGFloat) -> Font { .custom("MefBody-Regular", size: size, relativeTo: .body) }
    static func semi(_ size: CGFloat) -> Font { .custom("MefBody-SemiBold", size: size, relativeTo: .body) }
    static func bold(_ size: CGFloat) -> Font { .custom("MefBody-Bold", size: size, relativeTo: .title) }
}

// ---------- pictures

@MainActor final class Images {
    static let shared = Images()
    private let memory = NSCache<NSString, UIImage>()
    private var tints: [String: Color] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 250 << 20)
        c.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: c)
    }()
    private init() { memory.totalCostLimit = 120 << 20 }

    func ready(_ url: String, _ size: Int) -> UIImage? { memory.object(forKey: "\(size) \(url)" as NSString) }
    func load(_ url: String, _ size: Int) async -> UIImage? {
        if let m = ready(url, size) { return m }
        guard let u = Covers.url(url, size) else { return nil }
        var data = u.isFileURL ? try? Data(contentsOf: u) : try? await session.data(from: u).0
        if data.flatMap(UIImage.init(data:)) == nil { data = try? Data(contentsOf: Covers.saved(url)) }
        guard let data, let full = UIImage(data: data) else { return nil }
        let side = CGFloat(size)
        var image = full
        if min(full.size.width, full.size.height) > side {
            let target = CGSize(width: side * full.size.width / full.size.height, height: side)
            if let small = await full.byPreparingThumbnail(ofSize: target) { image = small }
        } else if let decoded = await full.byPreparingForDisplay() { image = decoded }
        memory.setObject(image, forKey: "\(size) \(url)" as NSString, cost: Int(image.size.width * image.size.height * 4))
        return image
    }
    /// a dark tone of the cover for the player
    func tint(_ url: String) async -> Color {
        if let t = tints[url] { return t }
        guard let cg = await load(url, 120)?.cgImage else { return Look.raised }
        var px = [UInt8](repeating: 0, count: 12 * 12 * 4)
        guard let ctx = CGContext(data: &px, width: 12, height: 12, bitsPerComponent: 8, bytesPerRow: 48, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Look.raised }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 12, height: 12))
        var r = 0.0, g = 0.0, b = 0.0, sum = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let c = (Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255)
            let w = 0.04 + max(c.0, c.1, c.2) - min(c.0, c.1, c.2)
            r += c.0 * w; g += c.1 * w; b += c.2 * w; sum += w
        }
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        UIColor(red: r / sum, green: g / sum, blue: b / sum, alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let t = Color(hue: h, saturation: min(s, 0.62), brightness: 0.38)
        tints[url] = t
        return t
    }
}

struct Cover: View {
    let url: String
    var size = 226
    var corner: CGFloat = 10
    @State private var image: UIImage?
    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .background {
                if let image = image ?? Images.shared.ready(url, size) {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                } else {
                    Look.raised.overlay(Image(systemName: "music.note").foregroundStyle(Look.dim.opacity(0.6)))
                }
            }
            .clipShape(.rect(cornerRadius: corner))
            .task(id: url) {
                image = Images.shared.ready(url, size)
                if image == nil { let i = await Images.shared.load(url, size); withAnimation(.easeOut(duration: 0.25)) { image = i } }
            }
            .accessibilityHidden(true)
    }
}

// ---------- the wave

struct WaveView: View {
    var mode: Int
    var playing: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    @State private var born = Date.now
    var body: some View {
        let accent = Store.shared.accent
        TimelineView(.animation(minimumInterval: 1 / 60, paused: still || phase != .active)) { c in
            let t = c.date.timeIntervalSince(born) + 0.8
            let blink = min(1, abs(t.truncatingRemainder(dividingBy: 5.8) - 2) * 6)
            let glance = Float(sin(t * 0.63) * 0.8), up = Float(cos(t * 0.8) * 0.4)
            let l = playing ? Pulse.now : Pulse.Level()
            let bass = max(l.bass, l.kick * 0.8)
            Rectangle().fill(.white).colorEffect(ShaderLibrary.wave(.boundingRect, .float(Float(t)), .float2(glance, up), .float(Float(max(0.04, blink))),
                .float(bass), .float(playing ? 1 : 0), .color(accent), .float(Float(mode))))
        }
        .accessibilityHidden(true)
    }
}

// ---------- parts

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.2), value: configuration.isPressed)
    }
}

struct Heading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.hero(20)).foregroundStyle(Look.text).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
    }
}

struct Bars: View {
    var moving: Bool
    var body: some View {
        Image(systemName: "waveform").font(.system(size: 20, weight: .bold)).foregroundStyle(Store.shared.accent)
            .symbolEffect(.variableColor.iterative, isActive: moving)
    }
}

struct TrackRow: View {
    let track: Track
    var rank: Int?
    var remove: ((Track) -> Void)?
    let play: () -> Void
    private let store = Store.shared
    private let player = Player.shared
    var body: some View {
        let on = player.track?.id == track.id
        HStack(spacing: 13) {
            if let rank { Text("\(rank)").font(.semi(17)).foregroundStyle(rank < 4 ? store.accent : Look.dim).frame(width: 28) }
            Cover(url: track.cover).frame(width: 52, height: 52).overlay {
                if on { RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.55)); Bars(moving: player.playing) }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title).font(.semi(15)).foregroundStyle(on ? store.accent : Look.text)
                HStack(spacing: 4) {
                    if store.isSaved(track) { Image(systemName: "arrow.down.circle.fill").font(.caption).foregroundStyle(store.accent) }
                    Text(track.artist).font(.body(13)).foregroundStyle(Look.dim)
                }
            }.lineLimit(1)
            Spacer(minLength: 4)
            if let p = store.loading[track.id] { ProgressView(value: p).progressViewStyle(.circular).controlSize(.small) }
            else if track.durationMs > 0 { Text(clock(Double(track.durationMs) / 1000)).font(.body(12)).foregroundStyle(Look.dim).monospacedDigit() }
            Menu { TrackMenu(track: track, remove: remove) } label: {
                Image(systemName: "ellipsis").foregroundStyle(Look.dim).frame(width: 40, height: 44).contentShape(.rect)
            }.accessibilityLabel("Действия с треком")
        }
        .padding(.leading, 10).padding(.vertical, 6)
        .background(on ? store.accent.opacity(0.12) : .clear, in: .rect(cornerRadius: 16))
        .contentShape(.rect)
        .onTapGesture(perform: play)
        .accessibilityAddTraits(.isButton)
        .contextMenu { TrackMenu(track: track, remove: remove) }
        .padding(.horizontal, 10)
    }
}

struct TrackMenu: View {
    let track: Track
    var remove: ((Track) -> Void)?
    private let store = Store.shared
    private let player = Player.shared
    var body: some View {
        Button("Играть следующим", systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(track) }
        Button("Добавить в очередь", systemImage: "text.badge.plus") { player.enqueue(track) }
        if let remove { Button("Убрать отсюда", systemImage: "minus.circle", role: .destructive) { remove(track) } }
        if !track.isLocal { catalog }
        if store.isSaved(track) { Button(track.isLocal ? "Удалить файл" : "Удалить загрузку", systemImage: "trash", role: .destructive) { store.removeDownload(track) } }
        else { Button("Скачать", systemImage: "arrow.down.circle") { store.download(track) } }
    }
    @ViewBuilder private var catalog: some View {
        Button("Радио по треку", systemImage: "dot.radiowaves.left.and.right") { player.playRadio(track) }
        Button(store.likedIds.contains(track.id) ? "Убрать из любимых" : "Мне нравится", systemImage: store.likedIds.contains(track.id) ? "heart.slash" : "heart") { store.toggleLike(track) }
        if !store.playlists.isEmpty {
            Menu("В плейлист", systemImage: "music.note.list") {
                ForEach(store.playlists) { p in
                    Button(p.title) {
                        store.attempt {
                            try await API.shared.call("PUT", "playlists/\(p.id)/tracks", body: ["track": track.body])
                            store.say("Добавлено в «\(p.title)»")
                        }
                    }
                }
            }
        }
        if !track.albumId.isEmpty { Button("Открыть альбом", systemImage: "square.stack") { Router.shared.open(.album(track.albumId, track.albumTitle)) } }
        if !track.artistId.isEmpty { Button("К исполнителю", systemImage: "person") { Router.shared.open(.artist(track.artistId, track.artist)) } }
    }
}

struct TrackList: View {
    let tracks: [Track]
    var ranked = false
    var remove: ((Track) -> Void)?
    var body: some View {
        LazyVStack(spacing: 2) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
                TrackRow(track: t, rank: ranked ? i + 1 : nil, remove: remove) { Player.shared.play(tracks, at: i) }
            }
        }
    }
}

struct Shelf<Item: Identifiable, Card: View>: View {
    let items: [Item]
    @ViewBuilder let card: (Item) -> Card
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) { ForEach(items) { card($0) } }.scrollTargetLayout()
        }
        .contentMargins(.horizontal, 20, for: .scrollContent).scrollTargetBehavior(.viewAligned)
    }
}

struct Card: View {
    let title: String, note: String, cover: String
    var side: CGFloat = 150
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Cover(url: cover, size: 400, corner: 12).frame(width: side).padding(.bottom, 6)
            Text(title).font(.semi(14)).foregroundStyle(Look.text)
            Text(note).font(.body(13)).foregroundStyle(Look.dim)
        }.lineLimit(1).frame(width: side)
    }
}

struct Notice: View {
    let icon: String, title: String, text: String
    var retry: (() -> Void)?
    var body: some View {
        ContentUnavailableView {
            Label { Text(title).font(.bold(18)) } icon: { Image(systemName: icon).foregroundStyle(Store.shared.accent) }
        } description: { Text(text).font(.body(14)) } actions: {
            if let retry { Button("Повторить", action: retry).buttonStyle(.glassProminent).foregroundStyle(Look.onAccent) }
        }
    }
}

/// Loads something for a page: a spinner, the content, or what went wrong with a way to retry.
struct Loader<Value, Content: View>: View {
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var value: Value?
    @State private var error: String?
    @State private var run = 0
    var body: some View {
        Group {
            if let value { content(value) }
            else if let error { Notice(icon: "wifi.slash", title: "Не загрузилось", text: error) { self.error = nil; run += 1 } }
            else { ProgressView().controlSize(.large).frame(maxWidth: .infinity, minHeight: 300) }
        }
        .task(id: run) {
            guard value == nil else { return }
            do { value = try await load() } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}
