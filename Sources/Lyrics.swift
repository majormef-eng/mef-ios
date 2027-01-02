import SwiftUI

/// The words of a song. They start at the top; the sung line glides to its place near the top and the ones after it follow.
struct LyricsView: View {
    let track: Track
    /// the finger is on the text
    var touch: () -> Void = {}
    /// nothing but the words
    var bare = false
    @State private var lyrics: Lyrics?
    @State private var failed: String?
    @State private var shift = 0
    @AppStorage("lyricsByLine") private var byLine = false
    init(track: Track, touch: @escaping () -> Void = {}, bare: Bool = false) {
        self.track = track; self.touch = touch; self.bare = bare
        _lyrics = State(initialValue: Store.shared.text(track))
        _shift = State(initialValue: (UserDefaults.standard.dictionary(forKey: "lyricsShift")?[track.id] as? Int) ?? 0)
    }
    var body: some View {
        Group {
            if let l = lyrics {
                let words = l.wordSync
                if !l.lines.isEmpty {
                    let lines = LyricLine.staged(byLine || !words ? l.byLine : l.lines)
                    LyricStage(lines: lines, shift: shift, touch: touch).id(lines)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05), .init(color: .black, location: 0.78), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                        .overlay(alignment: .bottomLeading) { if l.heard { Text(tr("Текст записан на слух, возможны ошибки")).font(.body(12.5)).foregroundStyle(.white.opacity(0.5)).padding(.leading, 28).padding(.trailing, 90).padding(.bottom, 18).opacity(bare ? 0 : 1) } }
                        .overlay(alignment: .bottomTrailing) {
                            Menu {
                                if words { Picker(tr("Подсветка"), selection: $byLine) { Text(tr("По словам")).tag(false); Text(tr("По строкам")).tag(true) } }
                                Section(tr("Сдвиг текста: \(String(format: "%+.1f", Double(shift) / 1000)) с")) {
                                    Button(tr("Текст раньше"), systemImage: "backward") { move(500) }
                                    Button(tr("Текст позже"), systemImage: "forward") { move(-500) }
                                    if shift != 0 { Button(tr("Сбросить")) { move(-shift) } }
                                }
                            } label: { Image(systemName: "textformat.size").frame(width: 24, height: 26) }.soft().padding(.trailing, 20).padding(.bottom, 10).accessibilityLabel(tr("Настройки текста")).opacity(bare ? 0 : 1).allowsHitTesting(!bare)
                        }
                }
                else if !l.plain.isEmpty { ScrollView { Text(l.plain).font(.bold(24)).lineSpacing(9).frame(maxWidth: .infinity, alignment: .leading).padding(28) } }
                else if !l.instrumental, ["needs_audio", "queued", "working"].contains(l.align) { Notice(icon: "waveform.badge.magnifyingglass", title: tr("Слушаю песню и записываю слова"), text: tr("Это займёт несколько минут. Слова появятся сами.")) }
                else { Notice(icon: "quote.bubble", title: l.instrumental ? tr("Здесь без слов") : tr("Текст не найден"), text: l.instrumental ? tr("Это инструментал, просто слушай.") : tr("Для этого трека пока нет слов.")) }
            }
            else if let failed { Notice(icon: "wifi.slash", title: tr("Не загрузилось"), text: failed) { self.failed = nil; Task { await load() } } }
            else { ProgressView().controlSize(.large) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await load() }
    }
    private func move(_ by: Int) {
        shift += by
        var all = UserDefaults.standard.dictionary(forKey: "lyricsShift") ?? [:]
        all[track.id] = shift == 0 ? nil : shift
        UserDefaults.standard.set(all, forKey: "lyricsShift")
    }
    private func load() async {
        do {
            let l = Lyrics(try await Store.shared.lyrics(track))
            // the same words again would begin the page anew
            if lyrics?.lines != l.lines || lyrics?.plain != l.plain { withAnimation(.smooth(duration: 0.45)) { lyrics = l } }
            Store.shared.keep(l, for: track)
            if l.align == "needs_audio" { try await offer() }
            guard ["needs_audio", "queued"].contains(l.align) else { return }
            // the server is timing every word: the lyrics change by themselves when it is done
            while true {
                try await Task.sleep(for: .seconds(15))
                let status = try await API.shared.get("lyrics/status", ["id": track.id])["align"].str
                if status == "ready" || status == "done" { let new = Lyrics(try await Store.shared.lyrics(track)); Store.shared.keep(new, for: track); withAnimation(.smooth(duration: 0.45)) { lyrics = new }; return }
                if status == "failed" || status == "none" {
                    // nothing was heard: the page says so
                    if lyrics?.lines.isEmpty == true { lyrics?.align = "failed" }
                    return
                }
            }
        } catch is CancellationError {} catch { if lyrics == nil { failed = error.localizedDescription } }
    }
    /// the first phone to play a song sends its audio once, and everyone gets the word timings
    private func offer() async throws {
        for _ in 0..<8 {
            if let file = Store.file(track.id, in: Store.music) ?? Store.file(track.id, in: Player.cache), let d = try? await Vault.use(file, { try Data(contentsOf: $0) }), (50_000...25 << 20).contains(d.count) {
                try await API.shared.call("PUT", "lyrics/audio", query: ["id": track.id], raw: d)
                return
            }
            try await Task.sleep(for: .seconds(5))
        }
    }
}

// ---------- the engine
//
// The whole song is known before it plays, so all of its motion is worked out in advance: where the page stands, how
// bright a line is and how far the light has come are smooth functions of one clock, the clock of the song. Core
// Animation plays them outside of the app. Nothing starts when a line begins, so nothing can jerk there, however fast
// the song is: quick lines simply melt into one even glide.

struct LyricStage: UIViewRepresentable {
    let lines: [LyricLine], shift: Int, touch: () -> Void
    func makeUIView(context: Context) -> LyricPage { LyricPage(lines) }
    func updateUIView(_ v: LyricPage, context: Context) { v.shift = shift; v.touch = touch }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LyricPage, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

/// a soft step from 0 to 1 around zero: the shape of every motion here
private func rise(_ t: Double, _ wide: Double) -> Double { 0.5 * (1 + erf(t / (wide * 1.4142))) }

/// one row of text on the page
private struct Strip {
    var text: String, rect: CGRect, from: Double
    var mask: CAGradientLayer?, band: CAGradientLayer?
}
private struct Verse {
    var line: LyricLine, top: CGFloat, height: CGFloat, strips: [Strip], knots: (time: [Double], place: [Double])
    /// the times of its words are known: the light runs through the letters, otherwise the whole line lights up
    let marked: Bool
    let subtitle = CATextLayer()
    let layer = CALayer(), mist = CALayer(), dim = CALayer(), bright = CALayer(), glow = CALayer()
    var drawn = false, armed = false
}

final class LyricPage: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var shift = 0
    var touch: () -> Void = {}
    private final class Scroll: UIScrollView {
        var grab: () -> Void = {}
        override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            let yes = super.gestureRecognizerShouldBegin(g)
            if yes, g === panGestureRecognizer { grab() }
            return yes
        }
    }
    private let lines: [LyricLine]
    private let scroll = Scroll()
    /// holder springs after a jump; song keeps the time; camera is the page
    private let holder = CALayer(), song = CALayer(), camera = CALayer()
    private var verses: [Verse] = []
    private var turns: [(at: Double, by: Double)] = []
    private var glide: CAKeyframeAnimation?
    private var width: CGFloat = 0
    private var link: CADisplayLink?
    private var offset = 0.0, playing = false, frozen = 0.0, off = 0, ticked = 0.0
    private var held = false, free = 0.0, handled = false, spoken = -1
    private static let inset: CGFloat = 24, reading: CGFloat = 30, gap: CGFloat = 25, edge: CGFloat = 16
    /// how long the page takes to turn, and how much before the voice it is in the middle of it
    private static let turn = 0.21, lead = 0.10
    private static let paint = DispatchQueue(label: "lyrics", qos: .userInitiated, attributes: [])
    private static let quiet: [String: CAAction] = ["contents": NSNull(), "position": NSNull(), "transform": NSNull(), "sublayers": NSNull(), "bounds": NSNull(), "opacity": NSNull()]
    #if targetEnvironment(simulator)
    static weak var now: LyricPage?
    private(set) var moved = 0
    var probe: Double { Double(holder.presentation()?.position.y ?? 0) + Double(camera.presentation()?.position.y ?? 0) }
    #endif

    init(_ lines: [LyricLine]) {
        self.lines = lines
        super.init(frame: .zero)
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.alwaysBounceVertical = true
        scroll.delegate = self
        scroll.grab = { [weak self] in self?.grab() }
        addSubview(scroll)
        for l in [holder, song, camera] { l.actions = LyricPage.quiet; l.anchorPoint = .zero }
        scroll.layer.addSublayer(holder); holder.addSublayer(song); song.addSublayer(camera)
        let t = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        t.delegate = self
        scroll.addGestureRecognizer(t)
        isAccessibilityElement = true
        accessibilityTraits = .updatesFrequently
        #if targetEnvironment(simulator)
        LyricPage.now = self
        #endif
    }
    required init?(coder: NSCoder) { nil }
    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate(); link = nil
        guard window != nil else { return }
        // the clock of the app only looks after things: motion does not wait for it
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        l.add(to: .main, forMode: .common)
        link = l
        ticked = 0
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        guard bounds.width > 60, abs(bounds.width - width) > 0.5 else { return }
        width = bounds.width
        still { build() }
    }
    private func still(_ run: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); run(); CATransaction.commit() }

    // ---------- the clock

    private var now: Double { playing ? CACurrentMediaTime() * Double(song.speed) + offset : frozen }
    private func set(_ time: Double, _ run: Bool) {
        playing = run; frozen = time
        let rate = run ? Player.shared.speed : 0
        offset = time - CACurrentMediaTime() * Double(rate)
        let outer = holder.convertTime(CACurrentMediaTime(), from: nil)
        song.speed = rate
        song.beginTime = 0
        song.timeOffset = run ? time - outer * Double(rate) : time
    }
    @objc private func tick(_ link: CADisplayLink) {
        guard !verses.isEmpty, bounds.height > 0 else { return }
        let dt = ticked == 0 ? 0 : min(0.2, link.timestamp - ticked)
        ticked = link.timestamp
        let p = Player.shared, time = p.time + Double(shift) / 1000, run = p.playing && !p.buffering, error = time - now
        still {
            var jumped = false
            if run != playing || (run && song.speed != p.speed) || abs(error) > (run ? 0.3 : 0.01) {
                jumped = abs(error) > 0.3
                let old = page(now)
                set(time, run)
                // a jump in the song: the page follows it softly, but does not fly across half of the text
                let by = page(time) - old
                if !handled, abs(by) > 1, abs(by) < Double(bounds.height) * 1.4 { spring(by) }
                off = 0
            } else if abs(error) > 0.045 {
                // the sound card's clock wanders a little: it is believed when it says the same several times
                off += 1
                if off > 8 {
                    set(time - error * 0.4, run)
                    #if targetEnvironment(simulator)
                    moved += 1
                    #endif
                }
            } else { off = 0 }
            care(all: jumped)
        }
        if handled, !held, run { free -= dt; if free <= 0 { release() } }
        let i = max(0, index(now))
        if i != spoken { spoken = i; accessibilityLabel = lines[i].text }
    }
    /// the last line that has begun
    private func index(_ now: Double) -> Int {
        let t = Int(now * 1000)
        var low = 0, high = lines.count
        while low < high { let mid = (low + high) / 2; if lines[mid].start <= t { low = mid + 1 } else { high = mid } }
        return low - 1
    }

    // ---------- the page

    private static var font: UIFont { UIFont.systemFont(ofSize: min(40, UIFontMetrics(forTextStyle: .title1).scaledValue(for: 31)), weight: .bold) }
    private static var soft: Double { Double(font.pointSize) * 0.85 }
    private static var tail: Double { Double(font.pointSize) * 2.6 }
    private static var rate: CAFrameRateRange { Economy.shared.frames ? CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60) : CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120) }
    private static func wide(_ t: String, _ font: UIFont) -> CGFloat { (t as NSString).size(withAttributes: [.font: font]).width }
    private struct Word { var text: String, start: Double, end: Double, glued = false, letters: [Double] = [] }
    /// the words of a line with their times, in seconds; one that is longer than the page is cut
    private static func words(_ line: LyricLine, _ font: UIFont, _ room: CGFloat) -> [Word] {
        var out: [Word] = []
        if line.words.isEmpty {
            // only the line is timed: the light runs evenly through its letters, a little faster than anybody sings
            let list = line.text.split(separator: " ").map(String.init), count = max(1, list.reduce(0) { $0 + $1.count })
            let pace = min(0.075, max(0.4, Double(line.end - line.start) / 1000 * 0.8) / Double(count))
            var at = Double(line.start) / 1000
            for w in list { let long = pace * Double(w.count); out.append(Word(text: w, start: at, end: at + long)); at += long }
        } else {
            for (i, w) in line.words.enumerated() {
                let text = w.text.trimmingCharacters(in: .whitespaces)
                if text.isEmpty { continue }
                let least = w.start + 60
                let next = i + 1 < line.words.count ? max(line.words[i + 1].start, least) : max(w.end, w.start + 80)
                let own = w.letters.count == text.count ? w.letters.map { Double($0) / 1000 } : []
                out.append(Word(text: text, start: Double(w.start) / 1000, end: Double(min(max(w.end, least), next)) / 1000, letters: own))
            }
        }
        return out.flatMap { w -> [Word] in
            let long = wide(w.text, font)
            guard long > room else { return [w] }
            let parts = Int(ceil(long / (room * 0.9))), letters = Array(w.text), step = max(1, Int(ceil(Double(letters.count) / Double(parts)))), pace = (w.end - w.start) / Double(letters.count)
            return stride(from: 0, to: letters.count, by: step).map { i in
                let to = min(letters.count, i + step)
                return Word(text: String(letters[i..<to]), start: w.start + pace * Double(i), end: w.start + pace * Double(to), glued: to < letters.count)
            }
        }
    }
    private func build() {
        verses.forEach { $0.layer.removeFromSuperlayer() }
        verses = []; turns = []
        camera.removeAllAnimations()
        let font = LyricPage.font, room = width - LyricPage.inset * 2 - 4, leading = ceil(font.lineHeight * 1.04)
        var top = LyricPage.reading
        for line in lines {
            var strips: [Strip] = [], time: [Double] = [], place: [Double] = []
            var height: CGFloat = 44
            if !line.note {
                var row = "", y: CGFloat = 0, before = 0.0
                func close() {
                    guard !row.isEmpty else { return }
                    let long = ceil(LyricPage.wide(row, font))
                    strips.append(Strip(text: row, rect: CGRect(x: 0, y: y, width: long, height: leading), from: before))
                    before += Double(long); y += leading; row = ""
                }
                func knot(_ t: Double, _ x: Double) {
                    if let l = time.last, t <= l + 0.012 { place[place.count - 1] = max(place[place.count - 1], x) } else { time.append(t); place.append(x) }
                }
                let all = LyricPage.words(line, font, room)
                var glued = false
                for (i, w) in all.enumerated() {
                    if !row.isEmpty, LyricPage.wide(row + (glued ? "" : " ") + w.text, font) > room { close() }
                    if !row.isEmpty, !glued { row += " " }
                    let begin = row
                    knot(w.start, before + Double(LyricPage.wide(row, font)))
                    // the light goes from letter to letter as they are sung; a held one holds it
                    if w.letters.count > 2 {
                        var said = begin, last = w.start
                        for (n, c) in w.text.enumerated() {
                            let at = w.letters[n]
                            if n > 0, at > last + 0.03, at < w.end - 0.03 { knot(at, before + Double(LyricPage.wide(said, font))); last = at }
                            said.append(c)
                        }
                    }
                    row += w.text
                    // a short breath between two words does not stop the light, a real pause does
                    if i + 1 == all.count || all[i + 1].start - w.end > 0.3 { knot(max(w.end, w.start + 0.08), before + Double(LyricPage.wide(row, font))) }
                    glued = w.glued
                }
                close()
                height = max(leading, y)
            }
            let v = Verse(line: line, top: top, height: height, strips: strips, knots: (time, place), marked: line.note || !line.words.isEmpty)
            v.layer.frame = CGRect(x: LyricPage.inset, y: top, width: room, height: height)
            for l in [v.mist, v.dim, v.bright, v.glow] { l.frame = v.layer.bounds; v.layer.addSublayer(l) }
            for l in [v.layer, v.mist, v.dim, v.bright, v.glow] { l.actions = LyricPage.quiet }
            v.mist.opacity = 0; v.dim.opacity = 0.4; v.bright.opacity = 0; v.glow.opacity = 0
            if !line.translation.isEmpty {
                let subFont = UIFont.systemFont(ofSize: font.pointSize * 0.68, weight: .medium)
                let string = NSAttributedString(string: line.translation, attributes: [.font:subFont,.foregroundColor:UIColor.white])
                let size = string.boundingRect(with:CGSize(width:room,height:10000),options:[.usesLineFragmentOrigin,.usesFontLeading],context:nil)
                let sub = v.subtitle
                sub.string = string
                sub.isWrapped = true
                sub.contentsScale = traitCollection.displayScale
                sub.actions = LyricPage.quiet
                sub.opacity = 0.29
                sub.frame = CGRect(x:0,y:height+font.pointSize*0.18,width:room,height:ceil(size.height)+3)
                v.layer.addSublayer(sub)
                height = sub.frame.maxY
            }
            camera.addSublayer(v.layer)
            verses.append(v)
            top += height + LyricPage.gap
        }
        for i in verses.indices.dropFirst() { turns.append((at: Double(verses[i].line.start) / 1000 - LyricPage.lead, by: Double(verses[i].top - verses[i - 1].top))) }
        scroll.contentSize = CGSize(width: width, height: top + 500)
        glide = path()
        if !handled { follow() }
        let p = Player.shared
        set(p.time + Double(shift) / 1000, p.playing && !p.buffering)
        for i in verses.indices { shine(i) }
        care(all: true)
    }
    /// where the page stands at a moment of the song: every line pushes it a little, and quick pushes run together
    private func page(_ t: Double) -> Double {
        let near = LyricPage.turn * 4
        var y = 0.0
        for k in turns { if t - k.at > near { y += k.by } else if t - k.at > -near { y += k.by * rise(t - k.at, LyricPage.turn) } else { break } }
        return y
    }
    private func path() -> CAKeyframeAnimation? {
        guard let last = turns.last else { return nil }
        let near = LyricPage.turn * 4, long = last.at + near + 1, step = 1.0 / 60
        var keys: [NSNumber] = [0], values: [NSNumber] = [0], done = 0.0, first = 0, t = 0.0, was = 0.0
        while t < long {
            while first < turns.count, t - turns[first].at > near { done += turns[first].by; first += 1 }
            // nothing moves before the next line: one straight piece
            if first < turns.count, turns[first].at - near > t + step {
                keys.append(NSNumber(value: t / long)); values.append(NSNumber(value: -done))
                t = turns[first].at - near
            }
            var y = done, i = first
            while i < turns.count, t - turns[i].at > -near { y += turns[i].by * rise(t - turns[i].at, LyricPage.turn); i += 1 }
            if t > was { keys.append(NSNumber(value: t / long)); values.append(NSNumber(value: -y)); was = t }
            t += step
        }
        keys.append(1); values.append(NSNumber(value: -turns.reduce(0) { $0 + $1.by }))
        let a = CAKeyframeAnimation(keyPath: "position.y")
        a.keyTimes = keys; a.values = values; a.calculationMode = .linear
        a.beginTime = 0.0001; a.duration = long; a.fillMode = .both; a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = LyricPage.rate
        return a
    }
    private func follow() { if let glide { camera.add(glide, forKey: "page") } }
    /// Added to the motion of the song: what the page still has to catch up with.
    private func spring(_ by: Double) {
        let a = CASpringAnimation(keyPath: "position.y")
        a.mass = 1; a.stiffness = 60; a.damping = 15.5
        a.isAdditive = true; a.fromValue = by; a.toValue = 0; a.duration = a.settlingDuration
        a.preferredFrameRateRange = LyricPage.rate
        holder.add(a, forKey: "spring\(serial)")
        serial += 1
    }
    private var serial = 0

    // ---------- the light, all of it in the time of the song

    private func add(_ a: CAKeyframeAnimation, _ to: CALayer, _ key: String, _ times: [Double]) {
        guard let from = times.first, let end = times.last, end > from else { return }
        // zero means "now" to Core Animation
        let begin = max(0.0001, from), long = end - begin
        a.keyTimes = times.map { NSNumber(value: min(1, max(0, ($0 - begin) / long))) }
        a.calculationMode = .linear
        a.beginTime = begin; a.duration = long; a.fillMode = .both; a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = LyricPage.rate
        to.add(a, forKey: key)
    }
    /// how bright a whole line is: it comes up before its first word and goes down as the next one comes up
    private func shine(_ i: Int) {
        let v = verses[i], from = Double(v.line.start) / 1000, end = max(from + 0.2, i + 1 < verses.count ? Double(verses[i + 1].line.start) / 1000 : from + 600)
        let last = max(v.knots.time.last ?? 0, from), out = v.line.note ? Double(v.line.end) / 1000 : v.marked ? min(end, last + 2.5) : min(end, from + 9)
        func times(_ a: Double, _ b: Double) -> [Double] { stride(from: a, through: b, by: 1.0 / 30).map { $0 } }
        var t = times(from - 0.5, from + 0.4)
        t += times(max(t.last! + 0.03, out - 0.4), max(t.last! + 0.1, out + 0.9))
        let on = t.map { rise($0 - from + 0.08, 0.13) * (1 - rise($0 - out - 0.18, 0.2)) }
        focus(i, out)
        if !v.line.translation.isEmpty {
            let subtitle = CAKeyframeAnimation(keyPath:"opacity")
            subtitle.values = on.map { NSNumber(value:0.29 + 0.48 * $0) }
            add(subtitle,v.subtitle,"translation",t)
        }
        for (l, low, high) in v.marked ? [(v.bright, 0.0, 1.0), (v.glow, 0.0, 1.0)] : [(v.bright, 0.0, 1.0)] {
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = on.map { NSNumber(value: low + (high - low) * $0) }
            add(a, l, "shine", t)
        }
    }
    /// Near the sung line the words are sharp, further away they go out of focus: two pictures of a line change places,
    /// a little with every line that is sung. Nothing is blurred on the way.
    private func focus(_ i: Int, _ out: Double) {
        let v = verses[i], sharp = [0.5, 0.30, 0.07, 0], mist = [0.0, 0.16, 0.34, 0.27]
        func step(_ k: Int) -> Double { Double(verses[k].line.start) / 1000 - 0.08 }
        // how far the line is from the sung one after each beginning around it
        let first = max(0, i - 4), last = min(verses.count - 1, i + 4)
        guard last > first else { return }
        var t: [Double] = [], a: [Double] = [], b: [Double] = []
        func at(_ far: Int, _ list: [Double]) -> Double { list[min(3, abs(far))] }
        var from = first
        t.append(max(0, step(first) - 0.6)); a.append(at(i - first, sharp)); b.append(at(i - first, mist))
        for k in (first + 1)...last {
            let when = step(k), next = k < last ? step(k + 1) : when + 10
            // quick lines share one soft change
            let wide = min(0.34, max(0.12, (next - when) * 0.45))
            for s in stride(from: -2.4, through: 2.4, by: 0.6) {
                let x = when + s * wide * 0.5
                guard x > t.last! + 0.004 else { continue }
                let p = rise(s, 1)
                t.append(x)
                a.append(at(i - from, sharp) + (at(i - k, sharp) - at(i - from, sharp)) * p)
                b.append(at(i - from, mist) + (at(i - k, mist) - at(i - from, mist)) * p)
            }
            from = k
        }
        for (l, list) in [(v.dim, a), (v.mist, b)] {
            let m = CAKeyframeAnimation(keyPath: "opacity")
            m.values = list.map { NSNumber(value: $0) }
            add(m, l, "focus", t)
        }
    }
    /// under a finger the whole text is sharp
    private func sharpen(_ on: Bool) {
        for i in verses.indices {
            let v = verses[i]
            if on {
                let a = v.dim.presentation()?.opacity ?? v.dim.opacity, b = v.mist.presentation()?.opacity ?? v.mist.opacity
                v.dim.removeAnimation(forKey: "focus"); v.mist.removeAnimation(forKey: "focus")
                v.dim.opacity = 0.42; v.mist.opacity = 0
                for (l, from) in [(v.dim, a), (v.mist, b)] {
                    let f = CABasicAnimation(keyPath: "opacity")
                    f.fromValue = from; f.toValue = l.opacity; f.duration = 0.25
                    l.add(f, forKey: "reading")
                }
            } else {
                v.dim.removeAnimation(forKey: "reading"); v.mist.removeAnimation(forKey: "reading")
                focus(i, 0)
            }
        }
    }
    /// the front of the light runs through the rows of a line on one softened curve
    private func arm(_ i: Int) {
        guard !verses[i].armed, verses[i].drawn else { return }
        verses[i].armed = true
        let v = verses[i]
        if v.line.note { return fill(v) }
        guard v.marked, let first = v.knots.time.first, let last = v.knots.time.last, let total = v.knots.place.last else { return }
        let soft = LyricPage.soft, tail = LyricPage.tail, edge = Double(LyricPage.edge), step = 1.0 / 60, begin = first - 0.35, end = max(last, first + 0.1)
        let count = Int((end + 0.9 - begin) / step)
        let curve = Sweep(v.knots.time, v.knots.place)
        let raw = (0...count).map { k -> Double in
            let t = begin + Double(k) * step
            if t < first { return -soft + soft * max(0, 1 - (first - t) / 0.2) }
            if t > end { let k = min(1, (t - end) / 0.5); return total + (soft + tail) * k * k * (3 - 2 * k) }
            return curve.at(t)
        }
        // singers are uneven, the eye wants an even light: a running mean, three times, is a bell of about 80 ms
        let front = LyricPage.even(LyricPage.even(LyricPage.even(raw, 5), 5), 5)
        let times = (0...count).map { begin + Double($0) * step }
        for s in v.strips {
            guard let mask = s.mask, let band = s.band else { continue }
            let wide = Double(s.rect.width) + edge * 2
            for (l, low, high, back) in [(mask, -soft, wide + soft, 0.0), (band, -tail / 2, wide + tail / 2, tail * 0.26)] {
                let all = front.map { min(high, max(low, $0 - s.from + edge - back)) }
                // a row has nothing to do while the light is on another one
                let a = max(0, (all.firstIndex { $0 > low } ?? 0) - 1), b = min(count, (all.firstIndex { $0 >= high } ?? count) + 1)
                guard b > a else { continue }
                let move = CAKeyframeAnimation(keyPath: "position.x")
                move.values = all[a...b].map { NSNumber(value: $0) }
                add(move, l, "light", Array(times[a...b]))
            }
        }
    }
    private static func even(_ v: [Double], _ r: Int) -> [Double] {
        var sum = v[0] * Double(r + 1) + (1...r).reduce(0) { $0 + v[min(v.count - 1, $1)] }
        return v.indices.map { i in
            defer { sum += v[min(v.count - 1, i + r + 1)] - v[max(0, i - r)] }
            return sum / Double(r * 2 + 1)
        }
    }

    // ---------- the pictures

    /// Pictures and light for the lines that come soon, one line at a time; the far ones give their memory back.
    private func care(all: Bool = false) {
        let y = handled ? Double(scroll.contentOffset.y) : page(now), h = Double(bounds.height > 0 ? bounds.height : 700)
        var left = all ? 40 : 1
        for i in verses.indices {
            let v = verses[i], near = Double(v.top + v.height) > y - h * 0.6 && Double(v.top) < y + h * 1.8
            if near, !v.drawn, left > 0 { draw(i); left -= 1 }
            else if !near, v.drawn, Double(v.top + v.height) < y - h * 1.6 || Double(v.top) > y + h * 2.8 { drop(i) }
        }
        let here = max(0, index(now))
        for i in max(0, here - 2)..<min(verses.count, here + (all ? 3 : 6)) where verses[i].drawn && !verses[i].armed && left > 0 { arm(i); left -= 1 }
    }
    private func drop(_ i: Int) {
        verses[i].drawn = false; verses[i].armed = false
        for l in [verses[i].mist, verses[i].dim, verses[i].bright, verses[i].glow] { l.sublayers = nil }
        for k in verses[i].strips.indices { verses[i].strips[k].mask = nil; verses[i].strips[k].band = nil }
    }
    private func draw(_ i: Int) {
        verses[i].drawn = true
        if verses[i].line.note { return pour(verses[i]) }
        let font = LyricPage.font, edge = LyricPage.edge, soft = CGFloat(LyricPage.soft), tail = CGFloat(LyricPage.tail), scale = traitCollection.displayScale
        for k in verses[i].strips.indices {
            let s = verses[i].strips[k], box = s.rect.insetBy(dx: -edge, dy: -edge)
            let mist = CALayer(), dim = CALayer(), bright = CALayer(), glow = CALayer(), mask = CAGradientLayer(), band = CAGradientLayer(), marked = verses[i].marked
            for l in [mist, dim, bright, glow] { l.actions = LyricPage.quiet; l.frame = box; l.contentsScale = scale }
            let long = (box.width + soft * 2) * 2
            for (m, w) in [(mask, long), (band, tail)] {
                m.actions = LyricPage.quiet
                m.startPoint = CGPoint(x: 0, y: 0.5); m.endPoint = CGPoint(x: 1, y: 0.5)
                m.bounds = CGRect(x: 0, y: 0, width: w, height: box.height)
                m.position = CGPoint(x: -max(soft, tail), y: box.height / 2)
            }
            // full on the left of the front, nothing on the right, an S between
            let s0 = soft / long
            mask.colors = [1, 1, 0.9, 0.5, 0.1, 0, 0].map { UIColor.white.withAlphaComponent($0).cgColor }
            mask.locations = [0, 0.5 - s0, 0.5 - s0 * 0.55, 0.5, 0.5 + s0 * 0.55, 0.5 + s0, 1].map { NSNumber(value: Double($0)) }
            band.colors = [0, 0.12, 0.5, 0.85, 0.5, 0.1, 0].map { UIColor.white.withAlphaComponent($0).cgColor }
            band.locations = [0, 0.2, 0.46, 0.7, 0.85, 0.95, 1]
            if marked { bright.mask = mask; glow.mask = band; verses[i].strips[k].mask = mask; verses[i].strips[k].band = band }
            verses[i].mist.addSublayer(mist); verses[i].dim.addSublayer(dim); verses[i].bright.addSublayer(bright); verses[i].glow.addSublayer(glow)
            LyricPage.paint.async {
                func picture(_ halo: Bool) -> CGImage? {
                    let f = UIGraphicsImageRendererFormat(); f.scale = scale; f.opaque = false
                    return UIGraphicsImageRenderer(size: box.size, format: f).image { _ in
                        var how: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white.withAlphaComponent(halo ? 1 : 0.94)]
                        if halo { let s = NSShadow(); s.shadowBlurRadius = 10; s.shadowOffset = .zero; s.shadowColor = UIColor.white.withAlphaComponent(0.7); how[.shadow] = s }
                        (s.text as NSString).draw(at: CGPoint(x: edge, y: edge), withAttributes: how)
                    }.cgImage
                }
                /// the same words out of focus: only their shadow is drawn, the letters themselves stand outside of the picture
                func soft() -> CGImage? {
                    let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
                    return UIGraphicsImageRenderer(size: box.size, format: f).image { _ in
                        let s1 = NSShadow(); s1.shadowBlurRadius = 7; s1.shadowOffset = CGSize(width: 4000, height: 0); s1.shadowColor = UIColor.white
                        (s.text as NSString).draw(at: CGPoint(x: edge - 4000, y: edge), withAttributes: [.font: font, .foregroundColor: UIColor.white, .shadow: s1])
                    }.cgImage
                }
                let plain = picture(false), halo = marked ? picture(true) : nil, fog = soft()
                DispatchQueue.main.async {
                    CATransaction.begin(); CATransaction.setDisableActions(true)
                    mist.contents = fog; dim.contents = plain; bright.contents = plain; glow.contents = halo
                    CATransaction.commit()
                }
            }
        }
    }
    /// a stretch without words: the note fills like a glass until the voice comes back
    private func pour(_ v: Verse) {
        let k: CGFloat = 1.75, path = LyricPage.shape.applying(CGAffineTransform(translationX: -5, y: -1).concatenating(CGAffineTransform(scaleX: k, y: k))).cgPath
        let base = CAShapeLayer(), full = CAShapeLayer(), water = CAShapeLayer()
        for l in [base, full, water] { l.actions = LyricPage.quiet; l.fillColor = UIColor.white.cgColor }
        base.path = path; full.path = path
        full.fillColor = UIColor(Store.shared.accent).cgColor
        // the surface is a wave wider than the note: it slides sideways while it rises
        let wave = UIBezierPath(), long: CGFloat = 26
        wave.move(to: CGPoint(x: -long, y: 60))
        for x in stride(from: -long, through: long * 3, by: 1) { wave.addLine(to: CGPoint(x: x, y: 1.7 * sin(x / long * 2 * .pi))) }
        wave.addLine(to: CGPoint(x: long * 3, y: 60)); wave.close()
        water.path = wave.cgPath
        water.position = CGPoint(x: 0, y: 42)
        full.mask = water
        v.dim.addSublayer(base); v.bright.addSublayer(full)
    }
    private func fill(_ v: Verse) {
        guard let water = v.bright.sublayers?.first?.mask else { return }
        let from = Double(v.line.start) / 1000, end = max(from + 0.5, Double(v.line.end) / 1000)
        let up = CAKeyframeAnimation(keyPath: "position.y"); up.values = [42, -3]
        add(up, water, "rise", [from, end])
        let run = CABasicAnimation(keyPath: "position.x"); run.fromValue = 0; run.toValue = -26; run.duration = 1.6; run.repeatCount = Float((end - from) / 1.6) + 1
        run.beginTime = max(0.0001, from); run.isRemovedOnCompletion = false
        water.add(run, forKey: "run")
    }
    private static let shape: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 9.2, y: 4.6)); p.addQuadCurve(to: CGPoint(x: 10.3, y: 3.3), control: CGPoint(x: 9.2, y: 3.5))
        p.addLine(to: CGPoint(x: 18.6, y: 1.7)); p.addQuadCurve(to: CGPoint(x: 20, y: 2.8), control: CGPoint(x: 20, y: 1.4))
        for (x, y) in [(20, 16.3), (17.4, 16.3), (17.4, 7.2), (11.8, 8.3), (11.8, 18.8), (9.2, 18.8)] { p.addLine(to: CGPoint(x: x, y: y)) }
        p.closeSubpath()
        return p.union(Path(ellipseIn: CGRect(x: 13.2, y: 12.9, width: 6.8, height: 6.8))).union(Path(ellipseIn: CGRect(x: 5, y: 15.4, width: 6.8, height: 6.8)))
    }()

    // ---------- the finger

    /// the page passes from the song into the hand without moving
    private func grab() {
        guard !handled else { return }
        let y = page(now) - Double(holder.presentation()?.position.y ?? 0)
        still {
            handled = true
            holder.removeAllAnimations(); camera.removeAnimation(forKey: "page")
            scroll.contentOffset.y = max(0, CGFloat(y))
            sharpen(true)
        }
    }
    /// and back
    private func release() {
        guard handled else { return }
        let by = page(now) - Double(scroll.contentOffset.y)
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        still {
            handled = false; held = false
            scroll.contentOffset.y = 0
            follow()
            sharpen(false)
            if abs(by) > 1 { spring(by) }
        }
    }
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        touch()
        let y = Double(g.location(in: scroll).y) + (handled ? 0 : page(now))
        guard let v = verses.first(where: { y > Double($0.top) - 12 && y < Double($0.top + $0.height) + 12 }) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        // from the hand first: then the jump is one soft motion
        if handled { release() }
        Player.shared.seek(Double(max(0, v.line.start - shift)) / 1000)
    }
    func scrollViewWillBeginDragging(_ v: UIScrollView) { held = true; touch() }
    func scrollViewDidEndDragging(_ v: UIScrollView, willDecelerate on: Bool) { if !on { rest() } }
    func scrollViewDidEndDecelerating(_ v: UIScrollView) { rest() }
    func scrollViewDidScroll(_ v: UIScrollView) { if handled { still { care() } } }
    /// the reader keeps the page for a few seconds
    private func rest() { held = false; free = 3.2 }
}

/// a monotone cubic curve through the beginnings and the ends of the words: the light does not stop dead between them
struct Sweep {
    private let t: [Double], v: [Double]
    private var m: [Double] = []
    init(_ t: [Double], _ v: [Double]) {
        self.t = t; self.v = v
        guard t.count > 1 else { return }
        var d: [Double] = []
        for k in 1..<t.count { let rise: Double = v[k] - v[k - 1], run: Double = t[k] - t[k - 1]; d.append(rise / run) }
        m = [d[0]]
        for i in 1..<t.count {
            if i == d.count { m.append(d[i - 1]); break }
            let a: Double = d[i - 1], b: Double = d[i]
            m.append(a * b <= 0 ? 0 : 2 * a * b / (a + b))
        }
    }
    func at(_ now: Double) -> Double {
        guard t.count > 1, now > t[0] else { return v.first ?? 0 }
        guard now < t[t.count - 1] else { return v[v.count - 1] }
        var i = 0
        while now > t[i + 1] { i += 1 }
        let h: Double = t[i + 1] - t[i]
        let x: Double = (now - t[i]) / h
        let x2: Double = x * x, x3: Double = x2 * x
        let a: Double = (2 * x3 - 3 * x2 + 1) * v[i]
        let b: Double = (x3 - 2 * x2 + x) * h * m[i]
        let c: Double = (3 * x2 - 2 * x3) * v[i + 1]
        let e: Double = (x3 - x2) * h * m[i + 1]
        return a + b + c + e
    }
}
