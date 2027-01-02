import CoreImage
import ImageIO
import SwiftUI

/// The palette: black, greys and white. Colour comes from the covers; the accent marks what is on.
enum Look {
    static let canvas = Color.black
    static let surface = Color(hex: 0x1C1C1E)
    static let raised = Color(hex: 0x2C2C2E)
    static let text = Color.white
    static let soft = Color.white.opacity(0.72)
    static let dim = Color.white.opacity(0.6)
    static let line = Color.white.opacity(0.12)
    static var accents: [(String, Int)] { [(tr("Белый"), 0xFFFFFF), (tr("Розовый"), 0xFF9ECF), (tr("Красный"), 0xFF7B7B), (tr("Оранжевый"), 0xFFB36B), (tr("Жёлтый"), 0xFFE07A), (tr("Фисташковый"), 0xDCF4CA),
        (tr("Зелёный"), 0x8BEFA6), (tr("Бирюзовый"), 0x7FE3DD), (tr("Голубой"), 0x8CCBFF), (tr("Синий"), 0x8E9BFF), (tr("Фиолетовый"), 0xC6A2FF)] }
    static var visuals: [String] { [tr("Глаз"), tr("Планета"), tr("Океан"), tr("Галактика"), tr("Сердце"), tr("Новогодняя ель"), tr("Узел"), tr("Ирис"), tr("Спираль")] }
    /// on the white button and on the accent
    static let onAccent = Color.black
    /// the icons of the Home Screen keep their old night
    static let night = Color(hex: 0x150E1A)
    /// the system's own margin: titles, rows and covers begin on one line
    static let side: CGFloat = 16
}

extension Color {
    /// as the settings keep it
    var hex: Int {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func part(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return part(r) << 16 | part(g) << 8 | part(b)
    }
    init(hex: Int) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}
/// The system's own letters, at the size the person has chosen for the whole phone.
@MainActor extension Font {
    private static func at(_ size: CGFloat, _ weight: Font.Weight, _ style: UIFont.TextStyle) -> Font { .system(size: UIFontMetrics(forTextStyle: style).scaledValue(for: size, compatibleWith: UITraitCollection(preferredContentSizeCategory: min(UIApplication.shared.preferredContentSizeCategory, .accessibilityMedium))), weight: weight) }
    static func hero(_ size: CGFloat) -> Font { at(size, .heavy, .largeTitle) }
    static func body(_ size: CGFloat) -> Font { at(size, .regular, .body) }
    static func medium(_ size: CGFloat) -> Font { at(size, .medium, .body) }
    static func semi(_ size: CGFloat) -> Font { at(size, .semibold, .body) }
    static func bold(_ size: CGFloat) -> Font { at(size, .bold, .title1) }
}

// ---------- pictures

@MainActor final class Images {
    static let shared = Images()
    private let memory = NSCache<NSString, UIImage>()
    private var tints: [String: Color] = [:]
    /// which sizes of a picture are here already
    private var sizes: [String: Set<Int>] = [:]
    let melts = NSCache<NSString, Box>(), tiles = NSCache<NSString, UIImage>()
    /// one work for everybody who waits for the same picture
    var making: [String: Task<Melted?, Never>] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 250 << 20)
        c.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: c)
    }()
    private init() { memory.totalCostLimit = 140 << 20; melts.totalCostLimit = 64 << 20; tiles.countLimit = 24 }

    private var store: URLCache? { session.configuration.urlCache }
    var disk: Int { store?.currentDiskUsage ?? 0 }
    func clear() { store?.removeAllCachedResponses() }
    /// the pictures keep to a part of the limit for the cache, the old ones leave first
    func limit(_ megabytes: Int) { store?.diskCapacity = min(300, max(80, megabytes / 6)) << 20 }
    func ready(_ url: String, _ size: Int) -> UIImage? { memory.object(forKey: "\(size) \(url)" as NSString) }
    /// the largest one that is here now: a page never waits with an empty square
    func best(_ url: String) -> UIImage? {
        for s in (sizes[url] ?? []).sorted(by: >) { if let m = ready(url, s) { return m } }
        return nil
    }
    func load(_ url: String, _ size: Int) async -> UIImage? {
        if let m = ready(url, size) { return m }
        let key = "\(size) \(url)"
        if let running = loading[key] { return await running.value }
        guard let u = Covers.url(url, Economy.shared.smallCovers ? min(size, 400) : size) else { return nil }
        let session = session
        let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
            let data = u.isFileURL ? try? Data(contentsOf: u) : try? await session.data(from: u).0
            return data.flatMap { Images.decode($0, size) } ?? (try? Data(contentsOf: Covers.saved(url))).flatMap { Images.decode($0, size) }
        }
        loading[key] = task
        let image = await task.value
        loading[key] = nil
        if let image { memory.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * 4)); sizes[url, default: []].insert(size) }
        return image
    }
    private var loading: [String: Task<UIImage?, Never>] = [:]
    /// reads the picture at the size it is shown, ready to draw, away from the screen's thread
    nonisolated private static func decode(_ data: Data, _ size: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Double, let h = info[kCGImagePropertyPixelHeight] as? Double, min(w, h) > 0 else { return nil }
        let long = max(w, h), side = min(long, Double(size) * long / min(w, h))
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: Int(side.rounded())] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options).map { UIImage(cgImage: $0) }
    }
    /// the cover blurred once into a soft picture for the background, so nothing is blurred while it moves
    func backdrop(_ url: String) async -> UIImage? {
        let key = "blur " + url
        if let m = memory.object(forKey: key as NSString) { return m }
        guard let small = await load(url, 120) else { return nil }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let input = CIImage(image: small) else { return nil }
            let out = input.clampedToExtent().applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35, kCIInputBrightnessKey: -0.04])
                .applyingGaussianBlur(sigma: 26).cropped(to: input.extent)
            return CIContext().createCGImage(out, from: input.extent).map { UIImage(cgImage: $0) }
        }.value
        if let image { memory.setObject(image, forKey: key as NSString, cost: 120 * 120 * 4) }
        return image
    }
    /// the tone of a cover that was seen before
    func known(_ url: String) -> Color? { tints[url] }
    /// a dark tone of the cover for its page
    func tint(_ url: String) async -> Color {
        if let t = tints[url] { return t }
        guard let cg = await load(url, 120)?.cgImage else { return Look.surface }
        var px = [UInt8](repeating: 0, count: 12 * 12 * 4)
        guard let ctx = CGContext(data: &px, width: 12, height: 12, bitsPerComponent: 8, bytesPerRow: 48, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Look.surface }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 12, height: 12))
        var r = 0.0, g = 0.0, b = 0.0, sum = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let c = (Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255)
            let w = 0.04 + max(c.0, c.1, c.2) - min(c.0, c.1, c.2)
            r += c.0 * w; g += c.1 * w; b += c.2 * w; sum += w
        }
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        UIColor(red: r / sum, green: g / sum, blue: b / sum, alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let t = Color(hue: h, saturation: min(s * 1.1, 0.68), brightness: 0.27)
        tints[url] = t
        return t
    }
}

struct Cover: View {
    let url: String
    var size = 226
    var corner: CGFloat = 7
    /// a hair of light around it: a black cover does not drown in a black page
    var edge = true
    @State private var image: UIImage?
    @Environment(\.held) private var held
    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .background {
                if let image = image ?? Images.shared.ready(url, size) ?? Images.shared.best(url) {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                } else {
                    Look.surface.overlay(Image(systemName: "music.note").foregroundStyle(Look.dim.opacity(0.5)))
                }
            }
            .clipShape(.rect(cornerRadius: corner)).overlay { if edge { RoundedRectangle(cornerRadius: corner).strokeBorder(.white.opacity(0.1), lineWidth: 0.6) } }
            .task(id: url) {
                if let r = Images.shared.ready(url, size) { if image != nil, image !== r { image = r }; return }
                if image != nil { image = nil }
                do { let had = Images.shared.best(url) != nil, i = await Images.shared.load(url, size); withAnimation(had ? nil : .easeOut(duration: 0.22)) { image = i } }
            }
            .onChange(of: held) { if held { Images.shared.foresee(url) } }
            .accessibilityHidden(true)
    }
}

/// The switches in the colour of the app; a white knob needs a darker ground than white.
extension View {
    func switches() -> some View { tint(Store.shared.accent == Color(hex: 0xFFFFFF) ? Color(hex: 0x8E8E93) : Store.shared.accent) }
}

// ---------- parts

/// The title of a part of a page; with `page` it opens the whole list.
struct Heading: View {
    let text: String
    var page: Page?
    init(_ text: String, page: Page? = nil) { self.text = text; self.page = page }
    var body: some View {
        Group {
            if let page {
                Button { Router.shared.open(page) } label: { HStack(spacing: 5) { title; Image(systemName: "chevron.right").font(.system(size: 15, weight: .bold)).foregroundStyle(Look.dim) } }.buttonStyle(Press())
            } else { title }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Look.side).padding(.top, 32).padding(.bottom, 12).accessibilityAddTraits(.isHeader)
    }
    private var title: some View { Text(text).font(.bold(22)).tracking(-0.5).foregroundStyle(Look.text) }
}

/// Four bars that show what the music really does right now.
/// Layers of their own: the row around them is not laid out again thirty times a second.
struct Bars: UIViewRepresentable {
    var moving: Bool
    var color = Color.white
    func makeUIView(context: Context) -> BarsView { BarsView() }
    func updateUIView(_ v: BarsView, context: Context) { v.paint(UIColor(color)); v.moving = moving }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: BarsView, context: Context) -> CGSize? { BarsView.size }
}
final class BarsView: UIView {
    static let size = CGSize(width: 22, height: 20)
    private let bars = (0..<4).map { _ in CALayer() }
    private var link: CADisplayLink?
    var moving = false { didSet { if moving != oldValue { run() } } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for (i, b) in bars.enumerated() {
            b.bounds = CGRect(x: 0, y: 0, width: 3, height: 4); b.cornerRadius = 1.5
            b.position = CGPoint(x: 2.75 + CGFloat(i) * 5.5, y: 10)
            layer.addSublayer(b)
        }
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: CGSize { BarsView.size }
    override func didMoveToWindow() { super.didMoveToWindow(); run() }
    func paint(_ c: UIColor) { CATransaction.begin(); CATransaction.setDisableActions(true); bars.forEach { $0.backgroundColor = c.cgColor }; CATransaction.commit() }
    private func run() {
        link?.invalidate(); link = nil
        guard moving, window != nil else { return stand(Pulse.Level()) }
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        l.add(to: .main, forMode: .common)
        link = l
    }
    // behind the open player nobody sees them
    @objc private func tick() { if !Router.shared.covered { stand(Pulse.now) } }
    private func stand(_ l: Pulse.Level) {
        CATransaction.begin(); CATransaction.setAnimationDuration(0.12); CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        for (b, v) in zip(bars, [l.bands[2], l.bands[8], l.bands[14], l.bands[5]]) { b.bounds.size.height = 4 + 15 * CGFloat(min(1, v * 1.25)) }
        CATransaction.commit()
    }
}

/// What a row has to know of its song: whether it plays now and how much of it is saved. A song that begins touches two rows,
/// not every row of every list.
@MainActor @Observable final class Mark {
    private(set) var on = false
    private(set) var part: Double?
    private static var all: [String: Mark] = [:]
    private static var playing = ""
    static func of(_ id: String) -> Mark { if let m = all[id] { return m }; let m = Mark(); all[id] = m; return m }
    static func plays(_ id: String) {
        guard id != playing else { return }
        if !playing.isEmpty { of(playing).on = false }
        playing = id
        if !id.isEmpty { of(id).on = true }
    }
    static func parts(_ old: [String: Double], _ new: [String: Double]) {
        for (id, v) in new where old[id] != v { of(id).part = v }
        for id in old.keys where new[id] == nil { of(id).part = nil }
    }
}

struct TrackRow: View {
    let track: Track
    var rank: Int?
    /// a list of one album does not repeat its cover
    var bare = false
    /// who made the album: said once above, not in every row
    var album = ""
    var quickLike = false
    var remove: ((Track) -> Void)?
    let play: () -> Void
    private let store = Store.shared
    private let player = Player.shared
    var body: some View {
        let mark = Mark.of(track.id), on = mark.on
        HStack(spacing: 0) {
            Button { Silence.shared.pale(track) ? Silence.shared.touch(track, play) : play() } label: {
                HStack(spacing: 12) {
                    if !bare {
                        Cover(url: track.cover).frame(width: 48, height: 48).overlay {
                            if on { RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.52)); Bars(moving: player.playing) }
                        }
                    }
                    if let rank {
                        Group { if bare && on { Bars(moving: player.playing, color: store.accent) } else { Text("\(rank)").font(bare ? .medium(15) : .semi(16)).monospacedDigit().foregroundStyle(bare ? .white.opacity(0.42) : Look.text) } }.frame(width: bare ? 24 : 22)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.body(16)).tracking(-0.15).foregroundStyle(on ? store.accent : Look.text)
                        HStack(spacing: 4) {
                            if store.isSaved(track) { Image(systemName: "arrow.down.circle.fill").font(.system(size: 11)).foregroundStyle(store.accent).transition(.scale.combined(with: .opacity)) }
                            if let word = Silence.shared.word(track) { Text(word).font(.semi(11.5)).padding(.horizontal, 6).frame(height: 17).background(.white.opacity(0.24), in: .rect(cornerRadius: 5)).transition(.opacity) }
                            if track.artist != album { Text(track.artist).font(.body(13.5)).foregroundStyle(.white.opacity(0.7)) }
                        }
                    }.lineLimit(1)
                    Spacer(minLength: 4)
                    if let p = mark.part { ProgressView(value: p).progressViewStyle(.circular).controlSize(.small).transition(.opacity) }
                }.padding(.leading, Look.side).frame(minHeight: 60).contentShape(.rect).pale(track)
            }.buttonStyle(RowPress())
            if quickLike && !track.isLocal {
                let liked = store.likedIds.contains(track.id)
                Button { store.toggleLike(track) } label: {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .foregroundStyle(liked ? store.accent : .white)
                        .frame(width: 44, height: 48).contentShape(.rect)
                }.buttonStyle(Press(0.86))
                    .accessibilityLabel(liked ? tr("Убрать из любимых") : tr("Мне нравится"))
            }
            Button { store.asked = Asked(track: track, remove: remove) } label: {
                Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white.opacity(0.62)).frame(width: 50, height: 52).contentShape(.rect)
            }.buttonStyle(Press(0.86)).accessibilityLabel(tr("Действия с треком"))
        }
        .animation(.smooth(duration: 0.3), value: on)
        .contextMenu {
            if !track.isLocal { let liked = store.likedIds.contains(track.id); Button(liked ? tr("Убрать из любимых") : tr("Мне нравится"), systemImage: liked ? "heart.slash" : "heart") { store.toggleLike(track) } }
            Button(tr("Играть следующим"), systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(track) }
            Button(tr("Добавить в очередь"), systemImage: "text.badge.plus") { player.enqueue(track) }
            if !track.isLocal {
                Button(tr("Открыть альбом"), systemImage: "square.stack") { Router.shared.album(of: track) }
                Button(Router.names(track.artist).count > 1 ? tr("Исполнители") : tr("К исполнителю"), systemImage: "person") { Router.shared.artist(of: track) }
            }
            Button(tr("Ещё…"), systemImage: "ellipsis") { store.asked = Asked(track: track, remove: remove) }
        }
    }
}

/// The row under the finger lights up at once and goes out softly.
struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.held, configuration.isPressed).background(.white.opacity(configuration.isPressed ? 0.09 : 0)).animation(configuration.isPressed ? nil : .easeOut(duration: 0.35), value: configuration.isPressed)
    }
}

// ---------- what can be done with a song: one sheet for the whole app

struct Asked: Identifiable { let id = UUID(); let track: Track; var remove: ((Track) -> Void)? }
struct TrackAct: Identifiable { var id: String { name }; let name: String, icon: String; let run: () -> Void }
extension View {
    /// The sheet belongs to whoever is on top: the pages or the player.
    func trackSheet(inPlayer: Bool = false, extra: [TrackAct] = []) -> some View { modifier(TrackSheet(inPlayer: inPlayer, extra: extra)) }
}
private struct TrackSheet: ViewModifier {
    let inPlayer: Bool, extra: [TrackAct]
    func body(content: Content) -> some View {
        let store = Store.shared
        content.sheet(item: Binding(get: { Router.shared.player == inPlayer ? store.asked : nil }, set: { if $0 == nil { store.asked = nil } })) { a in
            Actions(asked: a, extra: extra).presentationDetents([.fraction(0.66), .tall]).presentationDragIndicator(.visible).sheetBack()
        }
        .sheet(item: Binding(get: { Router.shared.player == inPlayer ? store.people : nil }, set: { if $0 == nil { store.people = nil } })) { t in
            PeopleSheet(track: t).presentationDetents([.medium, .tall]).presentationDragIndicator(.visible).sheetBack()
        }
        .sheet(item: Binding(get: { Router.shared.player == inPlayer ? store.shared : nil }, set: { if $0 == nil { store.shared = nil } })) { SystemShare(url: $0).presentationDetents([.medium, .large]) }
        .sheet(item: Binding(get: { Router.shared.player == inPlayer ? store.editing : nil }, set: { if $0 == nil { store.editing = nil } })) { t in
            SongSheet(track: t).presentationDetents([.medium, .tall]).presentationDragIndicator(.visible).sheetBack()
        }
        .sheet(item: Binding(get: { Router.shared.player == inPlayer ? store.cleaning : nil }, set: { if $0 == nil { store.cleaning = nil } })) { t in
            CleanSheet(track: t).presentationDetents([.height(470), .large]).presentationDragIndicator(.visible).sheetBack()
        }
        .sheet(item: Binding(get: { Router.shared.player == inPlayer ? Silence.shared.asks : nil }, set: { if $0 == nil { Silence.shared.asks = nil } })) { t in
            NeedsYouTube(track: t) { Silence.shared.asks = nil }.presentationDetents([.height(440)]).presentationDragIndicator(.visible).sheetBack()
        }
    }
}
private struct Actions: View {
    let asked: Asked, extra: [TrackAct]
    @State private var adding = false
    @State private var more = false
    @State private var saving = false
    private let store = Store.shared
    private let player = Player.shared
    var body: some View {
        let t = asked.track, liked = store.likedIds.contains(t.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Cover(url: t.cover, corner: 9).frame(width: 60)
                    VStack(alignment: .leading, spacing: 2) { Text(t.title).font(.bold(18)).tracking(-0.4).lineLimit(2); Text(t.artist).font(.body(15)).foregroundStyle(Look.dim).lineLimit(1) }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 14)
                if adding {
                    row(tr("Назад"), "chevron.left") { withAnimation(.smooth(duration: 0.3)) { adding = false } }
                    ForEach(store.playlists.filter { $0.owner.isEmpty || $0.canAdd }) { p in
                        Button { close(); add(t, p) } label: {
                            HStack(spacing: 14) { Cover(url: p.cover, corner: 7).frame(width: 40); VStack(alignment: .leading, spacing: 1) { Text(p.title).font(.body(17)); if !p.owner.isEmpty { Text(p.owner).font(.body(13)).foregroundStyle(Look.dim) } }.lineLimit(1); Spacer() }.padding(.horizontal, 20).frame(height: 54).contentShape(.rect)
                        }.buttonStyle(RowPress())
                    }
                } else if saving {
                    // only the owner comes here: which of the two is meant
                    row(tr("Назад"), "chevron.left") { withAnimation(.smooth(duration: 0.3)) { saving = false } }
                    row(tr("Слушать без интернета"), "arrow.down.circle") { close(); store.download(t) }
                    row(tr("Сохранить файлом"), "square.and.arrow.up") { close(); store.handOut(t) }
                } else {
                    if more {
                        row(tr("Назад"),"chevron.left") { more = false }
                        Divider().padding(.horizontal,20)
                        if store.isSaved(t) { row(t.isLocal ? tr("Удалить файл") : tr("Удалить загрузку"), "trash") { close(); store.removeDownload(t) } }
                        else { row(tr("Скачать"), "arrow.down.circle") { if store.isOwner { withAnimation(.smooth(duration: 0.3)) { saving = true } } else { close(); store.download(t) } } }
                        if store.isOwner, store.isSaved(t) { row(tr("Сохранить файлом"), "square.and.arrow.up") { close(); store.handOut(t) } }
                        if !t.isLocal {
                        if store.user != nil {
                            row(tr("Закрепить в профиле для друзей"), "pin") {
                                close()
                                store.attempt {
                                    _ = try await API.shared.post("me/profile-song", ["track": t.body])
                                    store.say(tr("Трек закреплён в профиле"))
                                }
                            }
                        }
                        if let name = Router.names(t.artist).first {
                            row(tr("Заблокировать исполнителя"),"person.slash") { close(); store.hideArtist(t.artistId,name) }
                        }
                        }
                        if store.mayEdit(t) { row(tr("Управлять треком"), "slider.horizontal.3") { close(); later { store.editing = t } } }
                    } else {
                        if !t.isLocal { row(tr("Радио по треку"), "dot.radiowaves.left.and.right") { close(); player.playRadio(t) } }
                        row(tr("Играть следующим"), "text.line.first.and.arrowtriangle.forward") { close(); player.playNext(t) }
                        row(tr("Добавить в очередь"), "text.badge.plus") { close(); player.enqueue(t) }
                        if !t.isLocal {
                            Divider().padding(.horizontal,20)
                            if !t.isLocal { row(liked ? tr("Убрать из любимых") : tr("Мне нравится"), liked ? "heart.fill" : "heart", lit: liked) { close(); store.toggleLike(t) } }
                            if !t.isLocal, !store.playlists.isEmpty { row(tr("Добавить в плейлист"), "music.note.list") { withAnimation(.smooth(duration: 0.3)) { adding = true } } }
                        }
                        Divider().padding(.horizontal,20)
                        row(Router.names(t.artist).count > 1 && !t.isLocal ? tr("Исполнители") : tr("К исполнителю"), "person") { close(); later { Router.shared.artist(of: t) } }
                        if !t.isLocal { row(tr("Открыть альбом"), "square.stack") { close(); Router.shared.after { $0.album(of: t) } } }
                        if !t.isLocal { row(tr("Поделиться"), "square.and.arrow.up") { close(); store.share(t) } }
                        ForEach(extra) { a in row(a.name, a.icon) { close(); Task { try? await Task.sleep(for: .milliseconds(420)); a.run() } } }
                        if let remove = asked.remove { row(tr("Убрать отсюда"), "minus.circle") { close(); remove(t) } }
                        Divider().padding(.horizontal,20)
                        if !t.isLocal { row(tr("Сообщить о цензуре"), "speaker.slash") { close(); if store.user == nil { store.showAuth = true } else { later { store.cleaning = t } } } }
                        row(tr("Ещё действия"),"ellipsis.circle") { more = true }
                    }
                }
            }.foregroundStyle(Look.text).padding(.bottom, 20)
        }.scrollBounceBehavior(.basedOnSize)
        #if targetEnvironment(simulator)
        .onChange(of: Tour.words.choice) { saving = Tour.words.choice }
        #endif
    }
    private func close() { store.asked = nil }
    /// one window goes before the next one comes
    private func later(_ run: @escaping @MainActor () -> Void) { Task { try? await Task.sleep(for: .milliseconds(420)); run() } }
    private func add(_ t: Track, _ p: Playlist) {
        store.attempt {
            try await API.shared.call("PUT", "playlists/\(p.id)/tracks", body: ["track": t.body])
            store.say(tr("Добавлено в «\(p.title)»"))
        }
    }
    private func row(_ name: String, _ icon: String, lit: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 16) { Image(systemName: icon).font(.system(size: 20)).foregroundStyle(lit ? store.accent : .white.opacity(0.78)).frame(width: 28); Text(name).font(.body(17)).tracking(-0.2); Spacer() }
                .padding(.horizontal, 20).frame(height: 52).contentShape(.rect)
        }.buttonStyle(RowPress())
    }
}

struct TrackList: View {
    let tracks: [Track]
    var ranked = false
    var bare = false
    var album = ""
    var remove: ((Track) -> Void)?
    /// only these may be taken out
    var removable: Set<String>?
    /// something else than playing this list
    var quickLike = false
    var tap: ((Int) -> Void)?
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
                TrackRow(track: t, rank: ranked || bare ? i + 1 : nil, bare: bare, album: album, quickLike: quickLike, remove: removable?.contains(t.id) == false ? nil : remove) { if let tap { tap(i) } else { Player.shared.play(tracks, at: i) } }
            }
        }
    }
}

/// Songs four in a column; a swipe brings the next column.
struct Columns: View {
    let tracks: [Track]
    var ranked = false
    var body: some View {
        let list = Array(tracks.prefix(24))
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(Array(stride(from: 0, to: list.count, by: 4)), id: \.self) { from in
                    VStack(spacing: 0) {
                        ForEach(from..<min(from + 4, list.count), id: \.self) { i in TrackRow(track: list[i], rank: ranked ? i + 1 : nil) { Player.shared.play(tracks, at: i) } }
                    }.containerRelativeFrame(.horizontal) { w, _ in w - 34 }
                }
            }.scrollTargetLayout()
        }.scrollTargetBehavior(.viewAligned(limitBehavior: .always)).contentMargins(.trailing, 34, for: .scrollContent).frame(minHeight: 232)
    }
}

struct Shelf<Item: Identifiable, Card: View>: View {
    let items: [Item]
    @ViewBuilder let card: (Item) -> Card
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) { ForEach(items) { card($0) } }.scrollTargetLayout()
        }
        .contentMargins(.horizontal, Look.side, for: .scrollContent).scrollTargetBehavior(.viewAligned)
    }
}

struct Card: View {
    let title: String, note: String, cover: String
    var side: CGFloat = 160
    /// a person, not a record
    var round = false
    var body: some View {
        VStack(alignment: round ? .center : .leading, spacing: 2) {
            Cover(url: cover, size: 400, corner: round ? side / 2 : 10).frame(width: side).padding(.bottom, 6)
            Text(title).font(.medium(14.5)).tracking(-0.15).foregroundStyle(Look.text)
            if !note.isEmpty { Text(note).font(.body(13.5)).foregroundStyle(.white.opacity(0.7)) }
        }.lineLimit(1).frame(width: side)
    }
}

/// Where rows will be in a moment: the page has its shape before its content.
struct Waiting: View {
    var rows = 7
    /// rows without a cover, with a number
    var bare = false
    var ranked = false
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { i in
                HStack(spacing: 13) {
                    if !bare { RoundedRectangle(cornerRadius: 7).frame(width: 48, height: 48) }
                    if bare || ranked { RoundedRectangle(cornerRadius: 4).frame(width: 14, height: 11).frame(width: 23) }
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).frame(width: [168, 124, 190, 142][i % 4], height: 11)
                        RoundedRectangle(cornerRadius: 4).frame(width: [92, 110, 76, 100][i % 4], height: 9)
                    }
                    Spacer()
                }.frame(height: 60).padding(.horizontal, Look.side)
            }
        }.foregroundStyle(.white.opacity(0.09)).phaseAnimator([1.0, 0.45]) { v, k in v.opacity(k) } animation: { _ in .easeInOut(duration: 0.9) }.accessibilityLabel(tr("Загружается"))
    }
}

struct Notice: View {
    let icon: String, title: String, text: String
    var retry: (() -> Void)?
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 34, weight: .regular)).foregroundStyle(Look.dim).padding(.bottom, 6)
            Text(title).font(.bold(20)).foregroundStyle(Look.text)
            Text(text).font(.body(15)).foregroundStyle(Look.dim)
            if let retry { Button(action: retry) { Text(tr("Повторить")).font(.semi(15)).foregroundStyle(Look.onAccent).padding(.horizontal, 6) }.main().padding(.top, 10) }
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.horizontal, 40).padding(.vertical, 44)
    }
}

/// Reads something for a page that already stands: first what was seen last time, then the fresh one, in the same place.
@MainActor @Observable final class Reader<Value> {
    private(set) var value: Value?
    private(set) var error: String?
    /// something was changed: what is on the page stays until the fresh one comes
    func again() { stale = true }
    @ObservationIgnored private var stale = false
    @ObservationIgnored private var last: JSON?
    /// the same answer as the one on the page: nothing is made anew
    private func same(_ o: JSON) -> Bool { if value != nil, let a = last?.raw as? NSObject, let b = o.raw as? NSObject { a == b } else { false } }
    func read(_ key: String, _ make: (JSON) throws -> Value, _ load: () async throws -> JSON) async {
        if stale { stale = false; if let o = try? await load(), !same(o), let v = try? make(o) { last = o; withAnimation(.easeOut(duration: 0.25)) { value = v }; if !key.isEmpty { Recall.keep(key, o) } }; return }
        guard value == nil else { return }
        error = nil
        let born = Date.now
        var before: JSON?
        if !key.isEmpty, let old = await Recall.read(key), let v = try? make(old) { before = old; set(v, born) }
        do {
            let fresh = try await load(), v = try make(fresh)
            last = fresh
            // the same answer as last time: the page is not touched
            if value != nil, let a = before?.raw as? NSObject, let b = fresh.raw as? NSObject, a == b { return }
            // the page is still sliding in: its rows wait until it stands
            let left = 0.42 - Date.now.timeIntervalSince(born)
            if value == nil, left > 0 { try await Task.sleep(for: .seconds(left)) }
            set(v, born)
            if !key.isEmpty { Recall.keep(key, fresh) }
        } catch is CancellationError {} catch { if value == nil { self.error = error.localizedDescription } }
    }
    private func set(_ v: Value, _ born: Date) {
        // what was remembered is there before the page moves
        if value == nil, Date.now.timeIntervalSince(born) < 0.08 { value = v } else { withAnimation(.easeOut(duration: 0.25)) { value = v } }
    }
}
