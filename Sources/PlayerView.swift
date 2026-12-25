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
    /// only the words are on the screen
    @State private var quiet = false
    @State private var touched = 0
    @Environment(\.dismiss) private var dismiss
    private struct Quiet: Hashable { var pane: Pane, touched: Int, playing: Bool, open: Bool }
    private func wake() { touched += 1; if quiet { withAnimation(.smooth(duration: 0.4)) { quiet = false } } }
    var body: some View {
        if let t = player.track {
            VStack(spacing: 0) {
                if !quiet { top(t).transition(.move(edge: .top).combined(with: .opacity)) }
                Group {
                    switch pane {
                    case .cover: Art(track: t)
                    case .lyrics: LyricsView(track: t, touch: wake, bare: quiet).id(t.id)
                    case .queue: QueueView()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.blurReplace)
                if !quiet { VStack(spacing: 0) {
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
                }.transition(.move(edge: .bottom).combined(with: .opacity)) }
            }
            // three seconds of reading: everything but the words leaves, a touch brings it back
            .task(id: Quiet(pane: pane, touched: touched, playing: player.playing, open: room || sound)) {
                guard pane == .lyrics, player.playing, !room, !sound, !UIAccessibility.isVoiceOverRunning else { if quiet { wake() }; return }
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { withAnimation(.smooth(duration: 0.7)) { quiet = true } }
            }
            #if targetEnvironment(simulator)
            .onChange(of: Tour.words.lyrics) { pane = Tour.words.lyrics ? .lyrics : .cover }
            #endif
            .persistentSystemOverlays(quiet ? .hidden : .automatic)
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

/// The cover; a swipe changes the track and the cover follows the finger. With depth it stands in space: it sways a little and turns to the finger.
private struct Art: View {
    let track: Track
    private let player = Player.shared
    @State private var drag: CGFloat = 0
    @State private var lean = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let deep = Store.shared.depth && !still && !Economy.shared.calm
        GeometryReader { g in
            let side = max(120, min(g.size.width - 56, g.size.height - 28))
            TimelineView(.animation(minimumInterval: Economy.shared.frames ? 1 / 30 : 1 / 60, paused: !deep || !player.playing)) { c in
                let t = c.date.timeIntervalSinceReferenceDate
                let x = deep ? sin(t * 0.55) * 7 + lean.width : 0, y = deep ? cos(t * 0.42) * 4.5 - lean.height : 0
                Cover(url: track.cover, size: 900, corner: 24).frame(width: side, height: side)
                    .overlay {
                        // the light slides over the glossy side that turns to it
                        if deep { LinearGradient(stops: [.init(color: .clear, location: 0.1), .init(color: .white.opacity(0.16), location: 0.5), .init(color: .clear, location: 0.9)], startPoint: UnitPoint(x: x / 9 - 0.5, y: 0), endPoint: UnitPoint(x: x / 9 + 0.9, y: 1)).clipShape(.rect(cornerRadius: 24)).allowsHitTesting(false) }
                    }
                    .rotation3DEffect(.degrees(x), axis: (0, 1, 0), perspective: 0.55).rotation3DEffect(.degrees(y), axis: (1, 0, 0), perspective: 0.55)
                    .shadow(color: .black.opacity(0.42), radius: 28, x: -x * 1.4, y: 16 + y)
            }
            .id(track.id).transition(.blurReplace)
            .thump(1.4).scaleEffect(player.playing ? 1 : 0.9).animation(.spring(duration: 0.5, bounce: 0.28), value: player.playing)
            .offset(x: drag).rotationEffect(.degrees(drag / 28)).opacity(1 - abs(drag) / 600)
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 18)
            .onChanged { v in
                if abs(v.translation.width) > abs(v.translation.height) || drag != 0 { drag = v.translation.width * 0.7 }
                if deep { lean = CGSize(width: max(-16, min(16, v.translation.width / 9)), height: max(-12, min(12, v.translation.height / 12))) }
            }
            .onEnded { v in
                let far = v.predictedEndTranslation.width
                if drag != 0, far < -140 { player.next() } else if drag != 0, far > 140 { player.previous() }
                withAnimation(.spring(duration: 0.45, bounce: 0.3)) { drag = 0; lean = .zero }
            })
    }
}

/// The time line: the played part is a wave that runs while the music does and lies flat on pause. It is touched anywhere, there is no knob.
private struct Progress: View {
    private let player = Player.shared
    @State private var drag: Double?
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let long = max(player.duration, 1)
        VStack(spacing: 4) {
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                TimelineView(.animation(minimumInterval: Economy.shared.frames ? 1 / 30 : nil, paused: !player.playing || player.buffering)) { c in
                    let part = min(1, max(0, (drag ?? player.time) / long)), at = w * part
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2)).frame(width: max(0, w - at - 7), height: 5).offset(x: min(w, at + 7))
                        Ripple(at: at, phase: c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000) * 4.6, swell: 3.6 + Double(player.playing ? Pulse.now.bass : 0) * 2.6,
                               life: player.playing && !player.buffering && drag == nil && !still ? 1 : 0)
                            .stroke(.white, style: StrokeStyle(lineWidth: drag == nil ? 5 : 8, lineCap: .round, lineJoin: .round))
                            .animation(.smooth(duration: 0.45), value: player.playing).animation(.smooth(duration: 0.45), value: player.buffering).animation(.smooth(duration: 0.25), value: drag == nil)
                    }.frame(width: w, height: h)
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag = long * min(1, max(0, $0.location.x / max(1, w))) }.onEnded { _ in if let d = drag { player.seek(d) }; drag = nil })
            }.frame(height: 34)
            HStack { Text(clock(drag ?? player.position)); Spacer(); Text(clock(player.duration)) }.font(.body(12)).monospacedDigit().foregroundStyle(Look.soft)
        }
        .sensoryFeedback(.selection, trigger: drag == nil)
        .accessibilityElement(children: .ignore).accessibilityLabel("Перемотка").accessibilityValue("\(clock(player.position)) из \(clock(player.duration))")
        .accessibilityAdjustableAction { player.seek(min(long, max(0, player.position + ($0 == .increment ? 15 : -15)))) }
    }
    private struct Ripple: Shape {
        var at: Double, phase: Double, swell: Double, life: Double
        var animatableData: Double { get { life } set { life = newValue } }
        func path(in r: CGRect) -> Path {
            var p = Path()
            let start = 2.5, end = max(start + 0.1, at)
            p.move(to: CGPoint(x: start, y: r.midY))
            // it grows out of the beginning and lies down again where the music is
            for x in stride(from: start, through: end, by: 1.5) {
                let edge: Double = min(1, (x - start) / 22) * min(1, (end - x) / 16)
                let lift: Double = life * swell * edge * sin(x * 0.23 - phase)
                p.addLine(to: CGPoint(x: x, y: r.midY + lift))
            }
            p.addLine(to: CGPoint(x: end, y: r.midY))
            return p
        }
    }
}

/// The light of the cover behind the player: folds of silk, or a calm blur.
private struct Light: View {
    let cover: String
    @State private var tint = Look.raised
    var body: some View {
        ZStack {
            if cover.isEmpty { LinearGradient(colors: [tint, Look.canvas], startPoint: .top, endPoint: .bottom) }
            else if Store.shared.silk, !Economy.shared.calm {
                SilkView(cover: cover, playing: Player.shared.playing)
                LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.42)], startPoint: .center, endPoint: .bottom)
            }
            else if Store.shared.glass == 0 { LinearGradient(colors: [tint, Look.canvas], startPoint: .top, endPoint: .bottom) }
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
