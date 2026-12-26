import SwiftUI

struct MiniPlayer: View {
    private let player = Player.shared
    @State private var skips = 0
    var body: some View {
        HStack(spacing: 11) {
            if let t = player.track {
                Cover(url: t.cover, corner: 6).frame(width: 32).id(t.id).transition(.blurReplace)
                VStack(alignment: .leading, spacing: 0) { Text(t.title).font(.semi(14)).foregroundStyle(Look.text); Text(t.artist).font(.body(12)).foregroundStyle(Look.soft) }.lineLimit(1).id(t.id).transition(.push(from: .trailing).combined(with: .opacity))
            } else { Text("Включить мою волну").font(.semi(14)).foregroundStyle(Look.text) }
            Spacer(minLength: 4)
            if player.buffering { ProgressView().frame(width: 36) }
            else { Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 20)).frame(width: 36, height: 40).contentShape(.rect).contentTransition(.symbolEffect(.replace)) }.accessibilityLabel(player.playing ? "Пауза" : "Играть") }
            if player.track != nil { Button { skips += 1; player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 17)).symbolEffect(.wiggle.right, value: skips).frame(width: 34, height: 40).contentShape(.rect) }.accessibilityLabel("Следующий трек") }
        }
        .animation(.smooth(duration: 0.35), value: player.track?.id)
        .foregroundStyle(Look.text).padding(.horizontal, 14).contentShape(.rect)
        .onTapGesture { player.track == nil ? player.playWave() : (Router.shared.player = true) }
    }
}

/// One cover for the whole screen: large while you listen, small in the corner while you read. It is always the same picture that moves.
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
    @State private var below: CGFloat = 330
    @Environment(\.dismiss) private var dismiss
    private struct Quiet: Hashable { var pane: Pane, touched: Int, playing: Bool, open: Bool }
    private func wake() { touched += 1; if quiet { withAnimation(.smooth(duration: 0.4)) { quiet = false } } }
    private static let move = Animation.spring(duration: 0.52, bounce: 0.14)
    var body: some View {
        if let t = player.track {
            GeometryReader { g in
                let small = pane != .cover, w = g.size.width, h = g.size.height
                ZStack(alignment: .top) {
                    Group {
                        switch pane {
                        case .cover: Color.clear
                        case .lyrics: LyricsView(track: t, touch: wake, bare: quiet).id(t.id).padding(.top, 98).padding(.bottom, quiet ? 0 : below).transition(.opacity.combined(with: .offset(y: 26)))
                        case .queue: QueueView().padding(.top, 98).padding(.bottom, below).transition(.opacity.combined(with: .offset(y: 26)))
                        }
                    }.frame(width: w, height: h)
                    Art(small: small, area: CGSize(width: w, height: h - below), index: player.index, queue: player.queue, playing: player.playing) { if small { withAnimation(PlayerView.move) { pane = .cover } } }
                        .animation(PlayerView.move, value: small)
                    if small { head(t).padding(.leading, 98).padding(.trailing, 20).frame(height: 62).padding(.top, 24).transition(.opacity.combined(with: .offset(y: 14))) }
                    Capsule().fill(.white.opacity(0.36)).frame(width: 37, height: 5).padding(.top, 6).accessibilityHidden(true)
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        if !quiet { panel(t).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { below = $0 }.transition(.opacity.combined(with: .offset(y: 40))) }
                    }.frame(width: w, height: h)
                }
            }
            // three seconds of reading: everything but the words leaves, a touch brings it back
            .task(id: Quiet(pane: pane, touched: touched, playing: player.playing, open: room || sound)) {
                guard pane == .lyrics, player.playing, !room, !sound, !UIAccessibility.isVoiceOverRunning else { if quiet { wake() }; return }
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { withAnimation(.smooth(duration: 0.6)) { quiet = true } }
            }
            #if targetEnvironment(simulator)
            .onChange(of: Tour.words.lyrics) { withAnimation(PlayerView.move) { pane = Tour.words.lyrics ? .lyrics : .cover } }
            .onChange(of: Tour.words.queue) { withAnimation(PlayerView.move) { pane = Tour.words.queue ? .queue : .cover } }
            #endif
            .persistentSystemOverlays(quiet ? .hidden : .automatic)
            .foregroundStyle(Look.text)
            .background { Light(cover: t.cover) }
            .toasts()
            .accessibilityAction(.escape) { dismiss() }
            .sheet(isPresented: $room) { RoomView().presentationDetents([.medium, .large]).sheetBack() }
            .sheet(isPresented: $sound) { NavigationStack { SoundView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { sound = false } } } }.sheetBack() }
        } else { Color.clear.onAppear { dismiss() } }
    }

    /// the name of the song, with its heart and its menu: under the large cover or beside the small one
    private func head(_ t: Track) -> some View {
        let small = pane != .cover, liked = store.likedIds.contains(t.id)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: small ? 1 : 2) {
                Text(t.title).font(small ? .semi(16) : .bold(23)).tracking(small ? 0 : -0.3).onTapGesture { if !t.albumId.isEmpty { Router.shared.open(.album(t.albumId, t.albumTitle, t.cover)) } }
                Text(t.artist).font(.body(small ? 15 : 18)).foregroundStyle(Look.soft).onTapGesture { if !t.artistId.isEmpty { Router.shared.open(.artist(t.artistId, t.artist, "")) } }
            }.lineLimit(1).id(t.id).transition(.blurReplace)
            Spacer(minLength: 4)
            if !t.isLocal {
                Button { store.toggleLike(t) } label: {
                    Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 16, weight: .semibold)).foregroundStyle(liked ? store.accent : .white)
                        .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce.up, value: liked).frame(width: 34, height: 34).background(.white.opacity(0.14), in: .circle).contentShape(.circle)
                }.buttonStyle(Press()).accessibilityLabel("Мне нравится").sensoryFeedback(.impact(weight: .light), trigger: liked)
            }
            Menu {
                Button("Звук и эквалайзер", systemImage: "slider.vertical.3") { sound = true }
                Button(Rooms.shared.room == nil ? "Слушать вместе" : "Комната", systemImage: "person.2.fill") { room = true }
                Divider()
                TrackMenu(track: t)
            } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(width: 34, height: 34).background(.white.opacity(0.14), in: .circle).contentShape(.circle) }.accessibilityLabel("Действия с треком")
        }.animation(.smooth(duration: 0.35), value: t.id)
    }
    private func panel(_ t: Track) -> some View {
        VStack(spacing: 0) {
            if let r = Rooms.shared.room { Button { room = true } label: { Label("\(r.status), \(r.count)", systemImage: "person.2.fill").font(.semi(13)).foregroundStyle(store.accent).contentTransition(.opacity) }.buttonStyle(Press()).padding(.bottom, 10) }
            if pane == .cover { head(t).padding(.horizontal, 28).padding(.bottom, 14).transition(.opacity.combined(with: .offset(y: -14))) }
            Progress().padding(.horizontal, 28)
            controls.padding(.top, 14)
            bottom(t).padding(.horizontal, 40).padding(.top, 22).padding(.bottom, 10)
        }
    }
    @State private var steps = (back: 0, on: 0)
    private var controls: some View {
        HStack(spacing: 0) {
            Button { steps.back += 1; player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 30)).symbolEffect(.wiggle.left, value: steps.back) }.buttonStyle(Touch(side: 76)).accessibilityLabel("Предыдущий трек")
            Spacer(minLength: 0)
            Button { player.toggle() } label: {
                ZStack {
                    if player.buffering { ProgressView().controlSize(.large).tint(.white).transition(.opacity) }
                    else { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 46)).contentTransition(.symbolEffect(.replace.downUp)).transition(.opacity) }
                }.animation(.easeOut(duration: 0.2), value: player.buffering)
            }.buttonStyle(Touch(side: 88)).accessibilityLabel(player.playing ? "Пауза" : "Играть").sensoryFeedback(.impact(weight: .medium), trigger: player.playing)
            Spacer(minLength: 0)
            Button { steps.on += 1; player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 30)).symbolEffect(.wiggle.right, value: steps.on) }.buttonStyle(Touch(side: 76)).accessibilityLabel("Следующий трек")
        }.foregroundStyle(.white).padding(.horizontal, 44)
    }
    private func bottom(_ t: Track) -> some View {
        HStack(spacing: 0) {
            paneButton("quote.bubble", "Текст", .lyrics)
            Spacer(minLength: 0)
            Button { store.isSaved(t) ? store.say("Трек уже скачан") : store.download(t) } label: {
                Group {
                    if let p = store.loading[t.id] { ProgressView(value: p).progressViewStyle(.circular).tint(.white) }
                    else { Image(systemName: store.isSaved(t) ? "checkmark.circle.fill" : "arrow.down.circle").contentTransition(.symbolEffect(.replace)) }
                }.font(.system(size: 21)).frame(width: 46, height: 44).contentShape(.rect)
            }.buttonStyle(Press()).foregroundStyle(store.isSaved(t) ? store.accent : Look.soft).accessibilityLabel("Скачать")
            Spacer(minLength: 0)
            RoutePicker().frame(width: 46, height: 44).accessibilityLabel("Наушники и колонки")
            Spacer(minLength: 0)
            paneButton("list.bullet", "Очередь", .queue)
        }
    }
    private func paneButton(_ icon: String, _ title: String, _ target: Pane) -> some View {
        let on = pane == target
        return Button { withAnimation(PlayerView.move) { pane = on ? .cover : target } } label: {
            Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(on ? .black : Look.soft)
                .frame(width: 46, height: 34).background(.white.opacity(on ? 0.9 : 0), in: .capsule).frame(height: 44).contentShape(.rect)
        }.buttonStyle(Press()).accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The large buttons of the player: a soft light comes up under the finger and stays for a moment.
private struct Touch: ButtonStyle {
    var side: CGFloat
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isPressed
        configuration.label.frame(width: side, height: side).background { Circle().fill(.white.opacity(on ? 0.16 : 0)).scaleEffect(on ? 1 : 0.86) }.scaleEffect(on ? 0.86 : 1).contentShape(.circle)
            .animation(.spring(duration: on ? 0.14 : 0.45, bounce: on ? 0 : 0.35), value: on)
    }
}

/// The covers of the queue lie in a row: a swipe or a button slides the next one in. With depth the cover turns a little after the finger.
private struct Art: View {
    let small: Bool, area: CGSize, index: Int, queue: [Track], playing: Bool
    let tap: () -> Void
    private let player = Player.shared
    @State private var drag: CGFloat = 0
    @State private var lean = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let deep = Store.shared.depth && !still && !small
        let large = max(120, min(area.width - 48, area.height - 64)), side = small ? 62 : large
        let x = small ? 28 + 31 : area.width / 2, y = small ? 24 + 31 : 24 + max(large / 2, (area.height - 24) / 2)
        let near = Array(max(0, index - 1)...max(index, min(queue.count - 1, index + 1)))
        ZStack {
            ForEach(near, id: \.self) { i in
                if queue.indices.contains(i) {
                    let here = i == index
                    Cover(url: queue[i].cover, size: 900, corner: small ? 8 : 12).frame(width: side, height: side)
                        .rotation3DEffect(.degrees(deep && here ? lean.width : 0), axis: (0, 1, 0), perspective: 0.5).rotation3DEffect(.degrees(deep && here ? -lean.height : 0), axis: (1, 0, 0), perspective: 0.5)
                        .scaleEffect(small ? 1 : here ? (playing ? 1 : 0.82) : 0.82)
                        .shadow(color: .black.opacity(small ? 0.2 : playing ? 0.38 : 0.18), radius: small ? 6 : playing ? 30 : 14, y: small ? 3 : playing ? 18 : 8)
                        .opacity(small && !here ? 0 : 1)
                        .offset(x: small ? 0 : CGFloat(i - index) * area.width + drag)
                        .zIndex(here ? 1 : 0)
                }
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.1), value: index).animation(.spring(duration: 0.55, bounce: 0.28), value: playing)
        .frame(width: side, height: side).contentShape(.rect)
        .onTapGesture(perform: tap)
        .gesture(DragGesture(minimumDistance: 14)
            .onChanged { v in
                if abs(v.translation.width) > abs(v.translation.height) || drag != 0 { drag = v.translation.width }
                if deep { lean = CGSize(width: max(-9, min(9, v.translation.width / 16)), height: max(-7, min(7, v.translation.height / 20))) }
            }
            .onEnded { v in
                let far = v.predictedEndTranslation.width, on = drag != 0 && far < -area.width * 0.42 && index + 1 < queue.count, back = drag != 0 && far > area.width * 0.42 && index > 0
                withAnimation(.spring(duration: 0.5, bounce: 0.12)) {
                    drag = 0; lean = .zero
                    if on { player.next() } else if back { player.back() }
                }
            }, including: small ? .subviews : .all)
        .position(x: x, y: y)
        .accessibilityElement().accessibilityLabel("Обложка")
    }
}

/// The time line: the played part is a wave that runs while the music does and lies flat on pause. It is touched anywhere, there is no knob.
private struct Progress: View {
    private let player = Player.shared
    @State private var drag: Double?
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let long = max(player.duration, 1), held = drag != nil
        VStack(spacing: 2) {
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                TimelineView(.animation(minimumInterval: Economy.shared.frames ? 1 / 30 : nil, paused: !player.playing || player.buffering)) { c in
                    let part = min(1, max(0, (drag ?? player.time) / long)), at = w * part
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.24)).frame(width: max(0, w - at - 7), height: held ? 8 : 5).offset(x: min(w, at + 7))
                        Ripple(at: at, phase: c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000) * 4.6, swell: 3.4,
                               life: player.playing && !player.buffering && !held && !still ? 1 : 0)
                            .stroke(.white, style: StrokeStyle(lineWidth: held ? 8 : 5, lineCap: .round, lineJoin: .round))
                            .animation(.smooth(duration: 0.45), value: player.playing).animation(.smooth(duration: 0.45), value: player.buffering)
                    }.frame(width: w, height: h)
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag = long * min(1, max(0, $0.location.x / max(1, w))) }.onEnded { _ in if let d = drag { player.seek(d) }; drag = nil })
            }.frame(height: 30)
            HStack { Text(clock(drag ?? player.position)); Spacer(); Text("-" + clock(max(0, player.duration - (drag ?? player.position)))) }.font(.medium(12)).monospacedDigit().foregroundStyle(held ? .white : .white.opacity(0.56))
        }
        .scaleEffect(x: 1, y: held ? 1.04 : 1).animation(.spring(duration: 0.3), value: held)
        .sensoryFeedback(.selection, trigger: held)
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

/// The colours of the cover behind the player: melted and moving, or a calm blur.
private struct Light: View {
    let cover: String
    @State private var tint = Look.surface
    var body: some View {
        ZStack {
            if !cover.isEmpty, Store.shared.silk, !Economy.shared.calm { SilkView(cover: cover, playing: Player.shared.playing) }
            else { LinearGradient(colors: [tint, tint.mix(with: .black, by: 0.55)], startPoint: .top, endPoint: .bottom) }
        }.ignoresSafeArea()
        .task(id: cover) { let c = cover.isEmpty ? Look.surface : await Images.shared.tint(cover); withAnimation(.smooth(duration: 0.7)) { tint = c } }
    }
}

struct QueueView: View {
    private let player = Player.shared
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Далее").font(.bold(20)).tracking(-0.2)
                Spacer()
                mode("shuffle", player.shuffle, "Перемешать") { player.toggleShuffle() }
                mode(player.repeating == .one ? "repeat.1" : "repeat", player.repeating != .off, "Повтор") { player.cycleRepeat() }
            }.padding(.horizontal, 28).padding(.vertical, 8)
            let rest = Array(player.queue.enumerated().dropFirst(player.index + 1))
            if rest.isEmpty { Notice(icon: "list.bullet", title: "Очередь пуста", text: "Добавь треки через меню или включи повтор."); Spacer() }
            else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rest, id: \.offset) { i, t in TrackRow(track: t, remove: { _ in withAnimation(.smooth(duration: 0.3)) { player.remove(i) } }) { withAnimation(.smooth(duration: 0.35)) { player.jump(i) } }.padding(.leading, 8) }
                    }.padding(.vertical, 6)
                }.mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            }
        }
    }
    private func mode(_ icon: String, _ on: Bool, _ name: String, _ run: @escaping () -> Void) -> some View {
        Button { withAnimation(.smooth(duration: 0.3)) { run() } } label: { Image(systemName: icon).font(.system(size: 15, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: 52, height: 34).chip(on) }.buttonStyle(Press()).sensoryFeedback(.selection, trigger: on).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
