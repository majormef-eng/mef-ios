import AVFoundation
import SwiftUI

/// Keeps layers in the time of the song: what is animated in them is at the place of the music, stands on pause and
/// jumps with it. Core Animation plays it outside of the app, so nothing here can make it stutter.
@MainActor final class SongTime: NSObject {
    private let layers: NSHashTable<CALayer> = .weakObjects()
    private var link: CADisplayLink?, off = 0
    private(set) var playing = false
    private var offset = 0.0, frozen = 0.0
    /// called when the music has jumped to another place, with the old and the new time
    var jumped: (Double, Double) -> Void = { _, _ in }
    var now: Double { playing ? CACurrentMediaTime() + offset : frozen }

    func follow(_ l: CALayer) { layers.add(l); put(l) }
    func run(_ on: Bool) {
        link?.invalidate(); link = nil
        guard on else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: 12)
        l.add(to: .main, forMode: .common)
        link = l
        tick()
    }
    private func put(_ l: CALayer) {
        let outer = l.superlayer?.convertTime(CACurrentMediaTime(), from: nil) ?? CACurrentMediaTime()
        l.speed = playing ? 1 : 0
        l.beginTime = 0
        l.timeOffset = playing ? now - outer : frozen
    }
    private func set(_ time: Double, _ run: Bool) {
        playing = run; frozen = time; offset = time - CACurrentMediaTime()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layers.allObjects.forEach(put)
        CATransaction.commit()
    }
    @objc private func tick() {
        let p = Player.shared, time = p.time, run = p.playing && !p.buffering, error = time - now
        if run != playing || abs(error) > 0.25 {
            let old = now
            set(time, run)
            if abs(error) > 0.25 { jumped(old, time) }
            off = 0
        } else if abs(error) > 0.05 {
            // the clock of the sound card wanders a little: it is believed when it says the same several times
            off += 1
            if off > 6 { set(time - error * 0.5, run); off = 0 }
        } else { off = 0 }
    }
}

// ---------- the cover of the player

/// The covers of the queue lie side by side, each from edge to edge. A finger moves them sideways and nothing else: the
/// next song to the left, the one before to the right. How the cover turns in space is the music's business.
struct Deck: UIViewRepresentable {
    let queue: [Track], index: Int, deep: Bool
    /// on the screen: otherwise the clock rests
    let awake: Bool
    func makeUIView(context: Context) -> DeckView { DeckView() }
    func updateUIView(_ v: DeckView, context: Context) { v.show(queue, index, deep); v.awake = awake }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: DeckView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

final class DeckView: UIView, UIGestureRecognizerDelegate {
    /// outer is the place in the row, tilt softens a jump of the song, clock lives in the song's time, plane is the picture
    @MainActor private final class Card {
        let outer = CALayer(), tilt = CALayer(), clock = CALayer(), plane = CALayer()
        var url = "?", task: Task<Void, Never>?
        init() {
            for l in [outer, tilt, clock, plane] { l.actions = DeckView.quiet }
            var far = CATransform3DIdentity
            far.m34 = -1 / 900
            outer.sublayerTransform = far; clock.sublayerTransform = far
            plane.contentsGravity = .resize
            // the picture is a little larger than its place: it must not look over to its neighbour
            outer.masksToBounds = true
            clock.addSublayer(plane); tilt.addSublayer(clock); outer.addSublayer(tilt)
        }
    }
    fileprivate static let quiet: [String: CAAction] = ["contents": NSNull(), "position": NSNull(), "transform": NSNull(), "bounds": NSNull(), "opacity": NSNull(), "sublayers": NSNull(), "sublayerTransform": NSNull()]
    private let time = SongTime()
    private var cards: [Int: Card] = [:]
    private var queue: [Track] = [], index = -1, deep = true, drag: CGFloat = 0, held = false
    private var wide: CGFloat = 0
    private static let zoom: CGFloat = 1.08

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        // small in the corner it shows one cover, not the row
        clipsToBounds = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(moved(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)
        time.jumped = { [weak self] in self?.soften($0, $1) }
        isAccessibilityElement = true
        accessibilityLabel = "Обложка"
    }
    required init?(coder: NSCoder) { nil }
    var awake = false { didSet { if awake != oldValue { time.run(awake && window != nil) } } }
    override func didMoveToWindow() { super.didMoveToWindow(); time.run(awake && window != nil) }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard abs(bounds.width - wide) > 0.5 else { return }
        wide = bounds.width
        still { for (i, c) in cards { size(c); c.outer.position.x = place(i) } }
    }
    private func still(_ run: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); run(); CATransaction.commit() }
    private func place(_ i: Int) -> CGFloat { CGFloat(i - index) * wide + drag }
    private func size(_ c: Card) {
        let tall = wide * Melted.tall
        c.outer.anchorPoint = .zero; c.outer.bounds = CGRect(x: 0, y: 0, width: wide, height: tall); c.outer.position.y = 0
        for l in [c.tilt, c.clock] { l.bounds = c.outer.bounds; l.position = CGPoint(x: wide / 2, y: tall / 2) }
        c.plane.bounds = CGRect(x: 0, y: 0, width: wide * DeckView.zoom, height: tall * DeckView.zoom)
        c.plane.position = CGPoint(x: wide / 2, y: tall / 2)
    }

    func show(_ list: [Track], _ at: Int, _ deep: Bool) {
        let near = Set(max(0, at - 1)...max(at, min(list.count - 1, at + 1)))
        // the same song may have moved to another place in the queue
        let same = index >= 0 && queue.indices.contains(index) && list.indices.contains(at) && queue[index].id == list[at].id && index != at
        let moved = index >= 0 && index != at && !same, before = index
        still {
            if same, let c = cards.removeValue(forKey: index) { cards.values.forEach(drop); cards = [at: c] }
            queue = list
            index = at
            for i in near where cards[i] == nil && list.indices.contains(i) {
                let c = Card()
                cards[i] = c
                layer.addSublayer(c.outer)
                size(c)
                c.outer.position.x = moved ? CGFloat(i - before) * wide + drag : place(i)
            }
            for i in near { if let c = cards[i], list.indices.contains(i) { fill(c, list[i].cover) } }
        }
        if moved { glide(0) } else if !held { still { for (i, c) in cards { c.outer.position.x = place(i) } } }
        if deep != self.deep || moved || cards[at]?.plane.animationKeys() == nil { self.deep = deep; live() }
        for i in cards.keys where !near.contains(i) && !moved { if let c = cards.removeValue(forKey: i) { drop(c) } }
    }
    private func drop(_ c: Card) { c.task?.cancel(); c.outer.removeFromSuperlayer() }
    private func fill(_ c: Card, _ url: String) {
        guard c.url != url else { return }
        c.url = url
        c.task?.cancel()
        if let m = Images.shared.ready(url, melted: .page) { c.plane.contents = m.picture.cgImage; return }
        c.plane.contents = nil
        c.task = Task { [weak self, weak c] in
            let first = await Images.shared.quick(url, .page)
            self?.put(first, c, url)
            let best = await Images.shared.melt(url, .page)
            self?.put(best, c, url)
        }
    }
    private func put(_ m: Melted?, _ c: Card?, _ url: String) {
        guard let c, let m, c.url == url, !Task.isCancelled else { return }
        let fade = CATransition()
        fade.duration = 0.22
        c.plane.add(fade, forKey: "contents")
        c.plane.contents = m.picture.cgImage
    }

    // ---------- the turn, in the time of the song

    private static let turns: [(key: String, by: Double, every: Double)] = [("transform.rotation.y", 0.075, 15), ("transform.rotation.x", 0.042, 21), ("transform.translation.x", 6, 27)]
    private func live() {
        for (i, c) in cards {
            c.plane.removeAnimation(forKey: "0"); c.plane.removeAnimation(forKey: "1"); c.plane.removeAnimation(forKey: "2")
            guard i == index, deep, !UIAccessibility.isReduceMotionEnabled else { continue }
            time.follow(c.clock)
            for (n, t) in DeckView.turns.enumerated() {
                let a = CABasicAnimation(keyPath: t.key)
                // from the middle: the song begins with a cover that stands straight
                a.fromValue = -t.by; a.toValue = t.by
                a.duration = t.every / 2; a.autoreverses = true; a.repeatCount = .infinity
                a.timingFunction = CAMediaTimingFunction(controlPoints: 0.3642, 0, 0.6358, 1)
                a.beginTime = 0.0001 - t.every / 4; a.fillMode = .both; a.isRemovedOnCompletion = false
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                c.plane.add(a, forKey: "\(n)")
            }
        }
    }
    private static func at(_ time: Double, _ n: Int) -> Double { turns[n].by * sin(2 * .pi * time / turns[n].every) }
    /// a jump in the song is a soft turn, not a jerk
    private func soften(_ old: Double, _ new: Double) {
        guard deep, let c = cards[index], !UIAccessibility.isReduceMotionEnabled else { return }
        for n in 0..<2 {
            let a = CABasicAnimation(keyPath: DeckView.turns[n].key)
            a.fromValue = DeckView.at(old, n) - DeckView.at(new, n); a.toValue = 0
            a.duration = 0.7; a.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
            c.tilt.add(a, forKey: "soft\(n)")
        }
    }

    // ---------- the finger

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let pan = g as? UIPanGestureRecognizer, pan.view === self else { return super.gestureRecognizerShouldBegin(g) }
        // down belongs to the player: it closes
        let v = pan.velocity(in: self)
        return abs(v.x) > abs(v.y) * 1.2
    }
    @objc private func moved(_ g: UIPanGestureRecognizer) {
        let x = g.translation(in: self).x, v = g.velocity(in: self).x, p = Player.shared
        switch g.state {
        case .began: held = true
        case .changed:
            let wall = (x > 0 && index == 0) || (x < 0 && index + 1 >= queue.count)
            drag = wall ? x * 0.28 : x
            still { for (i, c) in cards { c.outer.removeAnimation(forKey: "glide"); c.outer.position.x = place(i) } }
        default:
            held = false
            let far = x + v * 0.18, done = g.state == .ended
            if done, far < -wide * 0.42, index + 1 < queue.count { UIImpactFeedbackGenerator(style: .light).impactOccurred(); pushed = v; p.next() }
            else if done, far > wide * 0.42, index > 0 { UIImpactFeedbackGenerator(style: .light).impactOccurred(); pushed = v; p.back() }
            // the player may refuse (a guest in a room): then the cover comes back
            if index == p.index { glide(v) }
        }
    }
    private var pushed: CGFloat = 0
    /// every cover to its place, with the speed of the finger
    private func glide(_ v: CGFloat) {
        let speed = pushed != 0 ? pushed : v
        pushed = 0
        drag = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, !held else { return }
            for i in cards.keys where abs(i - index) > 1 { if let c = cards.removeValue(forKey: i) { drop(c) } }
        }
        for (i, c) in cards {
            let from = c.outer.presentation()?.position.x ?? c.outer.position.x, to = place(i)
            let a = CASpringAnimation(perceptualDuration: 0.42, bounce: 0.06)
            a.keyPath = "position.x"
            a.fromValue = from; a.toValue = to
            a.initialVelocity = abs(to - from) > 1 ? max(-12, min(12, speed / (to - from))) : 0
            a.duration = a.settlingDuration
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            still { c.outer.position.x = to }
            c.outer.add(a, forKey: "glide")
        }
        CATransaction.commit()
    }
}

// ---------- the sound of the song, drawn

/// How loud a song is from its beginning to its end. Read once out of the file, kept on the phone.
@MainActor final class Waves {
    static let shared = Waves()
    static let bars = 104
    private var known: [String: [Float]] = [:]
    private static let folder: URL = {
        let u = URL.cachesDirectory.appending(path: "waves")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    func ready(_ t: Track) -> [Float]? { known[t.id] }
    func read(_ t: Track) async -> [Float]? {
        if let k = known[t.id] { return k }
        let saved = Waves.folder.appending(path: Store.fileName(t.id))
        if let d = try? Data(contentsOf: saved), d.count == Waves.bars { let v = d.map { Float($0) / 255 }; known[t.id] = v; return v }
        guard let file = try? await Player.shared.file(t) else { return nil }
        guard let v = await Task.detached(priority: .utility, operation: { Waves.measure(file) }).value else { return nil }
        known[t.id] = v
        try? Data(v.map { UInt8(max(0, min(255, $0 * 255))) }).write(to: saved)
        return v
    }
    nonisolated private static func measure(_ url: URL) -> [Float]? {
        guard let f = try? AVAudioFile(forReading: url), f.length > 44100 else { return nil }
        let step: AVAudioFrameCount = 32768
        guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: step) else { return nil }
        var sum = [Double](repeating: 0, count: bars), count = [Int](repeating: 0, count: bars), at = 0
        let total = Int(f.length)
        while at < total {
            guard (try? f.read(into: b, frameCount: step)) != nil, b.frameLength > 0, let ch = b.floatChannelData else { break }
            // every third sample says enough about how loud it is
            for i in stride(from: 0, to: Int(b.frameLength), by: 3) {
                let k = min(bars - 1, (at + i) * bars / total), v = Double(ch[0][i])
                sum[k] += v * v; count[k] += 1
            }
            at += Int(b.frameLength)
        }
        let loud = zip(sum, count).map { $1 > 0 ? ($0 / Double($1)).squareRoot() : 0 }, top = loud.max() ?? 0
        guard top > 0.0005 else { return nil }
        // the quiet and the loud parts of a pressed master differ little: the difference is brought out
        let low = (loud.sorted()[bars / 10]) * 0.6
        let wide = max(0.0001, top - low)
        return loud.map { v -> Float in
            let part: Double = max(0, v - low) / wide
            return Float(max(0.07, min(1, pow(part, 1.15))))
        }
    }
}

/// The time line is the song itself: loud and quiet places in thin bars, the played part white. Touched anywhere.
struct WaveLine: UIViewRepresentable {
    let track: Track, duration: Double, awake: Bool
    var held: (Double?) -> Void
    func makeUIView(context: Context) -> WaveView { WaveView() }
    func updateUIView(_ v: WaveView, context: Context) { v.held = held; v.show(track, duration); v.awake = awake }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: WaveView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

final class WaveView: UIView {
    var held: (Double?) -> Void = { _ in }
    private let time = SongTime()
    private let rest = CAShapeLayer(), restLow = CAShapeLayer(), done = CALayer(), top = CAShapeLayer(), low = CAShapeLayer(), clock = CALayer(), gate = CALayer(), all = CALayer()
    private var id = "", long = 0.0, bars = [Float](repeating: 0.07, count: Waves.bars), task: Task<Void, Never>?, finger: Double?, sized = CGSize.zero
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        let none: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "path": NSNull(), "opacity": NSNull(), "sublayers": NSNull()]
        for (l, a) in [(rest, 0.36), (restLow, 0.16), (top, 0.98), (low, 0.42)] { l.actions = none; l.fillColor = UIColor.white.withAlphaComponent(a).cgColor }
        for l in [done, clock, gate, all] { l.actions = none; l.anchorPoint = .zero }
        gate.backgroundColor = UIColor.black.cgColor
        clock.addSublayer(gate)
        done.addSublayer(top); done.addSublayer(low); done.mask = clock
        for l in [rest, restLow, done] { all.addSublayer(l) }
        layer.addSublayer(all)
        let g = UILongPressGestureRecognizer(target: self, action: #selector(touched(_:)))
        g.minimumPressDuration = 0; g.allowableMovement = .greatestFiniteMagnitude
        addGestureRecognizer(g)
    }
    required init?(coder: NSCoder) { nil }
    var awake = false { didSet { if awake != oldValue { time.run(awake && window != nil) } } }
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { time.follow(clock) }; time.run(awake && window != nil) }
    override func layoutSubviews() { super.layoutSubviews(); if sized != bounds.size { sized = bounds.size; draw(false); run() } }

    func show(_ t: Track, _ seconds: Double) {
        if id != t.id {
            id = t.id
            task?.cancel()
            bars = Waves.shared.ready(t) ?? [Float](repeating: 0.07, count: Waves.bars)
            draw(true)
            if Waves.shared.ready(t) == nil {
                task = Task { [weak self] in
                    let v = await Waves.shared.read(t)
                    guard let self, let v, !Task.isCancelled, self.id == t.id else { return }
                    self.bars = v
                    self.draw(true)
                }
            }
        }
        if abs(long - seconds) > 0.05 { long = seconds; run() }
    }
    private func draw(_ moving: Bool) {
        let w = bounds.width, h = bounds.height, n = bars.count
        guard w > 10 else { return }
        let base = h * 0.68, step = w / CGFloat(n), thick = min(2.4, step * 0.64), up = UIBezierPath(), down = UIBezierPath()
        for (i, b) in bars.enumerated() {
            let x = CGFloat(i) * step + (step - thick) / 2, a = max(thick, CGFloat(b) * base), c = max(thick * 0.8, CGFloat(b) * (h - base - 2))
            up.append(UIBezierPath(roundedRect: CGRect(x: x, y: base - a, width: thick, height: a), cornerRadius: thick / 2))
            down.append(UIBezierPath(roundedRect: CGRect(x: x, y: base + 2, width: thick, height: c), cornerRadius: thick / 2))
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for l in [all, done, clock] as [CALayer] { l.bounds = CGRect(origin: .zero, size: bounds.size) }
        gate.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        for (l, p) in [(rest, up), (top, up), (restLow, down), (low, down)] {
            if moving, let old = l.presentation()?.path ?? l.path {
                let a = CABasicAnimation(keyPath: "path")
                a.fromValue = old; a.toValue = p.cgPath; a.duration = 0.5; a.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                l.add(a, forKey: "path")
            }
            l.path = p.cgPath
        }
        CATransaction.commit()
    }
    /// the gate opens evenly through the song
    private func run() {
        let w = bounds.width
        guard w > 10 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        gate.removeAnimation(forKey: "run")
        if let finger { gate.position.x = w * CGFloat(finger) - w }
        else {
            gate.position.x = -w
            if long > 0 {
                let a = CABasicAnimation(keyPath: "position.x")
                a.fromValue = -w; a.toValue = 0; a.beginTime = 0.0001; a.duration = long; a.fillMode = .both; a.isRemovedOnCompletion = false
                gate.add(a, forKey: "run")
            }
        }
        CATransaction.commit()
    }
    @objc private func touched(_ g: UILongPressGestureRecognizer) {
        guard long > 0, bounds.width > 10 else { return }
        let part = Double(min(1, max(0, g.location(in: self).x / bounds.width)))
        switch g.state {
        case .began, .changed:
            if finger == nil { UISelectionFeedbackGenerator().selectionChanged(); swell(1.14) }
            finger = part
            run()
            held(part * long)
        default:
            let to = finger
            finger = nil
            swell(1)
            if g.state == .ended, let to { Player.shared.seek(to * long) }
            held(nil)
            // the clock takes the new place first: the light must not run back for a moment
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in if self?.finger == nil { self?.run() } }
        }
    }
    private func swell(_ k: CGFloat) {
        let a = CASpringAnimation(perceptualDuration: 0.3, bounce: 0.2)
        a.keyPath = "transform.scale.y"
        a.fromValue = all.presentation()?.value(forKeyPath: "transform.scale.y") ?? 1; a.toValue = k; a.duration = a.settlingDuration
        CATransaction.begin(); CATransaction.setDisableActions(true)
        all.setValue(k, forKeyPath: "transform.scale.y")
        CATransaction.commit()
        all.add(a, forKey: "swell")
    }
}
