import SwiftUI

/// The words of a song. They start at the top; when the song reaches the reading line, the page glides
/// under it on one spring that never restarts (LyricStage in Lyrics.kt on Windows).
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
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                        .overlay(alignment: .topTrailing) {
                            Menu {
                                if words { Picker("Подсветка", selection: $byLine) { Text("По словам").tag(false); Text("По строкам").tag(true) } }
                                Section("Сдвиг текста: \(String(format: "%+.1f", Double(shift) / 1000)) с") {
                                    Button("Текст раньше", systemImage: "backward") { move(500) }
                                    Button("Текст позже", systemImage: "forward") { move(-500) }
                                    if shift != 0 { Button("Сбросить") { move(-shift) } }
                                }
                            } label: { Image(systemName: "textformat.size").frame(width: 24, height: 26) }.soft().padding(.trailing, 18).accessibilityLabel("Настройки текста").opacity(bare ? 0 : 1).allowsHitTesting(!bare)
                        }
                }
                else if !l.plain.isEmpty { ScrollView { Text(l.plain).font(.bold(21)).lineSpacing(8).frame(maxWidth: .infinity, alignment: .leading).padding(26) } }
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

/// What the lines look at. Only the numbers of the sung lines redraw anything.
@MainActor @Observable private final class LyricState {
    let lines: [LyricLine]
    var lit: Set<Int> = []
    var shift = 0
    @ObservationIgnored var frames: [Int: CGRect] = [:]
    @ObservationIgnored var tap: (LyricLine) -> Void = { _ in }
    init(_ lines: [LyricLine]) { self.lines = lines }
}

private struct LyricStage: UIViewRepresentable {
    let lines: [LyricLine], shift: Int, touch: () -> Void
    func makeUIView(context: Context) -> LyricScroll { LyricScroll(lines) }
    func updateUIView(_ v: LyricScroll, context: Context) { if v.state.shift != shift { v.state.shift = shift }; v.touch = touch }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LyricScroll, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

/// The system's own scrolling under the finger, and a spring that carries the page otherwise.
private final class LyricScroll: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let state: LyricState
    var touch: () -> Void = {}
    private let host: UIHostingController<LyricLines>
    private var link: CADisplayLink?
    private var last = 0.0
    private var free = 0.0, base = 0.0, speed = 0.0, held = false, placed = false
    /// where the sung line stands, and how soon before the voice the page starts to move
    private static let reading = 0.27, lead = 380, pace = 8.2

    init(_ lines: [LyricLine]) {
        let state = LyricState(lines)
        self.state = state
        host = UIHostingController(rootView: LyricLines(state: state))
        super.init(frame: .zero)
        backgroundColor = .clear
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        delaysContentTouches = false
        delegate = self
        host.safeAreaRegions = []
        host.sizingOptions = .intrinsicContentSize
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor), host.view.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor), host.view.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            host.view.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor),
        ])
        let t = UITapGestureRecognizer(target: self, action: #selector(tapped))
        t.cancelsTouchesInView = false
        t.delegate = self
        addGestureRecognizer(t)
        state.tap = { [weak self] line in
            guard let self else { return }
            free = 0; held = false
            Player.shared.seek(Double(max(0, line.start - state.shift)) / 1000)
        }
    }
    required init?(coder: NSCoder) { nil }
    @objc private func tapped() { touch() }
    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate(); link = nil
        guard window != nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = Economy.shared.frames ? CAFrameRateRange(minimum: 30, maximum: 60, preferred: 30) : CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
        last = 0
    }
    /// room below, so the last line can reach the reading line too
    override func layoutSubviews() {
        super.layoutSubviews()
        let room = bounds.height * (1 - LyricScroll.reading)
        if abs(contentInset.bottom - room) > 1 { contentInset.bottom = room }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let dt = last == 0 ? 0 : min(0.05, link.timestamp - last)
        last = link.timestamp
        let now = Int(Player.shared.time * 1000) + state.shift
        let focus = max(0, index(now + LyricScroll.lead))
        var lit: Set<Int> = []
        for i in max(0, index(now) - 3)...max(0, index(now)) where i < state.lines.count {
            let l = state.lines[i]
            if now >= l.start, now < until(i) { lit.insert(l.id) }
        }
        if lit != state.lit { state.lit = lit }
        guard !isTracking, !isDecelerating, !held else { base = contentOffset.y; speed = 0; return }
        if free > 0 { if Player.shared.playing { free -= dt }; base = contentOffset.y; speed = 0; return }
        guard bounds.height > 0, let place = state.frames[focus] else { return }
        let goal = max(0, place.midY - bounds.height * LyricScroll.reading)
        // a new text settles without a flight across the page
        if !placed || UIAccessibility.isReduceMotionEnabled { placed = true; base = goal; speed = 0 }
        else {
            // critically damped: a new line bends the motion, it never restarts it
            let far = base - goal, push = (speed + LyricScroll.pace * far) * dt, fade = exp(-LyricScroll.pace * dt)
            speed = (speed - LyricScroll.pace * push) * fade
            base = goal + (far + push) * fade
            if abs(base - goal) < 0.1, abs(speed) < 1 { base = goal; speed = 0 }
        }
        if abs(contentOffset.y - base) > 0.05 { contentOffset.y = base }
    }
    /// the last line that has begun
    private func index(_ now: Int) -> Int {
        var low = 0, high = state.lines.count
        while low < high { let mid = (low + high) / 2; if state.lines[mid].start <= now { low = mid + 1 } else { high = mid } }
        return low - 1
    }
    /// a sung line stays lit until the next one, for two and a half seconds at most
    private func until(_ i: Int) -> Int {
        let l = state.lines[i], next = i + 1 < state.lines.count ? state.lines[i + 1].start : .max
        if l.note { return l.end }
        let end = l.words.last.map { max($0.end, $0.start) } ?? l.end
        return max(end, min(next, end + 2500))
    }

    func scrollViewWillBeginDragging(_ v: UIScrollView) { held = true; touch() }
    func scrollViewDidEndDragging(_ v: UIScrollView, willDecelerate on: Bool) { if !on { rest() } }
    func scrollViewDidEndDecelerating(_ v: UIScrollView) { rest() }
    /// the reader keeps the page for a few seconds
    private func rest() { held = false; free = 3.6 }
}

private struct LyricLines: View {
    let state: LyricState
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(state.lines) { l in
                Line(line: l, on: state.lit.contains(l.id), shift: state.shift).equatable()
                    .contentShape(.rect).onTapGesture { state.tap(l) }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("lyrics")) } action: { state.frames[l.id] = $0 }
            }
        }
        .padding(.horizontal, 28).padding(.top, 30).padding(.trailing, 20).frame(maxWidth: .infinity, alignment: .leading)
        .coordinateSpace(.named("lyrics")).environment(\.colorScheme, .dark)
    }

    /// The dim words are always there; the light lies over them and fades by itself. Nothing changes its size or its place.
    private struct Line: View, Equatable {
        let line: LyricLine, on: Bool, shift: Int
        nonisolated static func == (a: Line, b: Line) -> Bool { a.line == b.line && a.on == b.on && a.shift == b.shift }
        var body: some View {
            Group {
                if line.note { Note(line: line, on: on, shift: shift) }
                else {
                    let words = text
                    words.opacity(0.32).overlay(alignment: .topLeading) {
                        TimelineView(.animation(paused: !on || !Player.shared.playing)) { _ in
                            words.textRenderer(Karaoke(now: Int(Player.shared.time * 1000) + shift, tint: Store.shared.accent))
                        }.opacity(on ? 1 : 0).accessibilityHidden(true)
                    }
                }
            }
            .animation(.easeOut(duration: on ? 0.16 : 0.5), value: on)
            .font(.bold(28)).lineSpacing(3).foregroundStyle(.white).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        private var text: Text {
            // only the line is timed: it lights up quickly instead of inventing the pace of the words
            let list = line.words.isEmpty ? [LyricWord(start: line.start, end: line.start + 260 + 45 * line.text.split(separator: " ").count, text: line.text)] : line.words
            return list.enumerated().reduce(Text("")) { sum, w in
                let word = w.element.text.trimmingCharacters(in: .whitespaces)
                return sum + Text(word).customAttribute(Sung(start: w.element.start, end: w.element.end)) + Text(w.offset + 1 < list.count ? " " : "")
            }
        }
    }
    /// The note fills like a glass; the surface calms down as the voice gets closer (drawNote on Windows).
    private struct Note: View {
        let line: LyricLine, on: Bool, shift: Int
        private static let shape: Path = {
            var p = Path()
            p.move(to: CGPoint(x: 9.2, y: 4.6)); p.addQuadCurve(to: CGPoint(x: 10.3, y: 3.3), control: CGPoint(x: 9.2, y: 3.5))
            p.addLine(to: CGPoint(x: 18.6, y: 1.7)); p.addQuadCurve(to: CGPoint(x: 20, y: 2.8), control: CGPoint(x: 20, y: 1.4))
            for (x, y) in [(20, 16.3), (17.4, 16.3), (17.4, 7.2), (11.8, 8.3), (11.8, 18.8), (9.2, 18.8)] { p.addLine(to: CGPoint(x: x, y: y)) }
            p.closeSubpath()
            return p.union(Path(ellipseIn: CGRect(x: 13.2, y: 12.9, width: 6.8, height: 6.8))).union(Path(ellipseIn: CGRect(x: 5, y: 15.4, width: 6.8, height: 6.8)))
        }()
        var body: some View {
            let accent = Store.shared.accent
            TimelineView(.animation(paused: !on || !Player.shared.playing)) { _ in
                let now = Player.shared.time * 1000 + Double(shift), past = now - Double(line.start)
                Canvas { g, _ in
                    g.translateBy(x: 30, y: 26); g.scaleBy(x: 1.5, y: 1.5)
                    g.fill(Note.shape, with: .color(.white.opacity(0.3)))
                    guard on else { return }
                    let part = min(1, max(0, past / Double(max(1, line.end - line.start))))
                    let level = 23 - 22.6 * part, swell = 1.15 * (1 - part * part) * min(1, part * 14), phase = past / 430
                    var water = Path()
                    water.move(to: CGPoint(x: -2, y: 26))
                    for x in stride(from: -2.0, through: 26, by: 0.8) { water.addLine(to: CGPoint(x: x, y: level + swell * (0.7 * sin(x * 0.42 + phase) + 0.4 * sin(x * 0.23 - phase * 0.7)))) }
                    water.addLine(to: CGPoint(x: 26, y: 26)); water.closeSubpath()
                    let glow = 0.1 + 0.5 * part, middle = CGPoint(x: 12, y: 14)
                    g.fill(Path(ellipseIn: CGRect(x: -10, y: -8, width: 44, height: 44)), with: .radialGradient(Gradient(stops: [.init(color: accent.opacity(glow), location: 0), .init(color: accent.opacity(glow * 0.34), location: 0.45), .init(color: accent.opacity(0), location: 1)]), center: middle, startRadius: 0, endRadius: 22))
                    g.clip(to: water)
                    g.fill(Note.shape, with: .linearGradient(Gradient(colors: [accent.mix(with: .white, by: 0.35 + 0.65 * part), accent]), startPoint: CGPoint(x: 20, y: 0), endPoint: CGPoint(x: 4, y: 24 + 14 * (1 - part))))
                }
            }.frame(width: 100, height: 96).padding(.top, -20).padding(.bottom, -28).padding(.leading, -32).accessibilityLabel("Проигрыш")
        }
    }
}

struct Sung: TextAttribute { var start: Int, end: Int }

/// One light runs through the whole line at the singer's pace. It follows a smooth curve through the beginnings
/// and the ends of the words, so it does not stop dead between them (Sweep on Windows).
struct Karaoke: TextRenderer {
    var now: Int
    var tint: Color
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        var runs: [(run: Text.Layout.Run, box: CGRect, from: Double)] = [], time: [Double] = [], place: [Double] = []
        var width = 0.0
        func knot(_ t: Int, _ x: Double) {
            if let l = time.last, Double(t) <= l + 1 { place[place.count - 1] = max(place[place.count - 1], x) } else { time.append(Double(t)); place.append(x) }
        }
        var open: Sung?
        for line in layout {
            for run in line {
                let box = run.typographicBounds.rect
                if let w = run[Sung.self] {
                    if open?.start != w.start || open?.end != w.end { if let o = open { knot(o.end, width) }; knot(w.start, width); open = w }
                }
                runs.append((run, box, width))
                if run[Sung.self] != nil { width += box.width }
            }
        }
        if let o = open { knot(max(o.end, o.start + 80), width) }
        let at = Karaoke.curve(time, place, Double(now)), soft = 15.0
        for (run, box, from) in runs {
            let x = at - from
            if x <= 0 { continue }
            if x >= box.width + soft { ctx.draw(run); continue }
            // the front glows a little in the colour of the app
            var lit = ctx
            lit.addFilter(.shadow(color: tint.opacity(0.55), radius: 8))
            let edge = box.minX + x
            lit.clipToLayer { mask in
                mask.fill(Path(box.insetBy(dx: -14, dy: -14)), with: .linearGradient(Gradient(colors: [.white, .clear]), startPoint: CGPoint(x: edge - soft, y: 0), endPoint: CGPoint(x: edge + soft * 0.3, y: 0)))
            }
            lit.draw(run)
        }
    }
    /// a monotone cubic curve
    static func curve(_ t: [Double], _ v: [Double], _ now: Double) -> Double {
        guard let first = t.first, now > first else { return 0 }
        guard now < t[t.count - 1] else { return v[v.count - 1] + 40 }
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
