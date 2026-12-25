import AVKit
import SwiftUI

struct SettingsView: View {
    @Bindable private var store = Store.shared
    private let player = Player.shared
    private let sound = Sound.shared
    @State private var privacy: JSON?
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if let new = store.release { NewVersion(release: new).cascade(0) }
                Pane("Внешний вид") {
                    link(.looks, "Оформление", "paintpalette.fill", "Цвет, стекло, иконка")
                    link(.visual, "Вид «Моей волны»", "eye.fill", Look.visuals[store.shownVisual])
                    Toggle(isOn: $store.sceneOn.animation(.smooth)) { row("3D под музыку", "cube.fill") }
                    Toggle(isOn: $store.winterOn.animation(.smooth)) { row("Зимний режим", "snowflake") }
                }.cascade(0)
                Pane("Музыка") {
                    link(.sound, "Звук и наушники", "headphones", sound.now.enabled ? Sound.presets.first { $0.id == sound.now.preset }?.name ?? "Свой" : "Обычный")
                    link(.storage, "Загрузки и кэш", "arrow.down.circle.fill")
                    Menu {
                        ForEach([5, 15, 30, 45, 60, 90], id: \.self) { m in Button("\(m) минут") { player.sleep(minutes: m) } }
                        if player.sleepAt != nil { Button("Выключить", role: .destructive) { player.sleep(minutes: 0) } }
                    } label: { row("Таймер сна", "moon.zzz.fill", player.sleepAt.map { $0.formatted(date: .omitted, time: .shortened) } ?? "Выключен") }
                    link(.economy, "Экономия", "leaf.fill", Economy.shared.active ? "Работает" : ["off": "Выключена", "auto": "Авто", "always": "Всегда"][Economy.shared.set.mode.rawValue]!)
                    link(.importing, "Перенести музыку", "arrow.left.arrow.right")
                }.cascade(1)
                if store.user != nil, let privacy {
                    Pane("Что видят другие") {
                        flag("Находить меня по нику", "magnifyingglass", "discoverable", privacy)
                        flag("Друзья видят, что играет", "waveform", "shareNowPlaying", privacy)
                        flag("Друзья видят статистику", "chart.bar.fill", "shareStats", privacy)
                    }.transition(.opacity)
                }
                Pane("Аккаунт") {
                    if let u = store.user {
                        row("Вход выполнен", "person.fill", "@" + u.username)
                        Button { store.logout() } label: { row("Выйти", "rectangle.portrait.and.arrow.right", danger: true) }
                    } else { Button { store.showAuth = true } label: { row("Войти", "person.fill") } }
                }.cascade(2)
                Pane("Приложение", note: "Поиск музыки обновляется сам. В отчёте последние действия приложения, без паролей.") {
                    row("Версия", "app.fill", API.version)
                    row("Поиск музыки", "magnifyingglass", "сборка \(Engine.shared.build)")
                    ShareLink(item: "MEF \(API.version), поиск \(Engine.shared.build), iOS \(UIDevice.current.systemVersion)\n" + Log.text) { row("Отправить отчёт об ошибках", "ladybug.fill") }
                }.cascade(3)
            }.padding(.horizontal, 20).padding(.vertical, 12).animation(.smooth, value: privacy != nil)
        }
        .font(.body(16)).foregroundStyle(Look.text).buttonStyle(RowTouch()).navigationTitle("Настройки").navigationBarTitleDisplayMode(.inline)
        .task(id: store.user?.id) { if store.user != nil { privacy = try? await API.shared.get("me/settings") } else { privacy = nil } }
    }
    private func link(_ page: Page, _ title: String, _ icon: String, _ note: String = "") -> some View {
        NavigationLink(value: page) { HStack(spacing: 8) { row(title, icon, note); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim) } }
    }
    private func row(_ title: String, _ icon: String, _ note: String = "", danger: Bool = false) -> some View {
        let color = danger ? Color(hex: 0xFF8A8A) : store.accent
        return HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(color).frame(width: 32, height: 32).background(color.opacity(0.14), in: .rect(cornerRadius: 9))
            Text(title).foregroundStyle(danger ? color : Look.text).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 0)
            if !note.isEmpty { Text(note).font(.body(14)).foregroundStyle(Look.dim).lineLimit(1) }
        }.contentShape(.rect)
    }
    private func flag(_ title: String, _ icon: String, _ key: String, _ from: JSON) -> some View {
        Toggle(isOn: Binding(get: { from[key].bool }, set: { on in
            store.attempt { privacy = try await API.shared.call("PATCH", "me", body: [key: on])["settings"] }
        })) { row(title, icon) }
    }
}

/// a row in a pane lights up under the finger
struct RowTouch: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).scaleEffect(configuration.isPressed ? 0.98 : 1).animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// A newer app is out. iOS lets only AltStore or a computer install it.
struct NewVersion: View {
    let release: EngineUpdate.Release
    @Environment(\.openURL) private var open
    var body: some View {
        let store = URL(string: "altstore://")!, has = UIApplication.shared.canOpenURL(store)
        HStack(spacing: 14) {
            Image(systemName: "arrow.down.app.fill").font(.system(size: 28)).foregroundStyle(Store.shared.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text("Вышла версия \(release.version)").font(.semi(16))
                Text(release.notes).font(.body(13)).foregroundStyle(Look.soft).lineLimit(3)
                if !has { Text("Поставь её с компьютера.").font(.body(13)).foregroundStyle(Look.dim) }
            }
            Spacer(minLength: 0)
            if has { Button("Открыть") { open(store) }.font(.semi(14)).soft() }
            else if let link = release.link { ShareLink(item: link) { Image(systemName: "square.and.arrow.up") }.soft().accessibilityLabel("Отправить ссылку на файл") }
        }.foregroundStyle(Look.text).padding(16).pane(22)
    }
}

struct LooksView: View {
    private let store = Store.shared
    @State private var solid = false
    @State private var icon = UIApplication.shared.alternateIconName
    @State private var hue = 0.0
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Стекло").font(.hero(20))
                HStack(spacing: 10) {
                    ForEach(Array(["Без стекла", "Среднее", "Максимум"].enumerated()), id: \.offset) { i, name in
                        Button { withAnimation(.smooth(duration: 0.4)) { store.glassSet = i } } label: {
                            VStack(spacing: 10) { sample(i); Text(name).font(.semi(13)).foregroundStyle(store.glassSet == i ? store.accent : Look.text) }
                        }.buttonStyle(Press()).accessibilityAddTraits(store.glassSet == i ? .isSelected : [])
                    }
                }.cascade(0).sensoryFeedback(.selection, trigger: store.glassSet)
                Text(["Плотные панели без прозрачности.", "Стеклянные только кнопки.", "Стеклянные панели, списки, окна и кнопки, а за ними свет от обложки."][store.glassSet]).font(.body(14)).foregroundStyle(Look.dim).contentTransition(.opacity)
                Pane("Плеер", note: "Переливы берут цвета обложки. Плеер открывается сразу и при нажатии на Dynamic Island.") {
                    Toggle("Переливы на фоне", isOn: Bindable(store).silk)
                    Toggle("Объёмная 3D-обложка", isOn: Bindable(store).depth)
                    Toggle("Открывать плеер, если играет музыка", isOn: Bindable(store).openPlayer)
                }.font(.body(16)).padding(.top, 8).cascade(1)
                Text("Цвет").font(.hero(20)).padding(.top, 8)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 16) {
                    ForEach(Look.accents, id: \.1) { name, hex in
                        Button { store.setAccent(hex) } label: {
                            Circle().fill(Color(hex: hex)).frame(width: 48, height: 48).overlay { if store.accent == Color(hex: hex) { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Look.onAccent) } }
                        }.buttonStyle(Press()).accessibilityLabel(name)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Свой оттенок").font(.body(14)).foregroundStyle(Look.dim)
                    Capsule().fill(LinearGradient(colors: (0...12).map { shade(Double($0) / 12) }, startPoint: .leading, endPoint: .trailing)).frame(height: 14)
                        .overlay { Slider(value: $hue, in: 0...1) { Text("Свой оттенок") }.tint(.clear) }
                        .onChange(of: hue) { store.setAccent(hex(shade(hue))) }
                }
                HStack { Text("Иконка").font(.hero(20)); Spacer(); Picker("Фон иконки", selection: $solid) { Text("Тёмная").tag(false); Text("Яркая").tag(true) }.pickerStyle(.segmented).frame(width: 180) }.padding(.top, 8)
                icons(AppIcon.all(solid: solid))
                Text("Новогодние").font(.semi(15)).foregroundStyle(Look.soft)
                icons(AppIcon.festive)
            }.padding(20)
        }.navigationTitle("Оформление").navigationBarTitleDisplayMode(.inline)
        .onAppear { var h: CGFloat = 0; UIColor(store.accent).getHue(&h, saturation: nil, brightness: nil, alpha: nil); hue = h; solid = icon?.hasSuffix("-solid") ?? false }
    }
    /// the three levels, drawn small
    private func sample(_ level: Int) -> some View {
        ZStack {
            LinearGradient(colors: [store.accent.opacity(0.75), Color(hex: 0x6A5BD6), Look.canvas], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 8).fill(level == 2 ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Look.surface)).frame(height: 28)
                Capsule().fill(level == 0 ? AnyShapeStyle(Look.raised) : AnyShapeStyle(.ultraThinMaterial)).frame(width: 46, height: 16)
            }.padding(12)
        }.frame(height: 84).clipShape(.rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(store.glassSet == level ? store.accent : .white.opacity(0.12), lineWidth: store.glassSet == level ? 2.5 : 1) }
    }
    private func icons(_ list: [AppIcon]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
            ForEach(list, id: \.self) { i in
                Button {
                    UIApplication.shared.setAlternateIconName(i.id) { error in
                        Task { @MainActor in if let error { store.say("Не получилось сменить иконку"); Log.add("icon: \(error.localizedDescription)") } else { icon = i.id } }
                    }
                } label: {
                    BrandMark(icon: i).clipShape(.rect(cornerRadius: 14)).padding(3).overlay { if icon == i.id { RoundedRectangle(cornerRadius: 17).stroke(store.accent, lineWidth: 2.5) } }
                }.buttonStyle(Press()).accessibilityLabel(i.name)
            }
        }
    }
    private func shade(_ h: Double) -> Color { Color(hue: h, saturation: 0.42, brightness: 1) }
    private func hex(_ c: Color) -> Int {
        let r = c.resolve(in: EnvironmentValues())
        func byte(_ v: Float) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return byte(r.red) << 16 | byte(r.green) << 8 | byte(r.blue)
    }
}

struct VisualView: View {
    private let store = Store.shared
    private let notes = ["Смотрит по сторонам и моргает", "Шар из точек, вращается", "Волны катятся на тебя", "Галактика, раскручивается под музыку", "Бьётся в такт", "Заснеженные ветви и огни в ритме музыки"]
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                WaveView(mode: store.shownVisual, playing: Player.shared.playing).frame(height: 260).frame(maxWidth: .infinity).clipShape(.rect(cornerRadius: 26)).pane(26)
                ForEach(Array(Look.visuals.enumerated()), id: \.offset) { i, name in
                    Button { store.visual = i } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) { Text(name).font(.semi(16)); Text(notes[i]).font(.body(14)).foregroundStyle(Look.dim) }
                            Spacer()
                            if store.shownVisual == i { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(store.accent) }
                        }.padding(.horizontal, 16).padding(.vertical, 13).pane(18, tint: store.shownVisual == i ? store.accent.opacity(0.22) : nil, touch: true).contentShape(.rect)
                    }.buttonStyle(Press()).foregroundStyle(Look.text).cascade(i + 1)
                }
            }.padding(20)
        }.navigationTitle("Вид «Моей волны»").navigationBarTitleDisplayMode(.inline)
    }
}

/// The system's own list of headphones and speakers.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.activeTintColor = UIColor(Store.shared.accent); v.tintColor = UIColor(Look.text)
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
                    Image(systemName: output == "Динамик телефона" ? "speaker.wave.2.fill" : "headphones").font(.title2).foregroundStyle(Look.onAccent).frame(width: 48, height: 48).background(store.accent, in: .rect(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 2) { Text("Сейчас играет на").font(.body(13)).foregroundStyle(Look.dim); Text(output).font(.semi(17)) }
                    Spacer()
                    RoutePicker().frame(width: 44, height: 44).accessibilityLabel("Выбрать наушники или колонку")
                }.padding(16).background(store.accent.opacity(0.14), in: .rect(cornerRadius: 24)).cascade(0)
                Toggle(isOn: $sound.now.enabled) { VStack(alignment: .leading, spacing: 2) { Text("Обработка звука").font(.semi(17)); Text("Эквалайзер, бас и усиление").font(.body(14)).foregroundStyle(Look.dim) } }.cascade(1)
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
                                    Text(p.name).font(.semi(14)).foregroundStyle(on ? Look.onAccent : Look.text).padding(.horizontal, 16).padding(.vertical, 9).chip(on)
                                }.buttonStyle(Press())
                            }
                        }
                    }.scrollClipDisabled()
                    Equalizer(bands: sound.now.bands) { i, db in sound.now.bands[i] = db; sound.now.preset = "custom" }
                }.cascade(2).animation(.smooth, value: sound.now.enabled).opacity(sound.now.enabled ? 1 : 0.4).disabled(!sound.now.enabled)
            }.padding(20)
        }
        .foregroundStyle(Look.text).navigationTitle("Звук и наушники").navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in output = SoundView.current }
    }
    private func slider(_ title: String, _ value: String, _ v: Binding<Double>, _ range: ClosedRange<Double>, loud: Bool = false) -> some View {
        VStack(spacing: 6) {
            HStack { Text(title).font(.semi(17)); Spacer(); Text(value).font(.semi(17)).monospacedDigit().foregroundStyle(loud ? Color(hex: 0xFF8A65) : store.accent) }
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
                        Circle().fill(accent).stroke(.white, lineWidth: 3).frame(width: 15, height: 15)
                            .position(x: g.size.width / 10 * (CGFloat(i) + 0.5), y: g.size.height / 2 - CGFloat(bands[i] / Sound.maxDb) * (g.size.height / 2 - 12))
                    }
                }
                .frame(width: g.size.width, height: g.size.height).pane(22).contentShape(.rect)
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
    @State private var used = (music: 0, cache: 0, free: 0, total: 1)
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Pane {
                    VStack(spacing: 14) {
                        GeometryReader { g in
                            HStack(spacing: 2) {
                                Rectangle().fill(store.accent).frame(width: max(4, g.size.width * CGFloat(used.music) / CGFloat(used.total)))
                                Rectangle().fill(store.accent.opacity(0.5)).frame(width: max(4, g.size.width * CGFloat(used.cache) / CGFloat(used.total)))
                                Rectangle().fill(Look.dim.opacity(0.5)).frame(width: max(0, g.size.width * CGFloat(used.total - used.free - used.music - used.cache) / CGFloat(used.total)))
                                Spacer(minLength: 0)
                            }
                        }.frame(height: 14).background(.white.opacity(0.08)).clipShape(.capsule)
                        size("Загрузки", used.music, store.accent); size("Кэш", used.cache, store.accent.opacity(0.5)); size("Свободно", used.free, .white.opacity(0.15))
                    }.padding(.vertical, 8)
                }.cascade(0)
                Pane("Кэш", note: "Прослушанные треки, обложки и страницы остаются на телефоне и открываются сразу. Старое удаляется само.") {
                    HStack { Text("Размер кэша"); Spacer(); Picker("Размер кэша", selection: $store.cacheLimit) { Text("500 МБ").tag(500); Text("1 ГБ").tag(1000); Text("2 ГБ").tag(2000); Text("4 ГБ").tag(4000) } }
                    Button { store.clearCache(); measure() } label: { Text("Очистить кэш").foregroundStyle(store.accent).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(RowTouch())
                }.cascade(1)
                Pane("Любимые", note: "Любимые треки скачиваются сами, пока приложение открыто или играет музыка.") {
                    Toggle("Скачивать любимые", isOn: $store.autoLiked)
                    Toggle("Только по Wi-Fi", isOn: $store.wifiOnly).disabled(!store.autoLiked)
                }.cascade(2)
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .font(.body(16)).foregroundStyle(Look.text).navigationTitle("Загрузки и кэш").navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: measure)
        .onChange(of: store.cacheLimit) { Player.shared.trimCache(); Images.shared.limit(store.cacheLimit) }
        .onChange(of: store.downloads.count, measure)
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
                LazyVStack(spacing: 2) {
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
