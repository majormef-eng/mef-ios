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
    var body: some View {
        if let t = player.track {
            VStack(spacing: 0) {
                Text(player.isWave ? "Моя волна" : t.albumTitle).font(.semi(13)).foregroundStyle(Look.soft).lineLimit(1).padding(.top, 26)
                Group {
                    switch pane {
                    case .cover:
                        Cover(url: t.cover, size: 900, corner: 20).shadow(color: .black.opacity(0.45), radius: 30, y: 14).padding(.horizontal, 28)
                            .scaleEffect(player.playing ? 1 : 0.9).animation(.spring(duration: 0.45, bounce: 0.25), value: player.playing)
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
                    Spacer()
                    paneButton("list.bullet", "Очередь", .queue)
                }.padding(.horizontal, 26).padding(.vertical, 18)
            }
            .foregroundStyle(Look.text)
            .background { LinearGradient(colors: [tint, Look.canvas], startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
            .presentationBackground(Look.canvas)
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
                        TrackRow(track: t) { player.jump(i) }.opacity(i < player.index ? 0.45 : 1).id(i)
                    }
                }.padding(.vertical, 12)
            }.onAppear { proxy.scrollTo(player.index, anchor: .center) }
        }
    }
}

struct LyricsView: View {
    let track: Track
    private let player = Player.shared
    @State private var touched = Date.distantPast
    var body: some View {
        Loader(load: {
            Lyrics(try await API.shared.get("lyrics", ["id": track.id, "title": track.title, "artist": track.artist, "album": track.albumTitle, "duration": "\(track.durationMs)"]))
        }) { l in
            if !l.lines.isEmpty { synced(l.lines) }
            else if !l.plain.isEmpty { ScrollView { Text(l.plain).font(.bold(21)).lineSpacing(8).frame(maxWidth: .infinity, alignment: .leading).padding(26) } }
            else { Notice(icon: "quote.bubble", title: l.instrumental ? "Здесь без слов" : "Текст не найден", text: l.instrumental ? "Это инструментал, просто слушай." : "Для этого трека пока нет слов.") }
        }
    }
    private func synced(_ lines: [LyricLine]) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.playing)) { _ in
            let now = Int(player.time * 1000)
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
                            line(l).font(.bold(26)).frame(maxWidth: .infinity, alignment: .leading)
                                .scaleEffect(l.id == active ? 1 : 0.96, anchor: .leading).animation(.spring(duration: 0.4), value: active)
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
        /// words light up one by one with the voice
        private func line(_ l: LyricLine) -> Text {
            guard l.id == active, !l.words.isEmpty else { return Text(l.text).foregroundStyle(Look.text.opacity(l.id == active ? 1 : 0.34)) }
            var out = AttributedString()
            for (i, w) in l.words.enumerated() {
                let part = min(1, max(0, Double(now - w.start) / Double(max(120, w.end - w.start))))
                var s = AttributedString(w.text.trimmingCharacters(in: .whitespaces) + (i + 1 < l.words.count ? " " : ""))
                s.foregroundColor = Look.text.opacity(0.34 + 0.66 * part)
                out += s
            }
            return Text(out)
        }
    }
}
