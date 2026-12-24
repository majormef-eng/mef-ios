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
    @State private var tint = Look.raised
    @State private var drag: Double?
    @State private var room = false
    @State private var sound = false
    var body: some View {
        if let t = player.track {
            VStack(spacing: 0) {
                HStack {
                    Button { room = true } label: { HStack(spacing: 5) { Image(systemName: "person.2.wave.2.fill"); if let r = Rooms.shared.room { Text("\(r.count)").font(.semi(13)) } } }.foregroundStyle(Rooms.shared.room == nil ? Look.soft : store.accent).frame(minWidth: 44, minHeight: 44).accessibilityLabel("Слушать вместе")
                    Text(Rooms.shared.room?.status ?? (player.isWave ? "Моя волна" : t.albumTitle)).font(.semi(13)).foregroundStyle(Look.soft).lineLimit(1).frame(maxWidth: .infinity)
                    RoutePicker().frame(width: 44, height: 44).accessibilityLabel("Наушники и колонки")
                }.padding(.horizontal, 16).padding(.top, 18)
                Group {
                    switch pane {
                    case .cover:
                        Cover(url: t.cover, size: 900, corner: 20).shadow(color: .black.opacity(0.45), radius: 30, y: 14).padding(.horizontal, 28)
                            .thump(1.4).scaleEffect(player.playing ? 1 : 0.9).animation(.spring(duration: 0.45, bounce: 0.25), value: player.playing)
                            .gesture(DragGesture(minimumDistance: 30).onEnded { g in if g.translation.width < -70 { player.next() } else if g.translation.width > 70 { player.previous() } })
                    case .lyrics: LyricsView(track: t).id(t.id)
                    case .queue: QueueView()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.title).font(.bold(23)).onTapGesture { if !t.albumId.isEmpty { Router.shared.open(.album(t.albumId, t.albumTitle)) } }
                        Text(t.artist).font(.semi(16)).foregroundStyle(Look.soft).onTapGesture { if !t.artistId.isEmpty { Router.shared.open(.artist(t.artistId, t.artist)) } }
                    }.lineLimit(1)
                    Spacer()
                    Button { store.toggleLike(t) } label: {
                        Image(systemName: store.likedIds.contains(t.id) ? "heart.fill" : "heart").font(.title2).foregroundStyle(store.likedIds.contains(t.id) ? store.accent : Look.text)
                            .symbolEffect(.bounce, value: store.likedIds.contains(t.id)).frame(width: 44, height: 44)
                    }.accessibilityLabel("Мне нравится").sensoryFeedback(.impact(weight: .light), trigger: store.likedIds.contains(t.id))
                    Menu { TrackMenu(track: t) } label: { Image(systemName: "ellipsis").font(.title3).foregroundStyle(Look.text).frame(width: 40, height: 44) }.accessibilityLabel("Действия с треком")
                }.padding(.horizontal, 26).padding(.top, 12)
                VStack(spacing: 2) {
                    Slider(value: Binding(get: { min(drag ?? player.position, max(player.duration, 1)) }, set: { drag = $0 }), in: 0...max(player.duration, 1)) { editing in
                        if !editing, let d = drag { player.seek(d); drag = nil }
                    }.tint(Look.text).accessibilityLabel("Перемотка")
                    HStack { Text(clock(drag ?? player.position)); Spacer(); Text(clock(player.duration)) }.font(.body(12)).monospacedDigit().foregroundStyle(Look.soft)
                }.padding(.horizontal, 26).padding(.top, 8)
                controls.padding(.top, 6)
                HStack {
                    paneButton("quote.bubble", "Текст", .lyrics)
                    Spacer()
                    Button { store.isSaved(t) ? store.say("Трек уже скачан") : store.download(t) } label: {
                        Group { if let p = store.loading[t.id] { ProgressView(value: p).progressViewStyle(.circular) } else { Image(systemName: store.isSaved(t) ? "checkmark.circle.fill" : "arrow.down") } }.frame(width: 24, height: 24)
                    }.buttonStyle(.glass).accessibilityLabel("Скачать")
                    Button { sound = true } label: { Image(systemName: "slider.vertical.3").foregroundStyle(Sound.shared.now.enabled ? store.accent : Look.text).frame(width: 24, height: 24) }.buttonStyle(.glass).accessibilityLabel("Звук")
                    Spacer()
                    paneButton("list.bullet", "Очередь", .queue)
                }.padding(.horizontal, 26).padding(.vertical, 18)
            }
            .foregroundStyle(Look.text)
            .background { LinearGradient(colors: [tint, Look.canvas], startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
            .presentationBackground(Look.canvas)
            .sheet(isPresented: $room) { RoomView().presentationDetents([.medium, .large]) }
            .sheet(isPresented: $sound) { NavigationStack { SoundView().background(Look.surface).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { sound = false } } } } }
            .task(id: t.cover) { let c = await Images.shared.tint(t.cover); withAnimation(.easeInOut(duration: 0.7)) { tint = c } }
        }
    }
    private var controls: some View {
        HStack {
            small("shuffle", player.shuffle, "Перемешать") { player.toggleShuffle() }
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 28)).frame(width: 60, height: 60) }.accessibilityLabel("Предыдущий трек")
            Button { player.toggle() } label: {
                ZStack {
                    Circle().fill(store.accent)
                    if player.buffering { ProgressView().tint(Look.onAccent) }
                    else { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 32)).foregroundStyle(Look.onAccent).contentTransition(.symbolEffect(.replace)) }
                }.frame(width: 76, height: 76)
            }.buttonStyle(Press()).accessibilityLabel(player.playing ? "Пауза" : "Играть")
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 28)).frame(width: 60, height: 60) }.accessibilityLabel("Следующий трек")
            Spacer()
            small(player.repeating == .one ? "repeat.1" : "repeat", player.repeating != .off, "Повтор") { player.cycleRepeat() }
        }.padding(.horizontal, 22)
    }
    private func small(_ icon: String, _ on: Bool, _ name: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: icon).font(.title3).foregroundStyle(on ? store.accent : Look.soft).frame(width: 44, height: 44) }.accessibilityLabel(name)
    }
    private func paneButton(_ icon: String, _ title: String, _ target: Pane) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.28)) { pane = pane == target ? .cover : target } } label: {
            Label(title, systemImage: icon).font(.semi(13)).foregroundStyle(pane == target ? store.accent : Look.text)
        }.buttonStyle(.glass)
    }
}

struct QueueView: View {
    private let player = Player.shared
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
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
                        } label: { Image(systemName: "textformat.size").frame(width: 24, height: 26) }.buttonStyle(.glass).padding(.trailing, 18).accessibilityLabel("Настройки текста")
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
    private func synced(_ lines: [LyricLine]) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !player.playing)) { _ in
            let now = Int(player.time * 1000) + shift
            Rows(lines: lines, active: lines.lastIndex { $0.start <= now + 150 } ?? -1, now: now, touched: $touched)
        }
    }
    private struct Rows: View {
        let lines: [LyricLine], active: Int, now: Int
        @Binding var touched: Date
        var body: some View {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(lines) { l in
                            Line(line: l, on: l.id == active, now: l.id == active ? now : 0).equatable()
                                .contentShape(.rect).onTapGesture { Player.shared.seek(Double(l.start) / 1000) }.id(l.id)
                        }
                    }.padding(.horizontal, 26).padding(.vertical, 160)
                }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .simultaneousGesture(DragGesture().onChanged { _ in touched = .now })
                .onChange(of: active, initial: true) {
                    // after a swipe the reader keeps control for a few seconds
                    if active >= 0, Date.now.timeIntervalSince(touched) > 3 { withAnimation(.spring(duration: 0.6)) { proxy.scrollTo(active, anchor: UnitPoint(x: 0.5, y: 0.36)) } }
                }
            }
        }
    }
    /// only the sung line is drawn again on every frame
    private struct Line: View, Equatable {
        let line: LyricLine, on: Bool, now: Int
        nonisolated static func == (a: Line, b: Line) -> Bool { a.line.id == b.line.id && a.on == b.on && a.now == b.now }
        var body: some View {
            Group {
                if on, !line.words.isEmpty { text.textRenderer(Karaoke(now: now, tint: Store.shared.accent)) }
                else { Text(line.text).opacity(on ? 1 : 0.34) }
            }
            .font(.bold(26)).foregroundStyle(Look.text).frame(maxWidth: .infinity, alignment: .leading)
            .scaleEffect(on ? 1 : 0.96, anchor: .leading).animation(.spring(duration: 0.4), value: on)
        }
        private var text: Text {
            line.words.enumerated().reduce(Text("")) { sum, w in
                let word = w.element.text.trimmingCharacters(in: .whitespaces)
                return sum + Text(word).customAttribute(Sung(start: w.element.start, end: w.element.end)) + Text(w.offset + 1 < line.words.count ? " " : "")
            }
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
                let part = min(1, max(0, Double(now - w.start) / Double(max(80, w.end - w.start))))
                let box = run.typographicBounds.rect.insetBy(dx: -10, dy: -10)
                if part < 1 { var dim = ctx; dim.opacity = 0.34; dim.draw(run) }
                guard part > 0 else { continue }
                var lit = ctx
                let glow = now < w.end ? 0.55 + 0.45 * sin(part * .pi) : max(0, 1 - Double(now - w.end) / 450) * 0.55
                lit.addFilter(.shadow(color: tint.opacity(glow), radius: 9))
                if part < 1 {
                    let x = box.minX + 10 + (box.width - 20) * part
                    lit.clipToLayer { mask in
                        mask.fill(Path(box), with: .linearGradient(Gradient(colors: [.white, .clear]), startPoint: CGPoint(x: x - 8, y: 0), endPoint: CGPoint(x: x + 8, y: 0)))
                    }
                }
                lit.draw(run)
            }
        }
    }
}
