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
    var body: some View {
        Group {
            if let l = lyrics {
                let words = l.lines.contains { !$0.words.isEmpty }
                if !l.lines.isEmpty {
                    let lines = LyricLine.staged(byLine && !l.byLine.isEmpty ? l.byLine : l.lines)
                    LyricStage(lines: lines, shift: shift, touch: touch).id(lines)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05), .init(color: .black, location: 0.78), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                        .overlay(alignment: .topTrailing) {
                            Menu {
                                if words { Picker("Подсветка", selection: $byLine) { Text("По словам").tag(false); Text("По строкам").tag(true) } }
                                Section("Сдвиг текста: \(String(format: "%+.1f", Double(shift) / 1000)) с") {
                                    Button("Текст раньше", systemImage: "backward") { move(500) }
                                    Button("Текст позже", systemImage: "forward") { move(-500) }
                                    if shift != 0 { Button("Сбросить") { move(-shift) } }
                                }
                            } label: { Image(systemName: "textformat.size").frame(width: 24, height: 26) }.soft().padding(.trailing, 20).accessibilityLabel("Настройки текста").opacity(bare ? 0 : 1).allowsHitTesting(!bare)
                        }
                }
                else if !l.plain.isEmpty { ScrollView { Text(l.plain).font(.bold(24)).lineSpacing(9).frame(maxWidth: .infinity, alignment: .leading).padding(28) } }
                else { Notice(icon: "quote.bubble", title: l.instrumental ? "Здесь без слов" : "Текст не найден", text: l.instrumental ? "Это инструментал, просто слушай." : "Для этого трека пока нет слов.") }
            }
            else if let failed { Notice(icon: "wifi.slash", title: "Не загрузилось", text: failed) { self.failed = nil; Task { await load() } } }
            else { ProgressView().controlSize(.large) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { shift = (UserDefaults.standard.dictionary(forKey: "lyricsShift")?[track.id] as? Int) ?? 0; await load() }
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
            withAnimation(.smooth(duration: 0.45)) { lyrics = l }
            if l.align == "needs_audio" { try await offer() }
            guard ["needs_audio", "queued"].contains(l.align) else { return }
            // the server is timing every word: the lyrics change by themselves when it is done
            while true {
                try await Task.sleep(for: .seconds(15))
                let status = try await API.shared.get("lyrics/status", ["id": track.id])["align"].str
                if status == "ready" || status == "done" { let new = Lyrics(try await Store.shared.lyrics(track)); withAnimation(.smooth(duration: 0.45)) { lyrics = new }; return }
                if status == "failed" || status == "none" { return }
            }
        } catch is CancellationError {} catch { if lyrics == nil { failed = error.localizedDescription } }
    }
    /// the first phone to play a song sends its audio once, and everyone gets the word timings
    private func offer() async throws {
        for _ in 0..<8 {
            if let file = Store.file(track.id, in: Store.music) ?? Store.file(track.id, in: Player.cache), let d = try? Data(contentsOf: file), (50_000...25 << 20).contains(d.count) {
                try await API.shared.call("PUT", "lyrics/audio", query: ["id": track.id], raw: d)
                return
            }
            try await Task.sleep(for: .seconds(5))
        }
    }
}

// ---------- the engine
//
// Nothing is drawn while a song plays. Every line is drawn once into a picture; the pictures and the light that runs
// over them are moved by Core Animation, outside of the app, at the full rate of the screen. The app only says, ten or
// so times a second, which line is sung now. A busy main thread cannot make the words stutter.

private struct LyricStage: UIViewRepresentable {
    let lines: [LyricLine], shift: Int, touch: () -> Void
    func makeUIView(context: Context) -> LyricPage { LyricPage(lines) }
    func updateUIView(_ v: LyricPage, context: Context) { v.shift = shift; v.touch = touch }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LyricPage, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

/// One line: a dim picture, and the same picture cut into words that light up. All of its animations live in the time of the song.
private final class LyricRow: CALayer {
    struct Piece { var text: String, rect: CGRect, from: CGFloat, start: Double, end: Double }
    private(set) var line: LyricLine!
    private(set) var pieces: [Piece] = []
    private(set) var knots: (time: [Double], place: [Double]) = ([], [])
    private(set) var note = false
    var drawn = false, armed = false
    /// holds everything that follows the song: its clock is the clock of the song
    let song = CALayer(), dim = CALayer(), bright = CALayer(), glow = CALayer()
    struct Lit {
        var dim: CALayer, bright: CALayer, glow: CALayer, mask: CAGradientLayer, band: CAGradientLayer
        /// the letters: where the middle of each one is, and its dim and its white picture
        var letters: [(at: CGFloat, dim: CALayer, bright: CALayer)] = []
    }
    var words: [Lit] = []

    convenience init(_ line: LyricLine, pieces: [Piece], size: CGSize) {
        self.init()
        self.line = line; self.pieces = pieces; note = line.note
        actions = ["position": NSNull(), "bounds": NSNull(), "opacity": NSNull(), "transform": NSNull()]
        bounds = CGRect(origin: .zero, size: size)
        anchorPoint = CGPoint(x: 0, y: 0.5)
        for l in [song, dim, bright, glow] { l.frame = bounds; l.actions = ["opacity": NSNull(), "sublayers": NSNull(), "position": NSNull(), "bounds": NSNull()] }
        addSublayer(song); song.addSublayer(dim); song.addSublayer(bright); bright.addSublayer(glow)
        dim.opacity = 0.42; bright.opacity = 0
        // one light runs through the whole line; it passes the beginnings and the ends of the words when the voice does
        func knot(_ t: Double, _ x: Double) {
            if let l = knots.time.last, t <= l + 0.001 { knots.place[knots.place.count - 1] = max(knots.place[knots.place.count - 1], x) } else { knots.time.append(t); knots.place.append(x) }
        }
        for p in pieces { knot(p.start, p.from); knot(max(p.end, p.start + 0.06), p.from + p.rect.width) }
    }
    override init() { super.init() }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }
}

private final class LyricPage: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var shift = 0
    var touch: () -> Void = {}
    private let lines: [LyricLine]
    private let scroll = UIScrollView(), host = CALayer()
    private var rows: [LyricRow] = []
    private var tops: [CGFloat] = []
    private var width: CGFloat = 0, height: CGFloat = 0
    private var link: CADisplayLink?
    private var active = -2, voice = -2, held = false, free = 0.0, ticked = 0.0, playing = false, synced = 0.0
    private var spoken = -2
    private static let inset: CGFloat = 28, reading: CGFloat = 34, gap: CGFloat = 26, lead = 0.30
    private static let paint = DispatchQueue(label: "lyrics", qos: .userInitiated, attributes: .concurrent)

    init(_ lines: [LyricLine]) {
        self.lines = lines
        super.init(frame: .zero)
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.alwaysBounceVertical = true
        scroll.delegate = self
        addSubview(scroll)
        host.actions = ["sublayers": NSNull()]
        scroll.layer.addSublayer(host)
        let t = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        t.delegate = self
        scroll.addGestureRecognizer(t)
        isAccessibilityElement = true
        accessibilityTraits = .updatesFrequently
    }
    required init?(coder: NSCoder) { nil }
    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate(); link = nil
        guard window != nil else { return }
        // the clock of the app only watches for the next line: the motion itself does not wait for it
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
        l.add(to: .main, forMode: .common)
        link = l
        ticked = 0
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        if abs(bounds.width - width) > 0.5, bounds.width > 60 { width = bounds.width; build() }
        if bounds.height != height {
            height = bounds.height
            scroll.contentInset.bottom = max(0, height - LyricPage.reading - (rows.last?.bounds.height ?? 0) - 40)
            draw()
        }
    }

    // ---------- the pictures

    private static var font: UIFont {
        let size = min(40, UIFontMetrics(forTextStyle: .title1).scaledValue(for: 31))
        return UIFont.systemFont(ofSize: size, weight: .bold)
    }
    private static func wide(_ t: String, _ font: UIFont) -> CGFloat { (t as NSString).size(withAttributes: [.font: font]).width }
    private struct Word { var text: String, start: Double, end: Double, glued = false }
    /// the words of a line with their times, in seconds; one that is longer than the page is cut
    private static func words(_ line: LyricLine, _ font: UIFont, _ room: CGFloat) -> [Word] {
        var out: [Word] = []
        if line.words.isEmpty {
            // only the line is timed: the light runs evenly through its letters, a little faster than anybody sings
            let from = Double(line.start) / 1000, list = line.text.split(separator: " ").map(String.init), count = max(1, list.reduce(0) { $0 + $1.count })
            let pace = min(0.075, max(0.4, Double(line.end - line.start) / 1000 * 0.8) / Double(count))
            var at = from
            for w in list { let long = pace * Double(w.count); out.append(Word(text: w, start: at, end: at + long)); at += long }
        } else {
            for (i, w) in line.words.enumerated() {
                let text = w.text.trimmingCharacters(in: .whitespaces)
                if text.isEmpty { continue }
                let least = w.start + 60
                let next = i + 1 < line.words.count ? max(line.words[i + 1].start, least) : max(w.end, w.start + 80)
                out.append(Word(text: text, start: Double(w.start) / 1000, end: Double(min(max(w.end, least), next)) / 1000))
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
    /// the places of all words; the pictures come when the line comes near
    private func build() {
        rows.forEach { $0.removeFromSuperlayer() }
        rows = []; tops = []
        active = -2; voice = -2
        let font = LyricPage.font, room = width - LyricPage.inset * 2 - 6, leading = ceil(font.lineHeight * 1.04)
        var top = LyricPage.reading
        for line in lines {
            var pieces: [LyricRow.Piece] = []
            var size = CGSize(width: room, height: 44)
            if !line.note {
                var x: CGFloat = 0, y: CGFloat = 0, sung: CGFloat = 0
                let space = LyricPage.wide(" ", font)
                for w in LyricPage.words(line, font, room) {
                    let long = ceil(LyricPage.wide(w.text, font))
                    if x > 0, x + long > room { x = 0; y += leading }
                    pieces.append(.init(text: w.text, rect: CGRect(x: x, y: y, width: long, height: leading), from: sung, start: w.start, end: w.end))
                    sung += long
    x = ceil(x + long + (w.glued ? 0 : space))
                }
                size.height = y + leading
            }
            let row = LyricRow(line, pieces: pieces, size: size)
            row.position = CGPoint(x: LyricPage.inset, y: top + size.height / 2)
            row.opacity = 0.62
            host.addSublayer(row)
            rows.append(row); tops.append(top)
            top += size.height + LyricPage.gap
        }
        scroll.contentSize = CGSize(width: width, height: top)
        height = 0
        setNeedsLayout()
    }
    /// pictures for the lines on the screen and near it; the far ones give their memory back
    private func draw() {
        let from = scroll.contentOffset.y - height * 0.7, to = scroll.contentOffset.y + height * 1.9, scale = traitCollection.displayScale
        for (i, r) in rows.enumerated() {
            let near = tops[i] + r.bounds.height > from && tops[i] < to
            if near, !r.drawn { r.drawn = true; r.note ? pour(r, scale) : letters(r, scale) }
            else if !near, r.drawn, i != active { r.drawn = false; r.armed = false; r.words = []; r.dim.sublayers = nil; r.glow.sublayers = nil; r.bright.sublayers = [r.glow] }
        }
    }
    private static let edge: CGFloat = 18
    private static var soft: CGFloat { font.pointSize * 0.7 }
    private static var tail: CGFloat { font.pointSize * 2.3 }
    private func letters(_ r: LyricRow, _ scale: CGFloat) {
        let font = LyricPage.font, pieces = r.pieces, edge = LyricPage.edge, soft = LyricPage.soft, tail = LyricPage.tail
        let quiet: [String: CAAction] = ["contents": NSNull(), "position": NSNull(), "transform": NSNull(), "sublayers": NSNull(), "bounds": NSNull(), "opacity": NSNull()]
        for p in pieces {
            // letters may reach out of their box, and the glow does: every picture has a margin around the word
            let box = p.rect.insetBy(dx: -edge, dy: -edge)
            var lit = LyricRow.Lit(dim: CALayer(), bright: CALayer(), glow: CALayer(), mask: CAGradientLayer(), band: CAGradientLayer())
            for l in [lit.dim, lit.bright, lit.glow] { l.frame = box; l.contentsScale = scale; l.actions = quiet }
            // the light: full on the left of its middle, nothing on the right, soft between
            let long = (box.width + soft * 2) * 2
            for (m, w) in [(lit.mask, long), (lit.band, tail)] {
                m.startPoint = CGPoint(x: 0, y: 0.5); m.endPoint = CGPoint(x: 1, y: 0.5)
                m.actions = quiet
                m.bounds = CGRect(x: 0, y: 0, width: w, height: box.height)
                m.position = CGPoint(x: -max(soft, tail), y: box.height / 2)
            }
            lit.mask.colors = [1, 1, 0.5, 0, 0].map { UIColor.white.withAlphaComponent($0).cgColor }
            lit.mask.locations = [0, 0.5 - soft / long, 0.5, 0.5 + soft / long, 1].map { NSNumber(value: Double($0)) }
            // a soft white shine rides on the front and trails behind it
            lit.band.colors = [0, 0.35, 0.95, 0.6, 0].map { UIColor.white.withAlphaComponent($0).cgColor }
            lit.band.locations = [0, 0.38, 0.72, 0.88, 1]
            lit.bright.mask = lit.mask; lit.glow.mask = lit.band
            // the word is one picture; every letter shows its own part of it, cut on whole pixels
            var from: CGFloat = 0
            let whole = p.text as NSString
            whole.enumerateSubstrings(in: NSRange(location: 0, length: whole.length), options: .byComposedCharacterSequences) { _, range, _, _ in
                let last = range.location + range.length >= whole.length
                let end = last ? box.width : ((edge + LyricPage.wide(whole.substring(to: range.location + range.length), font)) * scale).rounded() / scale
                guard end > from else { return }
                let a = CALayer(), b = CALayer()
                for l in [a, b] {
                    l.actions = quiet; l.contentsScale = scale
                    l.frame = CGRect(x: from, y: 0, width: end - from, height: box.height)
                    l.contentsRect = CGRect(x: from / box.width, y: 0, width: (end - from) / box.width, height: 1)
                }
                lit.dim.addSublayer(a); lit.bright.addSublayer(b)
                lit.letters.append((at: min(p.rect.width, max(0, (from + end) / 2 - edge)), dim: a, bright: b))
                from = end
            }
            r.dim.addSublayer(lit.dim); r.bright.insertSublayer(lit.bright, below: r.glow); r.glow.addSublayer(lit.glow)
            r.words.append(lit)
        }
        let layers = r.words
        LyricPage.paint.async {
            func picture(_ p: LyricRow.Piece, _ color: UIColor, _ halo: Bool) -> CGImage? {
                let f = UIGraphicsImageRendererFormat(); f.scale = scale; f.opaque = false
                return UIGraphicsImageRenderer(size: CGSize(width: p.rect.width + edge * 2, height: p.rect.height + edge * 2), format: f).image { _ in
                    var how: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                    if halo { let s = NSShadow(); s.shadowBlurRadius = 11; s.shadowOffset = .zero; s.shadowColor = color.withAlphaComponent(0.85); how[.shadow] = s }
                    (p.text as NSString).draw(at: CGPoint(x: edge, y: edge), withAttributes: how)
                }.cgImage
            }
            let images = pieces.map { (picture($0, .white.withAlphaComponent(0.93), false), picture($0, UIColor(red: 1, green: 0.985, blue: 0.955, alpha: 1), true)) }
            DispatchQueue.main.async {
                CATransaction.begin(); CATransaction.setDisableActions(true)
                for (l, i) in zip(layers, images) { l.letters.forEach { $0.dim.contents = i.0; $0.bright.contents = i.0 }; l.glow.contents = i.1 }
                CATransaction.commit()
            }
        }
    }
    /// a stretch without words: the note fills like a glass until the voice comes back
    private func pour(_ r: LyricRow, _ scale: CGFloat) {
        let k: CGFloat = 1.75, path = LyricPage.shape.applying(CGAffineTransform(translationX: -5, y: -1).concatenating(CGAffineTransform(scaleX: k, y: k))).cgPath
        let base = CAShapeLayer(), full = CAShapeLayer(), water = CAShapeLayer()
        base.path = path; base.fillColor = UIColor.white.cgColor
        full.path = path; full.fillColor = UIColor(Store.shared.accent.mix(with: .white, by: 0.35)).cgColor
        // the surface is a wave wider than the note: it slides sideways while it rises
        let wave = UIBezierPath(), long: CGFloat = 26
        wave.move(to: CGPoint(x: -long, y: 60))
        for x in stride(from: -long, through: long * 3, by: 1) { wave.addLine(to: CGPoint(x: x, y: 1.7 * sin(x / long * 2 * .pi))) }
        wave.addLine(to: CGPoint(x: long * 3, y: 60)); wave.close()
        water.path = wave.cgPath; water.fillColor = UIColor.white.cgColor
        water.position = CGPoint(x: 0, y: 42)
        full.mask = water
        r.dim.addSublayer(base); r.bright.insertSublayer(full, at: 0)
    }
    private static let shape: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 9.2, y: 4.6)); p.addQuadCurve(to: CGPoint(x: 10.3, y: 3.3), control: CGPoint(x: 9.2, y: 3.5))
        p.addLine(to: CGPoint(x: 18.6, y: 1.7)); p.addQuadCurve(to: CGPoint(x: 20, y: 2.8), control: CGPoint(x: 20, y: 1.4))
        for (x, y) in [(20, 16.3), (17.4, 16.3), (17.4, 7.2), (11.8, 8.3), (11.8, 18.8), (9.2, 18.8)] { p.addLine(to: CGPoint(x: x, y: y)) }
        p.closeSubpath()
        return p.union(Path(ellipseIn: CGRect(x: 13.2, y: 12.9, width: 6.8, height: 6.8))).union(Path(ellipseIn: CGRect(x: 5, y: 15.4, width: 6.8, height: 6.8)))
    }()

    // ---------- the light

    /// all of the line's light in advance, in seconds of the song
    private func arm(_ r: LyricRow) {
        guard !r.armed, r.drawn else { return }
        r.armed = true
        func add(_ a: CAAnimation, _ to: CALayer, _ key: String, _ from: Double, _ long: Double) {
            // zero means "now" to Core Animation
            a.beginTime = max(0.0001, from); a.duration = max(0.02, long); a.fillMode = .both; a.isRemovedOnCompletion = false
            a.preferredFrameRateRange = LyricPage.rate
            to.add(a, forKey: key)
        }
        if r.note, let full = r.bright.sublayers?.first, let water = full.mask {
            let from = Double(r.line.start) / 1000, long = Double(r.line.end - r.line.start) / 1000
            let rise = CABasicAnimation(keyPath: "position.y"); rise.fromValue = 42; rise.toValue = -3
            add(rise, water, "rise", from, long)
            let run = CABasicAnimation(keyPath: "position.x"); run.fromValue = 0; run.toValue = -26; run.repeatCount = Float(long / 1.6)
            add(run, water, "run", from, 1.6)
            return
        }
        guard let first = r.pieces.first, let last = r.pieces.last else { return }
        let begin = first.start - 0.05, end = max(last.end, first.start + 0.1), out = 0.45, long = end + out - begin, steps = max(4, Int(long / 0.025))
        let soft = Double(LyricPage.soft), tail = Double(LyricPage.tail), edge = Double(LyricPage.edge)
        // One front for the whole line. It never stops between words: its soft edge is already on the next one.
        let times = (0...steps).map { Double($0) / Double(steps) }
        let front = times.map { k -> Double in
            let t = begin + k * long
            let enter = min(1, max(0, (t - begin) / 0.22)), leave = min(1, max(0, (t - end) / out))
            return Sweep.at(r.knots.time, r.knots.place, t) - soft * (1 - enter) + (soft + tail) * leave * (2 - leave)
        }
        let keys = times.map { NSNumber(value: $0) }
        for (p, l) in zip(r.pieces, r.words) {
            let box = Double(l.bright.bounds.width), from = Double(p.from)
            func run(_ low: Double, _ high: Double, _ back: Double) -> CAKeyframeAnimation {
                let a = CAKeyframeAnimation(keyPath: "position.x")
                a.keyTimes = keys; a.calculationMode = .linear
                a.values = front.map { NSNumber(value: min(high, max(low, $0 - from + edge - back))) }
                return a
            }
            add(run(-soft, box + soft, 0), l.mask, "light", begin, long)
            add(run(-tail / 2, box + tail / 2, tail * 0.24), l.band, "light", begin, long)
            // the letters rise one after another as the front goes over them
            var step = 0
            for (i, one) in l.letters.enumerated() {
                let at = from + Double(one.at)
                while step < steps, front[step] < at { step += 1 }
                let when = begin + times[step] * long - 0.10
                for (n, w) in [one.dim, one.bright].enumerated() {
                    let lift = CAKeyframeAnimation(keyPath: "transform.translation.y")
                    lift.values = [0, -3.4, -2]; lift.keyTimes = [0, 0.45, 1]
                    lift.timingFunctions = [CAMediaTimingFunction(controlPoints: 0.3, 0, 0.3, 1), CAMediaTimingFunction(controlPoints: 0.4, 0, 0.3, 1)]
                    add(lift, w, "lift\(n)", when, 0.75)
                }
                if i == l.letters.count / 2 {
                    let lift = CABasicAnimation(keyPath: "transform.translation.y"); lift.fromValue = 0; lift.toValue = -2.6
                    lift.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.3, 1)
                    add(lift, l.glow, "lift", when, 0.4)
                }
            }
        }
    }
    private func disarm(_ r: LyricRow) {
        guard r.armed else { return }
        r.armed = false
        r.words.forEach { w in for l in [w.mask, w.band, w.glow] { l.removeAllAnimations() }; w.letters.forEach { $0.dim.removeAllAnimations(); $0.bright.removeAllAnimations() } }
        r.bright.sublayers?.first?.mask?.removeAllAnimations()
    }
    /// puts the clock of a line on the clock of the song
    private func sync(_ r: LyricRow, _ time: Double, _ run: Bool) {
        let l = r.song, outer = r.convertTime(CACurrentMediaTime(), from: nil)
        l.speed = run ? 1 : 0
        l.beginTime = 0
        l.timeOffset = run ? time - outer : time
    }

    // ---------- the motion

    @objc private func tick(_ link: CADisplayLink) {
        guard !rows.isEmpty, height > 0 else { return }
        let dt = ticked == 0 ? 0 : min(0.2, link.timestamp - ticked)
        ticked = link.timestamp
        let p = Player.shared, time = p.time + Double(shift) / 1000, run = p.playing && !p.buffering
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // the light needs the clock only when something happened to it; small drifts are taken out once a second
        if run != playing || abs(time - expected) > 0.12 || link.timestamp - synced > 1 {
            playing = run; synced = link.timestamp; mark = (time, CACurrentMediaTime())
            for r in rows where r.armed { sync(r, time, run) }
        }
        if free > 0, run, !held { free -= dt; if free <= 0 { settle(animated: true) } }
        // the page moves a moment before the voice, the light of the last word stays until it is sung
        let now = index(time + LyricPage.lead), sung = index(time)
        if now != active || sung != voice { voice = sung; change(to: now, time) }
    }
    private var mark = (time: 0.0, at: 0.0)
    private var expected: Double { mark.time + (playing ? CACurrentMediaTime() - mark.at : 0) }
    /// the last line that has begun
    private func index(_ now: Double) -> Int {
        let t = Int(now * 1000)
        var low = 0, high = lines.count
        while low < high { let mid = (low + high) / 2; if lines[mid].start <= t { low = mid + 1 } else { high = mid } }
        return low - 1
    }
    private func change(to now: Int, _ time: Double) {
        let old = active, first = old == -2, jump = abs(now - old) > 1
        let turned = now != old
        active = now
        draw()
        for (i, r) in rows.enumerated() {
            // the lines around the voice carry their light, all others are quiet
            if i >= min(now, voice) - 1, i <= now + 2 { arm(r); sync(r, time, playing) } else if i < min(now, voice) - 1 || i > now + 3 { disarm(r) }
            guard r.drawn else { r.opacity = 0.62; continue }
            let on = i == now || i == voice, far = abs(i - max(0, now))
            let clear: Float = on ? 1 : i < now ? 0.55 : max(0.42, 0.86 - Float(far) * 0.12), lit: Float = on ? 1 : 0
            fade(r, "opacity", r.opacity, clear, on ? 0.35 : 0.5, first); r.opacity = clear
            fade(r.bright, "opacity", r.bright.opacity, lit, on ? 0.12 : 0.55, first || !playing); r.bright.opacity = lit
        }
        if spoken != now, rows.indices.contains(max(0, now)) { spoken = now; accessibilityLabel = lines[max(0, now)].text }
        if turned, !held, free <= 0 { settle(animated: !first && !(jump && far(now))) }
    }
    /// a jump across half of the song does not fly past all its lines
    private func far(_ i: Int) -> Bool { abs(goal(i) - scroll.contentOffset.y) > height * 1.5 }
    private var still: Bool { UIAccessibility.isReduceMotionEnabled }
    private func goal(_ i: Int) -> CGFloat {
        guard rows.indices.contains(i) else { return 0 }
        return max(0, tops[i] - LyricPage.reading)
    }
    /// The page is at its new place at once; the lines are drawn where they were and spring after it, each a moment later than the one above.
    private func settle(animated: Bool) {
        let to = goal(max(0, active)), by = to - scroll.contentOffset.y
        guard abs(by) > 0.5 else { return }
        let from = scroll.contentOffset.y
        moving = true; scroll.contentOffset.y = to; moving = false
        draw()
        guard animated, !still else { return }
        let top = min(from, to) - 60, bottom = max(from, to) + height + 60
        for (i, r) in rows.enumerated() where r.position.y + r.bounds.height / 2 > top && r.position.y - r.bounds.height / 2 < bottom {
            let wait = by > 0 ? Double(min(9, max(0, i - active + 1))) * 0.032 : 0
            spring(r, by, wait)
        }
        serial += 1
    }
    private static var rate: CAFrameRateRange { Economy.shared.frames ? CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60) : CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120) }
    private var moving = false, serial = 0
    /// Added to what is already moving: a new line bends the motion, it never breaks it.
    private func spring(_ l: CALayer, _ from: CGFloat, _ wait: Double) {
        let a = CASpringAnimation(keyPath: "position.y")
        a.mass = 1; a.stiffness = 92; a.damping = 17.6
        a.isAdditive = true
        a.fromValue = from; a.toValue = 0
        a.duration = a.settlingDuration
        a.beginTime = l.convertTime(CACurrentMediaTime(), from: nil) + wait
        a.fillMode = .backwards
        a.preferredFrameRateRange = LyricPage.rate
        l.add(a, forKey: "go\(serial)")
    }
    private func fade(_ l: CALayer, _ key: String, _ from: Float, _ to: Float, _ long: Double, _ now: Bool) {
        guard !now, abs(from - to) > 0.005 else { return }
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = l.presentation()?.opacity ?? from; a.toValue = to
        a.duration = long
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        l.add(a, forKey: "fade")
    }

    // ---------- the finger

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        touch()
        let y = g.location(in: scroll).y
        guard let i = rows.indices.first(where: { y > tops[$0] - 12 && y < tops[$0] + rows[$0].bounds.height + 12 }) else { return }
        free = 0; held = false
        UISelectionFeedbackGenerator().selectionChanged()
        Player.shared.seek(Double(max(0, lines[i].start - shift)) / 1000)
        if i == active { settle(animated: true) }
    }
    func scrollViewWillBeginDragging(_ v: UIScrollView) { held = true; touch() }
    func scrollViewDidEndDragging(_ v: UIScrollView, willDecelerate on: Bool) { if !on { rest() } }
    func scrollViewDidEndDecelerating(_ v: UIScrollView) { rest() }
    func scrollViewDidScroll(_ v: UIScrollView) { if held, !moving { CATransaction.begin(); CATransaction.setDisableActions(true); draw(); CATransaction.commit() } }
    /// the reader keeps the page for a few seconds
    private func rest() { held = false; free = 3.6 }
}

/// a monotone cubic curve through the beginnings and the ends of the words: the light does not stop dead between them
enum Sweep {
    static func at(_ t: [Double], _ v: [Double], _ now: Double) -> Double {
        guard t.count > 1, now > t[0] else { return v.first ?? 0 }
        guard now < t[t.count - 1] else { return v[v.count - 1] }
        var d: [Double] = []
        for k in 1..<t.count {
            let rise: Double = v[k] - v[k - 1], run: Double = t[k] - t[k - 1]
            d.append(rise / run)
        }
        func slope(_ i: Int) -> Double {
            if i == 0 { return d[0] }
            if i == d.count { return d[i - 1] }
            let a: Double = d[i - 1], b: Double = d[i]
            if a * b <= 0 { return 0 }
            return 2 * a * b / (a + b)
        }
        var i = 0
        while now > t[i + 1] { i += 1 }
        let h: Double = t[i + 1] - t[i]
        let x: Double = (now - t[i]) / h
        let x2: Double = x * x, x3: Double = x2 * x
        let a: Double = (2 * x3 - 3 * x2 + 1) * v[i]
        let b: Double = (x3 - 2 * x2 + x) * h * slope(i)
        let c: Double = (3 * x2 - 2 * x3) * v[i + 1]
        let e: Double = (x3 - x2) * h * slope(i + 1)
        return a + b + c + e
    }
}
