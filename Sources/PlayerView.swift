import SwiftUI

struct MiniPlayer: View {
    private let player = Player.shared
    @State private var skips = 0
    var body: some View {
        HStack(spacing: 11) {
            if let t = player.track {
                Cover(url: t.cover, corner: 8).frame(width: 34).id(t.id).transition(.blurReplace)
                VStack(alignment: .leading, spacing: 0) { Text(t.title).font(.semi(14)).foregroundStyle(Look.text); Text(t.artist).font(.body(12)).foregroundStyle(Look.soft) }.lineLimit(1).id(t.id).transition(.push(from: .trailing).combined(with: .opacity))
            } else {
                Image(systemName: "waveform").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34).background(.white.opacity(0.16), in: .rect(cornerRadius: 8))
                Text(tr("Включить мою волну")).font(.semi(14)).foregroundStyle(Look.text)
            }
            Spacer(minLength: 4)
            if player.buffering { ProgressView().frame(width: 36) }
            else { Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 20)).frame(width: 36, height: 40).contentShape(.rect).contentTransition(.symbolEffect(.replace)) }.accessibilityLabel(player.playing ? tr("Пауза") : tr("Играть")) }
            if player.track != nil { Button { skips += 1; player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 17)).symbolEffect(.wiggle.right, value: skips).frame(width: 34, height: 40).contentShape(.rect) }.accessibilityLabel(tr("Следующий трек")) }
        }
        .animation(.smooth(duration: 0.35), value: player.track?.id)
        .foregroundStyle(Look.text).padding(.horizontal, 14).contentShape(.rect)
        .onTapGesture { player.track == nil ? player.playWave() : (Router.shared.player = true) }
    }
}

/// The cover fills the top of the screen from edge to edge and goes on below in its own colours. While you read the words or
/// look at the queue it flies into the corner and back.
struct PlayerView: View {
    @AppStorage("squareArt") private var squareArt = false
    /// the clock above and the line below: the player fills the screen and keeps its words out of them
    let top: CGFloat, bottom: CGFloat
    enum Pane { case cover, lyrics, queue }
    private let player = Player.shared
    private let store = Store.shared
    @State private var pane = Pane.cover
    @State private var room = false
    @State private var sound = false
    @State private var tempoOpen = false
    @AppStorage("tempo") private var tempo = 100
    /// only the words are on the screen
    @State private var quiet = false
    @State private var touched = 0
    @State private var below: CGFloat = 300
    private let router = Router.shared
    private struct Quiet: Hashable { var pane: Pane, touched: Int, playing: Bool, open: Bool }
    private func wake() { touched += 1; if quiet { withAnimation(.smooth(duration: 0.4)) { quiet = false } } }
    private static let move = Animation.spring(duration: 0.5, bounce: 0.08)
    private static let mini: CGFloat = 58, headroom: CGFloat = 74
    var body: some View {
        if let t = player.track {
            GeometryReader { g in
                let small = pane != .cover, w = g.size.width, h = g.size.height, clock = top, tall = w * Melted.tall
                ZStack(alignment: .top) {
                    // both are the same cover: the large one leaves for the corner while the small one arrives there
                    let k = PlayerView.mini / w, x = 24 + PlayerView.mini / 2 - w / 2, y = clock + 20 + PlayerView.mini / 2 - tall / 2
                    Group {
                        if squareArt {
                            Cover(url: t.cover, size: 800, corner: 20).frame(width: w * 0.84, height: w * 0.84)
                        } else {
                            Deck(queue: player.queue, index: player.index, deep: store.depth && !Economy.shared.calm, awake: router.player)
                        }
                    }
                        .frame(width: w, height: tall)
                        .scaleEffect(small ? k : 1).offset(x: small ? x : 0, y: small ? y : 0)
                        .opacity(small ? 0 : 1).allowsHitTesting(!small)
                    Cover(url: t.cover, size: 400, corner: 9).frame(width: PlayerView.mini, height: PlayerView.mini).id(t.id).transition(.opacity)
                        .scaleEffect(small ? 1 : 1 / k * 0.7).offset(x: small ? x : 0, y: small ? clock + 20 : clock + tall * 0.3)
                        .opacity(small ? 1 : 0).allowsHitTesting(small)
                        .onTapGesture { withAnimation(PlayerView.move) { pane = .cover } }
                    Group {
                        switch pane {
                        case .cover: Color.clear
                        case .lyrics: LyricsView(track: t, touch: wake, bare: quiet).id(t.id).padding(.bottom, quiet ? 0 : below).transition(.opacity.combined(with: .offset(y: 30)))
                        case .queue: QueueView().padding(.bottom, below).transition(.opacity.combined(with: .offset(y: 30)))
                        }
                    }.padding(.top, clock + 20 + PlayerView.headroom).frame(width: w, height: h, alignment: .top)
                    if small { head(t).padding(.leading, 24 + PlayerView.mini + 12).padding(.trailing, 24).frame(height: PlayerView.mini).padding(.top, clock + 20).transition(.opacity.combined(with: .offset(y: 16))) }
                    Capsule().fill(.white.opacity(0.5)).frame(width: 37, height: 5).padding(.top, clock + 5).accessibilityHidden(true)
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        if !quiet { panel(t).padding(.bottom, max(8, bottom - 6)).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { below = $0 }.transition(.opacity.combined(with: .offset(y: 44))) }
                    }.frame(width: w, height: h)
                }
            }
            .contentShape(.rect).gesture(PullDown(zone: pane == .cover ? .infinity : top + 20 + PlayerView.headroom))
            // three seconds of reading: everything but the words leaves, a touch brings it back
            .task(id: Quiet(pane: pane, touched: touched, playing: player.playing, open: room || sound || tempoOpen || store.asked != nil || !router.player)) {
                guard router.player, pane == .lyrics, player.playing, !room, !sound, !tempoOpen, store.asked == nil, !UIAccessibility.isVoiceOverRunning else { if quiet { wake() }; return }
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
            .accessibilityAction(.escape) { router.player = false }
            .sheet(isPresented: $room) { RoomView().presentationDetents([.medium, .tall]).sheetBack() }
            .sheet(isPresented: $tempoOpen) {
                ScrollView { TempoSheet(tempo:$tempo).padding(.vertical,24) }.presentationDetents([.height(478),.large]).presentationDragIndicator(.visible).sheetBack()
            }
            .sheet(isPresented: $sound) { NavigationStack { SoundView().containerBackground(.clear, for: .navigation).toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Готово")) { sound = false } } } }.presentationDetents([.tall]).sheetBack() }
            .trackSheet(inPlayer: true, extra: [
                TrackAct(name: tr("Звук и эквалайзер"), icon: "slider.vertical.3") { sound = true },
                TrackAct(name: Rooms.shared.room == nil ? tr("Слушать вместе") : tr("Комната"), icon: "person.2") { room = true },
            ])
        } else { Color.clear.onAppear { router.player = false } }
    }

    /// the name of the song, with its heart and its menu: under the large cover or beside the small one
    private func head(_ t: Track) -> some View {
        let small = pane != .cover, liked = store.likedIds.contains(t.id)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Button { Router.shared.album(of: t) } label: { Text(t.title).font(small ? .semi(16) : .bold(24)).tracking(small ? -0.1 : -0.5).lineLimit(1) }.buttonStyle(Press())
                Button { Router.shared.artist(of: t) } label: { Text(t.artist).font(.body(small ? 15 : 19)).tracking(-0.2).foregroundStyle(.white.opacity(0.78)).lineLimit(1) }.buttonStyle(Press())
            }.id(t.id).transition(.blurReplace)
            Spacer(minLength: 4)
            if !t.isLocal {
                if store.user != nil {
                    Button { store.dislike(t) } label: {
                        Image(systemName: "hand.thumbsdown").font(.system(size: 16, weight: .medium))
                            .frame(width: 36, height: 36).contentShape(.circle).floating(.circle)
                    }.buttonStyle(Press(0.86)).accessibilityLabel(tr("Не понравился"))
                }
                Button { store.toggleLike(t) } label: {
                    Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 17, weight: .semibold)).foregroundStyle(liked ? store.accent : .white)
                        .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce.up, value: liked).frame(width: 36, height: 36).contentShape(.circle).floating(.circle)
                }.buttonStyle(Press(0.86)).accessibilityLabel(tr("Мне нравится")).sensoryFeedback(.impact(weight: .light), trigger: liked)
            }
            Button { store.asked = Asked(track: t) } label: { Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 36).contentShape(.circle).floating(.circle) }
                .buttonStyle(Press(0.86)).accessibilityLabel(tr("Действия с треком"))
        }.animation(.smooth(duration: 0.35), value: t.id)
    }
    private func panel(_ t: Track) -> some View {
        VStack(spacing: 0) {
            if let r = Rooms.shared.room { Button { room = true } label: { Label("\(r.status), \(r.count)", systemImage: "person.2.fill").font(.semi(13)).foregroundStyle(store.accent).contentTransition(.opacity) }.buttonStyle(Press()).padding(.bottom, 10) }
            if pane == .cover { head(t).padding(.bottom, 20).transition(.opacity.combined(with: .offset(y: -16))) }
            TimeLine(track: t, small: pane != .cover)
            Controls().padding(.top, 10)
            bottom(t).padding(.top, 16)
        }.padding(.horizontal, 26)
    }
    private func bottom(_ t: Track) -> some View {
        HStack(spacing: 0) {
            paneButton("quote.bubble", tr("Текст"), .lyrics)
            Spacer(minLength: 0)
            let sign = Group {
                if let p = Mark.of(t.id).part { ProgressView(value: p).progressViewStyle(.circular).tint(.white) }
                else { Image(systemName: store.isSaved(t) ? "checkmark.circle.fill" : "arrow.down.circle").contentTransition(.symbolEffect(.replace)) }
            }.font(.system(size: 21)).frame(width: 46, height: 44).contentShape(.rect)
            Group {
                // the owner is asked which of the two is meant
                if store.isOwner {
                    Menu {
                        if store.isSaved(t) { Button(tr("Уже в приложении"), systemImage: "checkmark") {}.disabled(true) }
                        else { Button(tr("Слушать без интернета"), systemImage: "arrow.down.circle") { store.download(t) } }
                        Button(tr("Сохранить файлом"), systemImage: "square.and.arrow.up") { store.handOut(t) }
                    } label: { sign }
                } else { Button { store.isSaved(t) ? store.say(tr("Трек уже скачан")) : store.download(t) } label: { sign } }
            }.buttonStyle(Press(0.88)).foregroundStyle(store.isSaved(t) ? store.accent : Look.soft).accessibilityLabel(tr("Скачать"))
            Spacer(minLength: 0)
            Button { tempoOpen = true } label: {
                Text(tempoLabel(Rooms.shared.room == nil ? tempo : 100))
                    .font(.semi(14)).monospacedDigit().foregroundStyle(store.accent)
                    .frame(width:56,height:32).background(.white.opacity(0.12),in:Capsule()).frame(height:44)
            }.buttonStyle(Press(0.9)).accessibilityLabel(tr("Скорость")).accessibilityValue(tempoLabel(tempo))
            Spacer(minLength: 0)
            RoutePicker().frame(width: 46, height: 44).accessibilityLabel(tr("Наушники и колонки"))
            Spacer(minLength: 0)
            paneButton("list.bullet", tr("Очередь"), .queue)
        }
    }
    private func paneButton(_ icon: String, _ title: String, _ target: Pane) -> some View {
        let on = pane == target
        return Button { withAnimation(PlayerView.move) { pane = on ? .cover : target } } label: {
            Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(on ? .black : Look.soft)
                .frame(width: 46, height: 34).background(.white.opacity(on ? 0.92 : 0), in: .capsule).frame(height: 44).contentShape(.rect)
        }.buttonStyle(Press(0.88)).sensoryFeedback(.selection, trigger: on).accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The time of the song. It changes several times a second: only this is made again for it, not the whole player.
private struct TimeLine: View {
    let track: Track, small: Bool
    private let player = Player.shared
    @AppStorage("classicLine") private var classicLine = false
    @State private var held: Double?
    var body: some View {
        let t = track, long = max(player.duration, 1), at = held ?? player.position
        return VStack(spacing: 5) {
            Group {
                if classicLine {
                    Slider(value: Binding(get: { min(long,max(0,at)) }, set: { held = $0 }), in: 0...long) { editing in
                        if !editing, let to = held { player.seek(to); held = nil }
                    }.tint(.white).disabled(Rooms.shared.guest)
                } else {
                    WaveLine(track: t, duration: player.duration, awake: Router.shared.player) { held = $0 }
                }
            }.frame(height: small ? 40 : 58)
            HStack { Text(clock(at)); Spacer(); Text("-" + clock(max(0, player.duration - at))) }.font(.medium(12)).monospacedDigit().foregroundStyle(.white.opacity(held == nil ? 0.74 : 1))
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Перемотка")).accessibilityValue(tr("\(clock(player.position)) из \(clock(player.duration))"))
        .accessibilityAdjustableAction { player.seek(min(long, max(0, player.position + ($0 == .increment ? 15 : -15)))) }
    }
}
private struct Controls: View {
    private let player = Player.shared
    @State private var steps = (back: 0, on: 0)
    var body: some View {
        HStack(spacing: 0) {
            Button { steps.back += 1; player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 32)).symbolEffect(.wiggle.left, value: steps.back) }.buttonStyle(Touch(side: 76)).accessibilityLabel(tr("Предыдущий трек"))
            Spacer(minLength: 0)
            Button { player.toggle() } label: {
                ZStack {
                    if player.buffering { ProgressView().controlSize(.large).tint(.white).transition(.opacity) }
                    else { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 48)).contentTransition(.symbolEffect(.replace.downUp)).transition(.opacity) }
                }.animation(.easeOut(duration: 0.2), value: player.buffering)
            }.buttonStyle(Touch(side: 88)).accessibilityLabel(player.playing ? tr("Пауза") : tr("Играть")).sensoryFeedback(.impact(weight: .medium), trigger: player.playing)
            Spacer(minLength: 0)
            Button { steps.on += 1; player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 32)).symbolEffect(.wiggle.right, value: steps.on) }.buttonStyle(Touch(side: 76)).accessibilityLabel(tr("Следующий трек"))
        }.foregroundStyle(.white).padding(.horizontal, 16)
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

/// The colours of the cover behind the player: melted and moving, or standing still.
private struct Light: View {
    let cover: String
    var body: some View {
        ZStack {
            Glow(url: cover)
            if !cover.isEmpty, Store.shared.silk, !Economy.shared.calm { SilkView(cover: cover, playing: Player.shared.playing, awake: Router.shared.player) }
        }.ignoresSafeArea()
    }
}

struct QueueView: View {
    private let player = Player.shared
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                mode("shuffle", player.shuffle, tr("Перемешать")) { player.toggleShuffle() }
                mode(player.repeating == .one ? "repeat.1" : "repeat", player.repeating != .off, tr("Повтор")) { player.cycleRepeat() }
            }.padding(.horizontal, 24).padding(.top, 4)
            Text(tr("Далее")).font(.bold(19)).tracking(-0.3).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 4)
            let rest = Array(player.queue.enumerated().dropFirst(player.index + 1))
            if rest.isEmpty { Notice(icon: "list.bullet", title: tr("Очередь пуста"), text: tr("Добавь треки через меню или включи повтор.")); Spacer() }
            else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rest, id: \.offset) { i, t in TrackRow(track: t, remove: { _ in withAnimation(.smooth(duration: 0.3)) { player.remove(i) } }) { withAnimation(.smooth(duration: 0.35)) { player.jump(i) } }.padding(.leading, 8).padding(.trailing, 8) }
                    }.padding(.vertical, 6)
                }.mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            }
        }
    }
    private func mode(_ icon: String, _ on: Bool, _ name: String, _ run: @escaping () -> Void) -> some View {
        Button { withAnimation(.smooth(duration: 0.3)) { run() } } label: { Image(systemName: icon).font(.system(size: 15, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(maxWidth: .infinity).frame(height: 36).chip(on) }.buttonStyle(Press()).sensoryFeedback(.selection, trigger: on).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private func tempoLabel(_ value: Int) -> String {
    String(format: value % 100 == 0 ? "%.0f×" : value % 10 == 0 ? "%.1f×" : "%.2f×",Double(value)/100)
}
private struct TempoSheet: View {
    @AppStorage("roomMix") private var roomMix = 0
    @AppStorage("linkedTone") private var linkedTone = false
    @Binding var tempo: Int
    private var locked: Bool { Rooms.shared.room != nil }
    private let store = Store.shared
    private func set(_ value:Int) {
        guard !locked else { return }
        tempo = min(150,max(75,value))
        Player.shared.pace(Float(tempo)/100)
    }
    var body: some View {
        VStack(spacing:16) {
            HStack {
                Text(tr("Скорость")).font(.bold(26))
                Spacer()
                Button(tr("Сбросить")) { roomMix = 0; linkedTone = false; set(100) }.font(.semi(16)).foregroundStyle(store.accent).disabled(locked)
            }
            Text(tempoLabel(locked ? 100 : tempo)).font(.hero(52)).monospacedDigit()
                .contentTransition(.numericText()).animation(.smooth(duration:0.14),value:tempo)
            if locked {
                Text(tr("В комнате скорость синхронизируется автоматически")).foregroundStyle(Look.soft)
            } else {
                HStack(spacing:4) {
                    ForEach([80,90,100,115,125,150],id:\.self) { v in
                        Button { set(v) } label: {
                            Text(tempoLabel(v)).font(.semi(14)).lineLimit(1).minimumScaleFactor(0.68)
                                .frame(maxWidth:.infinity,minHeight:44)
                                .foregroundStyle(v == tempo ? Color.black : Color.white)
                                .background(v == tempo ? store.accent : Color.white.opacity(0.07),in:Capsule())
                        }.buttonStyle(Press(0.92))
                    }
                }
                VStack(spacing:6) {
                    Slider(value:Binding(get:{Double(tempo)},set:{set(Int($0.rounded()))}),in:75...150)
                        .tint(store.accent).padding(14).background(.white.opacity(0.085),in:RoundedRectangle(cornerRadius:20))
                    HStack { Text("0.75×"); Spacer(); Text("1.5×") }.font(.body(12)).foregroundStyle(Look.soft)
                }
                VStack(spacing:8) {
                    HStack { Text(tr("Реверберация")); Spacer(); Text("\(roomMix)%").monospacedDigit().foregroundStyle(Look.soft) }
                    Slider(value:Binding(get:{ Double(roomMix) },set:{ roomMix = Int($0.rounded()) }),in:0...100)
                    Toggle(tr("Тон вместе со скоростью"),isOn:$linkedTone)
                }.font(.semi(16)).tint(store.accent)
                .onChange(of:roomMix) { _, value in Processor.space.withLock { $0 = Float(value)/100 } }
                .onChange(of:linkedTone) { _, _ in Player.shared.applyTone() }
            }
        }.padding(.horizontal,20).foregroundStyle(.white)
    }
}
