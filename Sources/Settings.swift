import AVKit
import SwiftUI

/// One place for the person and everything that can be set: who you are, how it sounds, how it looks, what is stored.
struct SettingsView: View {
    @Bindable private var store = Store.shared
    private let player = Player.shared
    private let sound = Sound.shared
    @State private var privacy: JSON?
    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                person
                if let new = store.release { NewVersion(release: new) }
                Pane(inset: 58) {
                    link(.sound, "Звук", "headphones", sound.now.enabled ? Sound.presets.first { $0.id == sound.now.preset }?.name ?? "Свой" : "")
                    link(.looks, "Оформление", "paintpalette")
                    link(.storage, "Загрузки и память", "arrow.down.circle")
                }
                Pane(inset: 58) {
                    Menu {
                        ForEach([5, 15, 30, 45, 60, 90], id: \.self) { m in Button("\(m) минут") { player.sleep(minutes: m) } }
                        if player.sleepAt != nil { Button("Выключить", role: .destructive) { player.sleep(minutes: 0) } }
                    } label: { row("Таймер сна", "moon.zzz", player.sleepAt.map { "до " + $0.formatted(date: .omitted, time: .shortened) } ?? "") }
                    if store.user != nil { link(.importing, "Перенести музыку", "square.and.arrow.down") }
                    link(.youtube, "YouTube", "play.rectangle", YouTube.shared.on ? (YouTube.shared.name.isEmpty ? "Подключён" : YouTube.shared.name) : "Для треков 18+")
                    if store.isOwner { link(.owner, "Разметка по словам", "text.word.spacing") }
                }
                if store.user != nil, let privacy {
                    Pane("Приватность", inset: 58) {
                        flag("Меня можно найти по нику", "magnifyingglass", "discoverable", privacy)
                        flag("Друзья видят, что играет", "waveform", "shareNowPlaying", privacy)
                        flag("Друзья видят статистику", "chart.bar", "shareStats", privacy)
                    }.transition(.opacity)
                }
                if store.user != nil, let privacy { PasswordRow(has: privacy["hasPassword"].bool) }
                VStack(spacing: 4) {
                    if store.user != nil { Button { store.logout() } label: { Text("Выйти из аккаунта").font(.medium(16)).foregroundStyle(Color(hex: 0xFF6961)).padding(10).contentShape(.rect) } }
                    ShareLink(item: "MEF \(API.version), поиск \(Engine.shared.build), iOS \(UIDevice.current.systemVersion)\n" + Log.text) { Text("Сообщить об ошибке").font(.body(15)).foregroundStyle(Look.soft).padding(10).contentShape(.rect) }
                    Text("MEF Music \(API.version)").font(.body(13)).foregroundStyle(Look.dim)
                }
            }.padding(.horizontal, Look.side).padding(.top, 8).padding(.bottom, 32).animation(.smooth, value: privacy != nil)
        }
        .switches().font(.body(16)).foregroundStyle(Look.text).buttonStyle(RowTouch()).navigationTitle("Профиль и настройки").navigationBarTitleDisplayMode(.inline)
        .task { await YouTube.shared.look() }
        .task(id: store.user?.id) { if store.user != nil { privacy = try? await API.shared.get("me/settings") } else { privacy = nil } }
    }
    @ViewBuilder private var person: some View {
        if let u = store.user {
            NavigationLink(value: Page.profile("me")) {
                VStack(spacing: 0) {
                    Avatar(url: u.avatar, name: u.name, side: 104, hat: true).padding(.bottom, 14)
                    Text(u.name).font(.bold(26)).tracking(-0.7).lineLimit(1)
                    HStack(spacing: 5) { Text("@" + u.username); Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)) }.font(.body(15)).foregroundStyle(Look.dim).padding(.top, 2)
                }.frame(maxWidth: .infinity).padding(.top, store.winter ? 34 : 12).contentShape(.rect)
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) { Text("Войди в MEF").font(.bold(23)).tracking(-0.4); Text("Лайки, плейлисты и друзья будут на всех твоих устройствах.").font(.body(15)).foregroundStyle(Look.dim) }
                PlayButton(title: "Войти", icon: "person.fill", wide: true) { store.showAuth = true }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16).pane()
        }
    }
    private func link(_ page: Page, _ title: String, _ icon: String, _ note: String = "") -> some View {
        NavigationLink(value: page) { HStack(spacing: 8) { row(title, icon, note); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim) } }
    }
    private func row(_ title: String, _ icon: String, _ note: String = "") -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(store.accent).frame(width: 28)
            Text(title).foregroundStyle(Look.text).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 0)
            if !note.isEmpty { Text(note).font(.body(15)).foregroundStyle(Look.dim).lineLimit(1) }
        }.contentShape(.rect)
    }
    private func flag(_ title: String, _ icon: String, _ key: String, _ from: JSON) -> some View {
        Toggle(isOn: Binding(get: { from[key].bool }, set: { on in
            store.attempt { privacy = try await API.shared.call("PATCH", "me", body: [key: on])["settings"] }
        })) { row(title, icon) }
    }
}

/// Set or change the password of the account.
private struct PasswordRow: View {
    let has: Bool
    @State private var open = false
    @State private var old = ""
    @State private var new = ""
    private let store = Store.shared
    var body: some View {
        Pane(inset: 58) {
            Button { withAnimation(.smooth(duration: 0.3)) { open.toggle() } } label: {
                HStack(spacing: 14) {
                    Image(systemName: "key").font(.system(size: 18)).foregroundStyle(store.accent).frame(width: 28)
                    Text(has ? "Сменить пароль" : "Задать пароль").foregroundStyle(Look.text)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim).rotationEffect(.degrees(open ? 180 : 0))
                }.contentShape(.rect)
            }
            if open {
                if has { SecureField("Текущий пароль", text: $old).textContentType(.password) }
                SecureField("Новый пароль, от 8 символов", text: $new).textContentType(.newPassword)
                Button {
                    store.attempt {
                        try await API.shared.post("me/password", ["current": old, "password": new])
                        old = ""; new = ""; store.say("Пароль сохранён")
                        withAnimation(.smooth(duration: 0.3)) { open = false }
                    }
                } label: { Text("Сохранить").font(.semi(16)).frame(maxWidth: .infinity).contentShape(.rect) }.disabled(new.count < 8 || (has && old.isEmpty))
            }
        }
    }
}

/// a row in a pane lights up under the finger
struct RowTouch: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// A newer app is out. iOS lets only AltStore or a computer install it.
struct NewVersion: View {
    let release: EngineUpdate.Release
    @Environment(\.openURL) private var open
    var body: some View {
        let store = URL(string: "altstore://")!, has = UIApplication.shared.canOpenURL(store)
        HStack(spacing: 14) {
            Image(systemName: "arrow.down.app").font(.system(size: 28)).foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 3) {
                Text("Вышла версия \(release.version)").font(.semi(16))
                Text(release.notes).font(.body(13)).foregroundStyle(Look.soft).lineLimit(3)
                if !has { Text("Поставь её с компьютера.").font(.body(13)).foregroundStyle(Look.dim) }
            }
            Spacer(minLength: 0)
            if has { Button("Открыть") { open(store) }.font(.semi(14)).soft() }
            else if let link = release.link { ShareLink(item: link) { Image(systemName: "square.and.arrow.up") }.soft().accessibilityLabel("Отправить ссылку на файл") }
        }.foregroundStyle(Look.text).padding(16).pane()
    }
}

/// Everything about the look on one page, with the wave alive on top of it.
struct LooksView: View {
    @Bindable private var store = Store.shared
    @State private var icon = UIApplication.shared.alternateIconName
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(spacing: 14) {
                    FieldView(mode: store.shownVisual, playing: true, snow: store.winter).frame(height: 330).padding(.horizontal, -Look.side)
                    along([2, 1, 3, 4, 0, 5], at: store.shownVisual) { i in
                        Button { store.visual = i } label: { Text(i == 5 ? "Ель" : Look.visuals[i]).font(.medium(15)).padding(.horizontal, 17).frame(height: 38).chip(store.shownVisual == i) }
                            .buttonStyle(Press()).accessibilityAddTraits(store.shownVisual == i ? .isSelected : [])
                    }
                    Pane {
                        if store.shownVisual == 2 { Toggle("Океан на всю главную", isOn: $store.sceneOn) }
                        Toggle("Снег и новогодние шапки", isOn: $store.winterOn)
                    }.animation(.smooth(duration: 0.3), value: store.shownVisual)
                }
                part("Цвет") {
                    along(Look.accents.map(\.1), at: nil) { hex in
                        Button { store.setAccent(hex) } label: {
                            Circle().fill(Color(hex: hex)).frame(width: 46, height: 46).overlay { if store.accent == Color(hex: hex) { Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.black) } }
                        }.buttonStyle(Press()).accessibilityLabel(Look.accents.first { $0.1 == hex }?.0 ?? "")
                    }
                    ColorPicker("Свой оттенок", selection: Binding(get: { store.accent }, set: { store.setAccent($0.hex) }), supportsOpacity: false)
                }
                part("Иконка на экране «Домой»") {
                    along(AppIcon.all(solid: false) + AppIcon.festive + AppIcon.all(solid: true), at: nil) { i in
                        Button {
                            UIApplication.shared.setAlternateIconName(i.id) { error in
                                Task { @MainActor in if let error { store.say("Не получилось сменить иконку"); Log.add("icon: \(error.localizedDescription)") } else { icon = i.id } }
                            }
                        } label: { BrandMark(icon: i).frame(width: 62, height: 62).clipShape(.rect(cornerRadius: 14)).padding(4).overlay { if icon == i.id { RoundedRectangle(cornerRadius: 18).stroke(.white, lineWidth: 2.5) } } }.buttonStyle(Press()).accessibilityLabel(i.name)
                    }
                }
                part("Плеер") {
                    Pane {
                        Toggle("Живой фон в плеере", isOn: $store.silk)
                        Toggle("Обложка движется вместе с песней", isOn: $store.depth)
                    }
                }
                part("Стекло") {
                    Picker("Стекло", selection: $store.glassSet) { Text("Нет").tag(0); Text("Кнопки").tag(1); Text("Кнопки и окна").tag(2) }.pickerStyle(.segmented)
                }
            }.padding(.horizontal, Look.side).padding(.bottom, 32)
        }
        .switches().font(.body(16)).foregroundStyle(Look.text).sensoryFeedback(.selection, trigger: store.visual).navigationTitle("Оформление").navigationBarTitleDisplayMode(.inline)
    }
    private func part<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { Text(title).font(.bold(20)).tracking(-0.2).accessibilityAddTraits(.isHeader); content() }
    }
    /// a row that goes on past the edge of the screen
    private func along<Item: Hashable, Cell: View>(_ items: [Item], at: Item?, @ViewBuilder _ cell: @escaping (Item) -> Cell) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { ForEach(items, id: \.self) { cell($0).id($0) } }.padding(.horizontal, Look.side) }
                .onAppear { if let at { reader.scrollTo(at, anchor: .center) } }
                .onChange(of: at) { if let at { withAnimation(.smooth(duration: 0.35)) { reader.scrollTo(at, anchor: .center) } } }
        }.padding(.horizontal, -Look.side)
    }
}

/// The system's own list of headphones and speakers.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.activeTintColor = UIColor(Store.shared.accent); v.tintColor = UIColor.white.withAlphaComponent(0.72)
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}

struct SoundView: View {
    @Bindable private var sound = Sound.shared
    private let store = Store.shared
    @State private var output = SoundView.current
    private static var current: String {
        let o = AVAudioSession.sharedInstance().currentRoute.outputs.first
        return o == nil || o?.portType == .builtInSpeaker ? "Динамик телефона" : o!.portName
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    Image(systemName: output == "Динамик телефона" ? "speaker.wave.2.fill" : "headphones").font(.system(size: 24)).foregroundStyle(.white).frame(width: 32)
                    VStack(alignment: .leading, spacing: 2) { Text("Сейчас играет на").font(.body(13)).foregroundStyle(Look.dim); Text(output).font(.semi(17)) }
                    Spacer()
                    RoutePicker().frame(width: 44, height: 44).accessibilityLabel("Выбрать наушники или колонку")
                }.padding(.horizontal, 16).padding(.vertical, 10).pane()
                Toggle(isOn: $sound.now.enabled) { VStack(alignment: .leading, spacing: 2) { Text("Обработка звука").font(.semi(17)); Text("Эквалайзер, бас и усиление").font(.body(14)).foregroundStyle(Look.dim) } }
                VStack(alignment: .leading, spacing: 22) {
                    slider("Громкость", "\(Int((sound.now.boost * 100).rounded())) %", $sound.now.boost, 1...2, loud: sound.now.boost > 1.5)
                    if sound.now.boost > 1.5 { Text("Выше 150 % громкие места могут искажаться.").font(.body(13)).foregroundStyle(Color(hex: 0xFFB199)) }
                    slider("Бас", "+\(Int(sound.now.bass.rounded())) дБ", $sound.now.bass, 0...Sound.maxDb)
                    Text("Эквалайзер").font(.semi(17))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Sound.presets, id: \.id) { p in
                                let on = sound.now.preset == p.id
                                Button { withAnimation(.spring(duration: 0.4)) { sound.now.bands = p.bands; sound.now.preset = p.id } } label: {
                                    Text(p.name).font(.medium(14.5)).padding(.horizontal, 15).frame(height: 36).chip(on)
                                }.buttonStyle(Press())
                            }
                        }
                    }.scrollClipDisabled()
                    Equalizer(bands: sound.now.bands) { i, db in sound.now.bands[i] = db; sound.now.preset = "custom" }
                }.animation(.smooth, value: sound.now.enabled).opacity(sound.now.enabled ? 1 : 0.4).disabled(!sound.now.enabled)
            }.padding(.horizontal, Look.side).padding(.vertical, 12)
        }
        .switches().foregroundStyle(Look.text).navigationTitle("Звук").navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in output = SoundView.current }
    }
    private func slider(_ title: String, _ value: String, _ v: Binding<Double>, _ range: ClosedRange<Double>, loud: Bool = false) -> some View {
        VStack(spacing: 6) {
            HStack { Text(title).font(.semi(17)); Spacer(); Text(value).font(.semi(17)).monospacedDigit().foregroundStyle(loud ? Color(hex: 0xFF8A65) : Look.dim) }
            Slider(value: v, in: range) { Text(title) }.tint(loud ? Color(hex: 0xFF8A65) : store.accent)
        }
    }
}

/// Ten bands to drag up and down, with the curve of the sound through them.
struct Equalizer: View {
    let bands: [Double]
    let change: (Int, Double) -> Void
    private let labels = ["31", "62", "125", "250", "500", "1к", "2к", "4к", "8к", "16к"]
    private struct Curve: Shape {
        var points: AnimatableBands
        var animatableData: AnimatableBands { get { points } set { points = newValue } }
        func path(in r: CGRect) -> Path {
            var p = Path()
            let at = points.v.enumerated().map { CGPoint(x: r.width / 10 * (CGFloat($0.offset) + 0.5), y: r.midY - CGFloat($0.element / Sound.maxDb) * (r.height / 2 - 12)) }
            p.move(to: CGPoint(x: 0, y: at[0].y)); p.addLine(to: at[0])
            for (a, b) in zip(at, at.dropFirst()) { let x = (a.x + b.x) / 2; p.addCurve(to: b, control1: CGPoint(x: x, y: a.y), control2: CGPoint(x: x, y: b.y)) }
            p.addLine(to: CGPoint(x: r.width, y: at[9].y))
            return p
        }
    }
    struct AnimatableBands: VectorArithmetic {
        var v = [Double](repeating: 0, count: 10)
        static var zero: AnimatableBands { AnimatableBands() }
        static func + (a: Self, b: Self) -> Self { Self(v: zip(a.v, b.v).map(+)) }
        static func - (a: Self, b: Self) -> Self { Self(v: zip(a.v, b.v).map(-)) }
        mutating func scale(by k: Double) { v = v.map { $0 * k } }
        var magnitudeSquared: Double { v.reduce(0) { $0 + $1 * $1 } }
    }
    var body: some View {
        let accent = Store.shared.accent
        VStack(spacing: 8) {
            GeometryReader { g in
                ZStack {
                    Path { p in p.move(to: CGPoint(x: 0, y: g.size.height / 2)); p.addLine(to: CGPoint(x: g.size.width, y: g.size.height / 2)) }.stroke(.white.opacity(0.12))
                    Curve(points: AnimatableBands(v: bands)).stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    ForEach(0..<10, id: \.self) { i in
                        Circle().fill(.white).frame(width: 14, height: 14)
                            .position(x: g.size.width / 10 * (CGFloat(i) + 0.5), y: g.size.height / 2 - CGFloat(bands[i] / Sound.maxDb) * (g.size.height / 2 - 12))
                    }
                }
                .frame(width: g.size.width, height: g.size.height).pane().contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 4).onChanged { d in
                    // the band under the finger where the drag began: a shaky hand does not touch its neighbours
                    let i = min(9, max(0, Int(d.startLocation.x / g.size.width * 10)))
                    let db = (g.size.height / 2 - d.location.y) / (g.size.height / 2 - 12) * Sound.maxDb
                    change(i, (min(Sound.maxDb, max(-Sound.maxDb, db)) * 2).rounded() / 2)
                })
            }.frame(height: 200)
            HStack(spacing: 0) { ForEach(labels, id: \.self) { Text($0).font(.body(11)).foregroundStyle(Look.dim).frame(maxWidth: .infinity) } }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Эквалайзер, 10 полос")
        .sensoryFeedback(.selection, trigger: bands)
    }
}

struct StorageView: View {
    @Bindable private var store = Store.shared
    @Bindable private var eco = Economy.shared
    @State private var used = (music: 0, cache: 0, free: 0, total: 1)
    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                VStack(spacing: 12) {
                    GeometryReader { g in
                        HStack(spacing: 2) {
                            Rectangle().fill(store.accent).frame(width: max(4, g.size.width * CGFloat(used.music) / CGFloat(used.total)))
                            Rectangle().fill(store.accent.opacity(0.5)).frame(width: max(4, g.size.width * CGFloat(used.cache) / CGFloat(used.total)))
                            Rectangle().fill(.white.opacity(0.3)).frame(width: max(0, g.size.width * CGFloat(used.total - used.free - used.music - used.cache) / CGFloat(used.total)))
                            Spacer(minLength: 0)
                        }
                    }.frame(height: 14).background(.white.opacity(0.1)).clipShape(.capsule).padding(.bottom, 4)
                    size("Загрузки", used.music, store.accent); size("Кэш", used.cache, store.accent.opacity(0.5)); size("Свободно", used.free, .white.opacity(0.15))
                }.padding(16).pane()
                Pane("Загрузки", note: "Любимые скачиваются сами, пока приложение открыто или играет музыка.") {
                    Toggle("Скачивать любимые", isOn: $store.autoLiked)
                    if store.autoLiked { Toggle("Только по Wi-Fi", isOn: $store.wifiOnly) }
                    choice("Готовить заранее", Binding(get: { eco.set.wifi }, set: { eco.set.wifi = $0; eco.set.mobile = $0 })) { ForEach(Economy.Preload.allCases, id: \.self) { Text($0.name).tag($0) } }
                }
                Pane("Кэш", note: "Прослушанное открывается сразу. Старое удаляется само.") {
                    choice("Размер", $store.cacheLimit) { Text("500 МБ").tag(500); Text("1 ГБ").tag(1000); Text("2 ГБ").tag(2000); Text("4 ГБ").tag(4000) }
                    Button { store.clearCache(); measure() } label: { Text("Очистить").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(RowTouch())
                }
                Pane("Батарея", note: eco.active ? eco.reason + ". Меньше движения и стекла, качество музыки то же." : "Меньше движения и стекла. «Авто» включается при низком заряде и нагреве.") {
                    choice("Беречь заряд", $eco.set.mode) { Text("Выкл").tag(Economy.Mode.off); Text("Авто").tag(Economy.Mode.auto); Text("Всегда").tag(Economy.Mode.always) }
                }
            }.padding(.horizontal, Look.side).padding(.top, 8).padding(.bottom, 32).animation(.smooth(duration: 0.3), value: store.autoLiked)
        }
        .switches().font(.body(16)).foregroundStyle(Look.text).navigationTitle("Загрузки и память").navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: measure)
        .onChange(of: store.cacheLimit) { Player.shared.trimCache(); Images.shared.limit(store.cacheLimit) }
        .onChange(of: store.downloads.count, measure)
    }
    private func choice<Value: Hashable, Options: View>(_ title: String, _ value: Binding<Value>, @ViewBuilder _ options: () -> Options) -> some View {
        HStack { Text(title); Spacer(); Picker(title, selection: value, content: options).labelsHidden().fixedSize().tint(Look.dim) }
    }
    private func size(_ name: String, _ bytes: Int, _ color: Color) -> some View {
        HStack(spacing: 10) { Circle().fill(color).frame(width: 10, height: 10); Text(name); Spacer(); Text(sizeText(bytes)).foregroundStyle(Look.dim).monospacedDigit() }
    }
    private func measure() {
        Task {
            let covers = Images.shared.disk
            used = await Task.detached {
                let v = try? URL.homeDirectory.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
                return (Store.size(Store.music), Store.size(Player.cache) + covers + Recall.size, Int(v?.volumeAvailableCapacityForImportantUsage ?? 0), max(1, v?.volumeTotalCapacity ?? 1))
            }.value
        }
    }
}

/// The owner's page: how far the word by word lyrics are.
struct OwnerView: View {
    @State private var group = "active"
    @State private var data: JSON?
    @State private var limit = 50
    private let store = Store.shared
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let data {
                    let total = max(1, data["total"].int), done = data["done"].int
                    Text("Готово \(done) из \(data["total"].int), \(done * 100 / total) %").font(.semi(16)).foregroundStyle(Crown.gold)
                    ProgressView(value: Double(done), total: Double(total)).tint(Crown.gold)
                }
                Picker("Группа", selection: $group) { Text("Очередь").tag("active"); Text("Готово").tag("done"); Text("Сбои").tag("retry") }.pickerStyle(.segmented)
            }.padding(20)
            if let data {
                let rows = data["items"].list, tracks = rows.compactMap { Track($0) }
                if tracks.isEmpty { Notice(icon: "checkmark.circle", title: "Здесь пусто", text: "Треков в этой группе нет.") }
                LazyVStack(spacing: 0) {
                    ForEach(Array(tracks.enumerated()), id: \.offset) { i, t in
                        HStack(spacing: 0) {
                            TrackRow(track: t) { Player.shared.play(tracks, at: i) }
                            Text(status(rows[i])).font(.body(12)).foregroundStyle(Crown.gold).padding(.trailing, 16)
                        }
                    }
                }
            } else { ProgressView().frame(height: 200) }
        }
        .navigationTitle("Разметка по словам").navigationBarTitleDisplayMode(.inline)
        .task(id: group) {
            data = nil
            while !Task.isCancelled {
                do { data = try await API.shared.get("me/alignments", ["group": group, "offset": "0"]) } catch is CancellationError { return } catch { store.say(error.localizedDescription) }
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }
    private func status(_ o: JSON) -> String {
        switch o["status"].str {
        case "working": o["estimatedPercent"].exists ? "\(o["estimatedPercent"].int) %" : "Обработка"
        case "done": "Готово"
        case "waiting_audio": "Ждёт аудио"
        case "queued": "В очереди"
        default: "Ошибка"
        }
    }
}
