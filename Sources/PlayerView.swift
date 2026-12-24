import SwiftUI

struct MiniPlayer: View {
    private let player = Player.shared
    var body: some View {
        HStack(spacing: 11) {
            if let t = player.track {
                Cover(url: t.cover, corner: 7).frame(width: 34)
                VStack(alignment: .leading, spacing: 1) { Text(t.title).font(.semi(14)).foregroundStyle(Look.text); Text(t.artist).font(.body(12)).foregroundStyle(Look.soft) }.lineLimit(1)
            } else { Text("Включить мою волну").font(.semi(14)).foregroundStyle(Look.soft) }
            Spacer(minLength: 4)
            if player.buffering { ProgressView().frame(width: 36) }
            else { Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 36, height: 40).contentTransition(.symbolEffect(.replace)) }.accessibilityLabel(player.playing ? "Пауза" : "Играть") }
            if player.track != nil { Button { player.next() } label: { Image(systemName: "forward.fill").frame(width: 34, height: 40) }.accessibilityLabel("Следующий трек") }
        }
        .foregroundStyle(Look.text).padding(.horizontal, 14).contentShape(.rect)
        .onTapGesture { player.track == nil ? player.playWave() : (Router.shared.player = true) }
    }
}

struct PlayerView: View {
    enum Pane { case cover, lyrics, queue }
    private let player = Player.shared
    private let store = Store.shared
    @State private var pane = Pane.cover
    @State private var room = false
    @State private var sound = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        if let t = player.track {
            VStack(spacing: 0) {
                top(t)
                Group {
                    switch pane {
                    case .cover: Art(track: t)
                    case .lyrics: LyricsView(track: t).id(t.id)
                    case .queue: QueueView()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.blurReplace)
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.title).font(.bold(23)).onTapGesture { if !t.albumId.isEmpty { Router.shared.open(.album(t.albumId, t.albumTitle)) } }
                        Text(t.artist).font(.semi(16)).foregroundStyle(Look.soft).onTapGesture { if !t.artistId.isEmpty { Router.shared.open(.artist(t.artistId, t.artist)) } }
                    }.lineLimit(1).id(t.id).transition(.blurReplace)
                    Spacer(minLength: 8)
                    if !t.isLocal {
                        Button { store.toggleLike(t) } label: {
                            Image(systemName: store.likedIds.contains(t.id) ? "heart.fill" : "heart").font(.title2).foregroundStyle(store.likedIds.contains(t.id) ? store.accent : Look.text)
                                .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: store.likedIds.contains(t.id)).frame(width: 44, height: 44)
                        }.buttonStyle(Press()).accessibilityLabel("Мне нравится").sensoryFeedback(.impact(weight: .light), trigger: store.likedIds.contains(t.id))
                    }
                    Menu { TrackMenu(track: t) } label: { Image(systemName: "ellipsis").font(.title3).foregroundStyle(Look.text).frame(width: 44, height: 44).contentShape(.rect) }.accessibilityLabel("Действия с треком")
                }.padding(.leading, 28).padding(.trailing, 16).padding(.top, 8)
                Progress().padding(.horizontal, 28).padding(.top, 8)
                controls.padding(.top, 4)
                bottom(t).padding(.horizontal, 28).padding(.top, 14).padding(.bottom, 12)
            }
            .animation(.smooth(duration: 0.35), value: t.id)
            .foregroundStyle(Look.text)
            .background { Light(cover: t.cover) }
            .toasts()
            .sheet(isPresented: $room) { RoomView().presentationDetents([.medium, .large]).sheetBack() }
            .sheet(isPresented: $sound) { NavigationStack { SoundView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { sound = false } } } }.sheetBack() }
        } else { Color.clear.onAppear { dismiss() } }
    }
    private func top(_ t: Track) -> some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "chevron.down").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel("Свернуть плеер")
            Text(Rooms.shared.room?.status ?? (player.isWave ? "Моя волна" : t.albumTitle)).font(.semi(14)).foregroundStyle(Look.soft).lineLimit(1).frame(maxWidth: .infinity).contentTransition(.opacity)
            Button { room = true } label: {
                Image(systemName: "person.2.wave.2.fill").font(.system(size: 17)).frame(width: 44, height: 44).contentShape(.rect)
                    .overlay(alignment: .topTrailing) { if let r = Rooms.shared.room { Text("\(r.count)").font(.semi(11)).foregroundStyle(Look.onAccent).padding(.horizontal, 5).padding(.vertical, 1).background(store.accent, in: .capsule) } }
            }.buttonStyle(Press()).foregroundStyle(Rooms.shared.room == nil ? Look.soft : store.accent).accessibilityLabel("Слушать вместе")
        }.padding(.horizontal, 16).padding(.top, 4)
    }
    private func bottom(_ t: Track) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 0) {
                paneButton("quote.bubble", "Текст", .lyrics)
                Spacer(minLength: 0)
                Button { sound = true } label: { Image(systemName: "slider.vertical.3").foregroundStyle(Sound.shared.now.enabled ? store.accent : Look.text).frame(width: 26, height: 28) }.soft().accessibilityLabel("Звук")
                Spacer(minLength: 0)
                RoutePicker().frame(width: 34, height: 34).padding(4).accessibilityLabel("Наушники и колонки")
                Spacer(minLength: 0)
                Button { store.isSaved(t) ? store.say("Трек уже скачан") : store.download(t) } label: {
                    Group { if let p = store.loading[t.id] { ProgressView(value: p).progressViewStyle(.circular) } else { Image(systemName: store.isSaved(t) ? "checkmark" : "arrow.down").contentTransition(.symbolEffect(.replace)) } }.frame(width: 26, height: 28)
                }.soft().accessibilityLabel("Скачать")
                Spacer(minLength: 0)
                paneButton("list.bullet", "Очередь", .queue)
            }
        }
    }
    private var controls: some View {
        HStack(spacing: 0) {
            small("shuffle", player.shuffle, "Перемешать") { player.toggleShuffle() }
            Spacer(minLength: 0)
            Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 28)).frame(width: 64, height: 64).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel("Предыдущий трек")
            Spacer(minLength: 0)
            Button { player.toggle() } label: {
                ZStack {
                    Circle().fill(store.accent)
                    if player.buffering { ProgressView().tint(Look.onAccent) }
                    else { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 32)).foregroundStyle(Look.onAccent).contentTransition(.symbolEffect(.replace)) }
                }.frame(width: 76, height: 76)
            }.buttonStyle(Press()).accessibilityLabel(player.playing ? "Пауза" : "Играть").sensoryFeedback(.impact(weight: .medium), trigger: player.playing)
            Spacer(minLength: 0)
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 28)).frame(width: 64, height: 64).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel("Следующий трек")
            Spacer(minLength: 0)
            small(player.repeating == .one ? "repeat.1" : "repeat", player.repeating != .off, "Повтор") { player.cycleRepeat() }
        }.padding(.horizontal, 20)
    }
    private func small(_ icon: String, _ on: Bool, _ name: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: icon).font(.title3).foregroundStyle(on ? store.accent : Look.soft).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 44).contentShape(.rect) }.buttonStyle(Press()).sensoryFeedback(.selection, trigger: on).accessibilityLabel(name)
    }
    private func paneButton(_ icon: String, _ title: String, _ target: Pane) -> some View {
        Button { withAnimation(.smooth(duration: 0.38)) { pane = pane == target ? .cover : target } } label: {
            Image(systemName: icon).foregroundStyle(pane == target ? store.accent : Look.text).frame(width: 26, height: 28)
        }.soft().accessibilityLabel(title)
    }
}

/// The cover; a swipe changes the track and the cover follows the finger.
private struct Art: View {
    let track: Track
    private let player = Player.shared
    @State private var drag: CGFloat = 0
    var body: some View {
        GeometryReader { g in
            let side = max(120, min(g.size.width - 56, g.size.height - 28))
            Cover(url: track.cover, size: 900, corner: 24).frame(width: side, height: side).shadow(color: .black.opacity(0.4), radius: 28, y: 14)
                .id(track.id).transition(.blurReplace)
                .thump(1.4).scaleEffect(player.playing ? 1 : 0.9).animation(.spring(duration: 0.5, bounce: 0.28), value: player.playing)
                .offset(x: drag).rotationEffect(.degrees(drag / 28)).opacity(1 - abs(drag) / 600)
                .position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 18)
            .onChanged { v in if abs(v.translation.width) > abs(v.translation.height) || drag != 0 { drag = v.translation.width * 0.7 } }
            .onEnded { v in
                let far = v.predictedEndTranslation.width
                if drag != 0, far < -140 { player.next() } else if drag != 0, far > 140 { player.previous() }
                withAnimation(.spring(duration: 0.45, bounce: 0.3)) { drag = 0 }
            })
    }
}

/// The time line alone: it moves four times a second and must not redraw the whole player.
private struct Progress: View {
    private let player = Player.shared
    @State private var drag: Double?
    var body: some View {
        VStack(spacing: 2) {
            Slider(value: Binding(get: { min(drag ?? player.position, max(player.duration, 1)) }, set: { drag = $0 }), in: 0...max(player.duration, 1)) { editing in
                if !editing, let d = drag { player.seek(d); drag = nil }
            }.tint(Look.text).accessibilityLabel("Перемотка")
            HStack { Text(clock(drag ?? player.position)); Spacer(); Text(clock(player.duration)) }.font(.body(12)).monospacedDigit().foregroundStyle(Look.soft)
        }
    }
}

/// The light of the cover behind the player.
private struct Light: View {
    let cover: String
    @State private var tint = Look.raised
    var body: some View {
        ZStack {
            if Store.shared.glass == 0 || cover.isEmpty { LinearGradient(colors: [tint, Look.canvas], startPoint: .top, endPoint: .bottom) }
            else { Backdrop(url: cover, dim: 0.22); LinearGradient(colors: [.clear, Look.canvas.opacity(0.6)], startPoint: .center, endPoint: .bottom) }
        }.ignoresSafeArea()
        .task(id: cover) { let c = await Images.shared.tint(cover); withAnimation(.smooth(duration: 0.7)) { tint = c } }
    }
}

struct QueueView: View {
    private let player = Player.shared
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(Array(player.queue.enumerated()), id: \.offset) { i, t in
                        TrackRow(track: t, remove: i == player.index ? nil : { _ in player.remove(i) }) { player.jump(i) }.opacity(i < player.index ? 0.45 : 1).id(i)
                    }
                }.padding(.vertical, 12)
            }.onAppear { proxy.scrollTo(player.index, anchor: .center) }
        }
    }
}

struct LyricsView: View {
    let track: Track
    private let player = Player.shared
    @State private var lyrics: Lyrics?
    @State private var failed: String?
    @State private var touched = Date.distantPast
    @State private var shift = 0
    @AppStorage("lyricsByLine") private var byLine = false
    var body: some View {
        Group {
            if let l = lyrics {
                let words = l.lines.contains { !$0.words.isEmpty }
                if !l.lines.isEmpty {
                    synced(byLine && !l.byLine.isEmpty ? l.byLine : l.lines).overlay(alignment: .topTrailing) {
                        Menu {
                            if words { Picker("Подсветка", selection: $byLine) { Text("По словам").tag(false); Text("По строкам").tag(true) } }
                            Section("Сдвиг текста: \(String(format: "%+.1f", Double(shift) / 1000)) с") {
                                Button("Текст раньше", systemImage: "backward") { move(500) }
                                Button("Текст позже", systemImage: "forward") { move(-500) }
                                if shift != 0 { Button("Сбросить") { move(-shift) } }
                            }
                        } label: { Image(systemName: "textformat.size").frame(width: 24, height: 26) }.soft().padding(.trailing, 18).accessibilityLabel("Настройки текста")
                    }
                }
                else if !l.plain.isEmpty { ScrollView { Text(l.plain).font(.bold(21)).lineSpacing(8).frame(maxWidth: .infinity, alignment: .leading).padding(26) } }
                else { Notice(icon: "quote.bubble", title: l.instrumental ? "Здесь без слов" : "Текст не найден", text: l.instrumental ? "Это инструментал, просто слушай." : "Для этого трека пока нет слов.") }
            }
            else if let failed { Notice(icon: "wifi.slash", title: "Не загрузилось", text: failed) { self.failed = nil; Task { await load() } } }
            else { ProgressView().controlSize(.large) }
        }.task { shift = (UserDefaults.standard.dictionary(forKey: "lyricsShift")?[track.id] as? Int) ?? 0; await load() }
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
            lyrics = l
            if l.align == "needs_audio" { try await offer() }
            guard ["needs_audio", "queued"].contains(l.align) else { return }
            // the server is timing every word: the lyrics change by themselves when it is done
            while true {
                try await Task.sleep(for: .seconds(15))
                let status = try await API.shared.get("lyrics/status", ["id": track.id])["align"].str
                if status == "ready" || status == "done" { let new = Lyrics(try await Store.shared.lyrics(track)); withAnimation { lyrics = new }; return }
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
    private func synced(_ lines: [LyricLine]) -> some View { let all = LyricLine.staged(lines); return Rows(lines: all, shift: shift, touched: $touched).id(all.count) }

    /// The page is built once. Only the number of the sung line changes it, and only that line follows the clock.
    private struct Rows: View {
        let lines: [LyricLine], shift: Int
        @Binding var touched: Date
        @State private var active = -1
        @State private var place = ScrollPosition(idType: Int.self)
        private let player = Player.shared
        private func current() -> Int {
            let now = Int(player.time * 1000) + shift + 120
            // the lines are in order: half of them drops out at every step
            var low = 0, high = lines.count
            while low < high { let mid = (low + high) / 2; if lines[mid].start <= now { low = mid + 1 } else { high = mid } }
            return low - 1
        }
        var body: some View {
            GeometryReader { g in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(lines) { l in
                            Line(line: l, distance: active < 0 ? 2 : abs(l.id - active), shift: shift).equatable()
                                .contentShape(.rect).onTapGesture { touched = .distantPast; player.seek(Double(l.start - shift) / 1000) }.id(l.id)
                        }
                    }.scrollTargetLayout().padding(.horizontal, 28).padding(.top, g.size.height * 0.36).padding(.bottom, g.size.height * 0.6)
                }
                .scrollPosition($place, anchor: UnitPoint(x: 0.5, y: 0.38))
                .onScrollPhaseChange { _, phase in if phase == .interacting { touched = .now } }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14), .init(color: .black, location: 0.82), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            }
            .background {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.playing)) { _ in
                    let now = current()
                    Color.clear.onChange(of: now, initial: true) { move(now) }
                }
            }
            .onChange(of: player.position) { if !player.playing { move(current()) } }
        }
        private func move(_ to: Int) {
            guard to != active else { return }
            let far = active < 0 || abs(to - active) > 6
            withAnimation(.smooth(duration: 0.45)) { active = to }
            // after a swipe the reader keeps control for a few seconds
            guard to >= 0, Date.now.timeIntervalSince(touched) > 3 else { return }
            withAnimation(far ? .smooth(duration: 0.4) : .spring(duration: 0.75, bounce: 0.08)) { place.scrollTo(id: to, anchor: UnitPoint(x: 0.5, y: 0.38)) }
        }
    }
    private struct Line: View, Equatable {
        let line: LyricLine, distance: Int, shift: Int
        private var on: Bool { distance == 0 }
        nonisolated static func == (a: Line, b: Line) -> Bool { a.line == b.line && min(a.distance, 4) == min(b.distance, 4) && a.shift == b.shift }
        var body: some View {
            Group {
                if line.note { Note(line: line, on: on, shift: shift) }
                else if line.words.isEmpty { Text(line.text) }
                else {
                    // the same text always, so nothing jumps when a line's turn comes
                    TimelineView(.animation(paused: !on || !Player.shared.playing)) { _ in
                        text.textRenderer(Karaoke(now: on ? Int(Player.shared.time * 1000) + shift : .max, tint: Store.shared.accent))
                    }
                }
            }
            .font(.bold(27)).foregroundStyle(Look.text).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            .scaleEffect(on ? 1 : 0.94, anchor: .leading).opacity(on ? 1 : distance == 1 ? 0.42 : distance == 2 ? 0.32 : 0.24)
        }
        private var text: Text {
            line.words.enumerated().reduce(Text("")) { sum, w in
                let word = w.element.text.trimmingCharacters(in: .whitespaces)
                return sum + Text(word).customAttribute(Sung(start: w.element.start, end: w.element.end)) + Text(w.offset + 1 < line.words.count ? " " : "")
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

/// Light runs through each word at the singer's pace, with a glow while it is sung.
struct Karaoke: TextRenderer {
    var now: Int
    var tint: Color
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let w = run[Sung.self], now < w.end + 450 else { ctx.draw(run); continue }
                let raw = min(1, max(0, Double(now - w.start) / Double(max(80, w.end - w.start)))), part = raw * raw * (3 - 2 * raw) * 0.35 + raw * 0.65
                let box = run.typographicBounds.rect.insetBy(dx: -10, dy: -10)
                if part < 1 { var dim = ctx; dim.opacity = 0.34; dim.draw(run) }
                guard part > 0 else { continue }
                var lit = ctx
                let glow = now < w.end ? 0.55 + 0.45 * sin(part * .pi) : max(0, 1 - Double(now - w.end) / 450) * 0.55
                lit.addFilter(.shadow(color: tint.opacity(glow), radius: 9))
                if part < 1 {
                    let x = box.minX + 10 + (box.width - 20) * part
                    lit.clipToLayer { mask in
                        mask.fill(Path(box), with: .linearGradient(Gradient(colors: [.white, .clear]), startPoint: CGPoint(x: x - 13, y: 0), endPoint: CGPoint(x: x + 13, y: 0)))
                    }
                }
                lit.draw(run)
            }
        }
    }
}
