import AVKit
import SwiftUI

/// One place for the person and everything that can be set. What is changed often stands on top as four live tiles; what is a
/// switch is switched right here, without another page.
struct SettingsView: View {
    @Bindable private var store = Store.shared
    private let sound = Sound.shared
    @State private var privacy: JSON?
    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                person
                if store.user != nil { PlaybackOptions().id(store.user?.id) }
                if let new = store.release { NewVersion(release: new) }
                if let mine = store.user?.artists, !mine.isEmpty {
                    Pane("MEF Music for Artist", note: tr("Личный аккаунт остаётся отдельно."), inset: 74) {
                        ForEach(mine) { a in
                            NavigationLink(value: Page.studio(a.id, a.name, a.cover)) {
                                HStack(spacing: 14) { Avatar(url: a.cover, name: a.name, side: 44); Text(a.name).font(.semi(17)).foregroundStyle(Look.text).lineLimit(1); Spacer(minLength: 0); Text(tr("Управлять")).font(.body(15)).foregroundStyle(Look.dim); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim) }.contentShape(.rect)
                            }
                        }
                    }
                }
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        tile(.sound, tr("Звук"), sound.now.enabled ? Sound.presets.first { $0.id == sound.now.preset }?.name ?? tr("Свой") : tr("Без обработки")) { Curve(bands: sound.now.enabled ? sound.now.bands : []) }
                        tile(.looks, tr("Оформление"), [tr("Без стекла"), tr("Обычное стекло"), tr("Прозрачное стекло")][store.glass]) { Swatches() }
                    }
                    HStack(spacing: 12) {
                        Sleep()
                        tile(.storage, tr("Память"), store.downloads.isEmpty ? tr("Загрузок нет") : plural(store.downloads.count, "трек", "трека", "треков")) { Image(systemName: "arrow.down.circle").font(.system(size: 27, weight: .regular)).foregroundStyle(.white) }
                    }
                }.cascade(1)
                ExtraSettings()
                Pane(tr("Музыка"), inset: 58) {
                    Toggle(isOn: $store.autoLiked) { row(tr("Скачивать любимые"), "heart") }
                    Toggle(isOn: $store.silk) { row(tr("Живой фон в плеере"), "water.waves") }
                    if store.user != nil { link(.importing, tr("Перенести музыку"), "square.and.arrow.down", tr("Spotify, Яндекс…")) }
                    link(.youtube, "YouTube", "play.rectangle", YouTube.shared.on ? (YouTube.shared.name.isEmpty ? tr("Подключён") : YouTube.shared.name) : tr("Для треков 18+"))
                    link(.language, tr("Язык"), "globe", Lang.shared.name)
                    if store.isOwner || store.canSwap {
                        link(.requests, tr("Заявки"), "speaker.slash", store.requests > 0 ? "\(store.requests)" : "")
                    }
                    if store.isOwner {
                        link(.access, tr("Артисты и доступ"), "person.badge.key")
                        link(.owner, tr("Разметка по словам"), "text.word.spacing")
                    }
                }.cascade(2)
                if store.user != nil {
                    Pane(tr("Что видят друзья"), inset: 58) {
                        flag(tr("Что сейчас играет"), "waveform", "shareNowPlaying")
                        flag(tr("Статистика"), "chart.bar", "shareStats")
                        flag(tr("Находить меня по нику"), "magnifyingglass", "discoverable")
                    }.disabled(privacy == nil).cascade(3)
                    PasswordRow(has: privacy?["hasPassword"].bool ?? false).disabled(privacy == nil).cascade(4)
                }
                VStack(spacing: 4) {
                    if store.user != nil { Button { store.logout() } label: { Text(tr("Выйти из аккаунта")).font(.medium(16)).foregroundStyle(Color(hex: 0xFF6961)).padding(10).contentShape(.rect) } }
                    Link(destination: URL(string:"https://mef.mefmajor.win/updates-push/")!) {
                        Label(tr("Уведомления о выпусках"),systemImage:"bell").font(.body(15)).padding(10)
                    }
                    ShareLink(item: tr("MEF \(API.version), поиск \(Engine.shared.build), iOS \(UIDevice.current.systemVersion)\n") + Log.text) { Text(tr("Сообщить об ошибке")).font(.body(15)).foregroundStyle(Look.soft).padding(10).contentShape(.rect) }
                    Text("MEF Music \(API.version)  ·  \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")")
                        .font(.body(13)).foregroundStyle(Look.dim).padding(9)
                }
                SupportPane()
            }.padding(.horizontal, Look.side).padding(.top, 8).padding(.bottom, 156)
        }
        .under().switches().font(.body(16)).foregroundStyle(Look.text).buttonStyle(RowTouch()).navigationTitle(tr("Настройки")).navigationBarTitleDisplayMode(.inline)
        .task { await YouTube.shared.look() }
        .task(id: store.user?.id) { if store.user != nil { privacy = try? await API.shared.get("me/settings") } else { privacy = nil } }
    }
    @ViewBuilder private var person: some View {
        if let u = store.user {
            NavigationLink(value: Page.profile("me")) {
                HStack(spacing: 15) {
                    Avatar(url: u.avatar, name: u.name, side: 66, hat: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(u.name).font(.bold(22)).tracking(-0.5).lineLimit(1)
                        Text("@" + u.username).font(.body(15)).foregroundStyle(Look.dim).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.dim)
                }.padding(.vertical, 14).padding(.leading, 16).padding(.trailing, 18).contentShape(.rect).pane()
            }.buttonStyle(Press(0.975)).padding(.top, store.winter ? 16 : 0).cascade(0)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) { Text(tr("Войди в MEF")).font(.bold(23)).tracking(-0.4); Text(tr("Лайки, плейлисты и друзья будут на всех твоих устройствах.")).font(.body(15)).foregroundStyle(Look.dim) }
                PlayButton(title: tr("Войти"), icon: "person.fill", wide: true) { store.showAuth = true }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16).pane()
        }
    }
    private func tile<Sign: View>(_ page: Page, _ title: String, _ note: String, @ViewBuilder _ sign: () -> Sign) -> some View {
        NavigationLink(value: page) { Tile(title: title, note: note, sign: sign) }.buttonStyle(Press(0.95))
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
    private func flag(_ title: String, _ icon: String, _ key: String) -> some View {
        Toggle(isOn: Binding(get: { privacy?[key].bool ?? false }, set: { on in
            store.attempt { privacy = try await API.shared.call("PATCH", "me", body: [key: on])["settings"] }
        })) { row(title, icon) }
    }
}

/// A square to press: its sign shows how things are now.
private struct Tile<Sign: View>: View {
    let title: String, note: String
    @ViewBuilder let sign: Sign
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            sign.frame(height: 32, alignment: .leading)
            Spacer(minLength: 0)
            Text(title).font(.semi(17)).tracking(-0.3).foregroundStyle(.white)
            Text(note).font(.body(13.5)).foregroundStyle(Look.dim).contentTransition(.opacity)
        }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).frame(height: 92).padding(16).contentShape(.rect).pane()
    }
}
/// the equalizer as it is set, in small
private struct Curve: View {
    let bands: [Double]
    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(0..<10, id: \.self) { i in
                let v = bands.indices.contains(i) ? bands[i] / Sound.maxDb : 0
                Capsule().fill(.white.opacity(bands.isEmpty ? 0.4 : 1)).frame(width: 3.5, height: 9 + 22 * CGFloat(max(0, min(1, (v + 1) / 2))))
            }
        }.animation(.spring(duration: 0.4), value: bands)
    }
}
/// the colour that is chosen, and the next ones behind it
private struct Swatches: View {
    var body: some View {
        let now = Store.shared.accent, rest = Look.accents.map { Color(hex: $0.1) }.filter { $0 != now }
        ZStack(alignment: .leading) {
            ForEach([2, 1], id: \.self) { i in Circle().fill(rest[i * 3 % rest.count].opacity(0.75)).frame(width: 28, height: 28).offset(x: CGFloat(i) * 15) }
            Circle().fill(now).frame(width: 30, height: 30)
        }
    }
}
/// The timer: it says how much is left, and is set where it stands.
private struct Sleep: View {
    private let player = Player.shared
    var body: some View {
        Menu {
            ForEach([5, 15, 30, 45, 60, 90], id: \.self) { m in Button(tr("\(m) минут")) { player.sleep(minutes: m) } }
            if player.sleepAt != nil { Button(tr("Выключить"), systemImage: "xmark", role: .destructive) { player.sleep(minutes: 0) } }
        } label: {
            Tile(title: tr("Таймер сна"), note: player.sleepAt.map { tr("Музыка до ") + $0.formatted(date: .omitted, time: .shortened) } ?? tr("Выключен")) {
                Image(systemName: player.sleepAt == nil ? "moon.zzz" : "moon.zzz.fill").font(.system(size: 26)).foregroundStyle(player.sleepAt == nil ? .white : Store.shared.accent).contentTransition(.symbolEffect(.replace))
            }
        }.buttonStyle(Press(0.95))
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
                    Text(has ? tr("Сменить пароль") : tr("Задать пароль")).foregroundStyle(Look.text)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.dim).rotationEffect(.degrees(open ? 180 : 0))
                }.contentShape(.rect)
            }
            if open {
                if has { SecureField(tr("Текущий пароль"), text: $old).textContentType(.password) }
                SecureField(tr("Новый пароль, от 8 символов"), text: $new).textContentType(.newPassword)
                Button {
                    store.attempt {
                        try await API.shared.post("me/password", ["current": old, "password": new])
                        old = ""; new = ""; store.say(tr("Пароль сохранён"))
                        withAnimation(.smooth(duration: 0.3)) { open = false }
                    }
                } label: { Text(tr("Сохранить")).font(.semi(16)).frame(maxWidth: .infinity).contentShape(.rect) }.disabled(new.count < 8 || (has && old.isEmpty))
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

/// A newer app is out. iOS lets only a computer install it: the file is on the page, Sideloadly puts it on the phone.
struct UpdateActions: View {
    var body: some View {
        HStack(spacing: 10) {
            Link(destination: URL(string: "https://mef.mefmajor.win/iphone")!) {
                Text(tr("Скачать обновление")).font(.semi(16))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 10).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
            }.buttonStyle(.plain).tint(.black)
            ShareLink(item: URL(string: "https://mef.mefmajor.win")!) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 52, height: 52)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
            }.buttonStyle(.plain).accessibilityLabel(tr("Отправить ссылку на страницу"))
        }
    }
}

struct NewVersion: View {
    let release: EngineUpdate.Release
    var body: some View {
        VStack(spacing: 12) {
            Text(tr("Вышла версия \(release.version)")).font(.semi(19))
            if !release.notes.isEmpty {
                Text(release.notes).font(.body(14)).foregroundStyle(Look.soft)
            }
            Text(tr("Скачай на компьютере с mef.mefmajor.win и поставь через Sideloadly."))
                .font(.body(13)).foregroundStyle(Look.soft)
            UpdateActions().padding(.top, 4)
        }
        .multilineTextAlignment(.center).foregroundStyle(Look.text)
        .frame(maxWidth: .infinity).padding(16).pane()
    }
}

/// Everything about the look on one page, with the wave alive on top of it.
struct LooksView: View {
    @AppStorage("scrollHint") private var scrollHint = false
    @AppStorage("classicLine") private var line = false
    @AppStorage("squareArt") private var square = false
    private var playbackPreview: some View {
        Pane {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: square ? 0 : 16)
                        .fill(LinearGradient(colors: [store.accent,.indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "music.note").font(.title2).foregroundStyle(.white)
                }.frame(width: 60,height: 60)
                HStack(spacing: 3) {
                    ForEach(0..<24,id: \.self) { n in
                        Capsule().fill(n < 10 ? store.accent : Color.white.opacity(0.28))
                            .frame(height: line ? 4 : CGFloat(6 + (n * 17) % 24))
                    }
                }.frame(maxWidth: .infinity)
                if scrollHint { Capsule().fill(.white.opacity(0.55)).frame(width: 3,height: 34) }
            }.accessibilityHidden(true)
                .animation(.smooth(duration: 0.25), value: [square,line,scrollHint])
            Toggle(tr("Квадратная обложка"),isOn:$square)
            Toggle(tr("Полоса прокрутки"),isOn:$scrollHint)
            Toggle(tr("Классическая шкала"),isOn:$line)
        }
    }
    @Bindable private var store = Store.shared
    @State private var icon = UIApplication.shared.alternateIconName
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(spacing: 14) {
                    playbackPreview
                    FieldView(mode: store.shownVisual, playing: true, snow: store.winter).frame(height: 330).padding(.horizontal, -Look.side)
                    along([2, 6, 7, 8, 1, 3, 4, 0, 5], at: store.shownVisual) { i in
                        Button { store.visual = i } label: { Text(i == 5 ? tr("Ель") : Look.visuals[i]).font(.medium(15)).padding(.horizontal, 17).frame(height: 38).chip(store.shownVisual == i) }
                            .buttonStyle(Press()).accessibilityAddTraits(store.shownVisual == i ? .isSelected : [])
                    }
                    Pane {
                        if store.shownVisual == 2 { Toggle(tr("Океан на всю главную"), isOn: $store.sceneOn) }
                        Toggle(tr("Снег и новогодние шапки"), isOn: $store.winterOn)
                    }.animation(.smooth(duration: 0.3), value: store.shownVisual)
                }
                ModelColor()
                part(tr("Режим")) { PowerChoice() }
                part(tr("Стекло")) { GlassChoice() }
                part(tr("Цвет")) {
                    along(Look.accents.map(\.1), at: nil) { hex in
                        Button { store.setAccent(hex) } label: {
                            Circle().fill(Color(hex: hex)).frame(width: 46, height: 46).overlay { if store.accent == Color(hex: hex) { Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.black) } }
                        }.buttonStyle(Press()).accessibilityLabel(Look.accents.first { $0.1 == hex }?.0 ?? "")
                    }
                    ColorPicker(tr("Свой оттенок"), selection: Binding(get: { store.accent }, set: { store.setAccent($0.hex) }), supportsOpacity: false)
                }
                part(tr("Иконка на экране «Домой»")) {
                    along(AppIcon.all(solid: false) + AppIcon.festive + AppIcon.all(solid: true), at: nil) { i in
                        Button {
                            UIApplication.shared.setAlternateIconName(i.id) { error in
                                Task { @MainActor in if let error { store.say(tr("Не получилось сменить иконку")); Log.add("icon: \(error.localizedDescription)") } else { icon = i.id } }
                            }
                        } label: { BrandMark(icon: i).frame(width: 62, height: 62).clipShape(.rect(cornerRadius: 14)).padding(4).overlay { if icon == i.id { RoundedRectangle(cornerRadius: 18).stroke(.white, lineWidth: 2.5) } } }.buttonStyle(Press()).accessibilityLabel(i.name)
                    }
                }
                part(tr("Плеер")) {
                    Pane {
                        Toggle(tr("Живой фон в плеере"), isOn: $store.silk)
                        Toggle(tr("Обложка движется вместе с песней"), isOn: $store.depth)
                    }
                }
            }.padding(.horizontal, Look.side).padding(.bottom, 156)
        }
        .switches().font(.body(16)).foregroundStyle(Look.text).sensoryFeedback(.selection, trigger: store.visual).navigationTitle(tr("Оформление")).navigationBarTitleDisplayMode(.inline)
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

/// Three small pictures of the same screen, each with its own glass over a cover: what is chosen is seen before it is chosen.
private struct GlassChoice: View {
    private let store = Store.shared
    @Environment(\.accessibilityReduceTransparency) private var dull
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) { ForEach(0..<3, id: \.self) { sample($0) } }
            if !note.isEmpty { Text(note).font(.body(13.5)).foregroundStyle(Look.dim).transition(.opacity) }
        }.sensoryFeedback(.selection, trigger: store.glassSet).animation(.smooth(duration: 0.3), value: note)
    }
    /// why the phone shows less than was chosen
    private var note: String {
        if dull, store.glassSet > 0 { return tr("На iPhone включено «Понижение прозрачности» (Универсальный доступ → Дисплей), поэтому стекло почти не видно.") }
        if store.glassSet == 2, store.glass < 2 { return tr("Прозрачное вернётся, когда закончится экономия: \(Economy.shared.reason.lowercased()).") }
        return ""
    }
    private func sample(_ level: Int) -> some View {
        let on = store.glassSet == level
        return Button { withAnimation(.smooth(duration: 0.4)) { store.glassSet = level } } label: {
            VStack(spacing: 9) {
                Color.clear.aspectRatio(0.84, contentMode: .fit)
                    // something with colours to look through, the same for everyone
                    .overlay {
                        MeshGradient(width: 3, height: 3, points: [[0, 0], [0.5, 0], [1, 0], [0, 0.45], [0.6, 0.55], [1, 0.4], [0, 1], [0.45, 1], [1, 1]],
                                     colors: [Color(hex: 0x3A1C71), Color(hex: 0x8E2DE2), Color(hex: 0x4776E6), Color(hex: 0xD7385E), Color(hex: 0xFF8C42), Color(hex: 0x6A3093), Color(hex: 0xFFB347), Color(hex: 0xE8505B), Color(hex: 0x14213D)])
                    }
                    .overlay {
                        VStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 12).fill(.clear).overlay { VStack(alignment: .leading, spacing: 6) { bar(38); bar(24) }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 11) }
                                .frame(height: 44).floating(RoundedRectangle(cornerRadius: 12), flat: Look.surface, level: level, touch: false)
                            Spacer(minLength: 0)
                            HStack(spacing: 6) {
                                HStack(spacing: 0) { ForEach(["house.fill", "square.stack.fill"], id: \.self) { Image(systemName: $0).font(.system(size: 12)).frame(maxWidth: .infinity) } }.frame(height: 32).floating(.capsule, flat: Look.surface, level: level, touch: false)
                                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).frame(width: 32, height: 32).floating(.circle, flat: Look.surface, level: level, touch: false)
                            }
                        }.foregroundStyle(.white).padding(8)
                    }
                    .clipShape(.rect(cornerRadius: 20, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 23, style: .continuous).stroke(.white, lineWidth: 2.5).padding(-3.5).opacity(on ? 1 : 0) }
                Text([tr("Нет"), tr("Обычное"), tr("Прозрачное")][level]).font(on ? .semi(14) : .medium(14)).foregroundStyle(on ? .white : Look.dim)
            }
        }.buttonStyle(Press(0.95)).accessibilityLabel([tr("Без стекла"), tr("Обычное стекло"), tr("Прозрачное стекло")][level]).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func bar(_ w: CGFloat) -> some View { Capsule().fill(.white.opacity(0.85)).frame(width: w, height: 4) }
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
        return o == nil || o?.portType == .builtInSpeaker ? tr("Динамик телефона") : o!.portName
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    Image(systemName: output == tr("Динамик телефона") ? "speaker.wave.2.fill" : "headphones").font(.system(size: 24)).foregroundStyle(.white).frame(width: 32)
                    VStack(alignment: .leading, spacing: 2) { Text(tr("Сейчас играет на")).font(.body(13)).foregroundStyle(Look.dim); Text(output).font(.semi(17)) }
                    Spacer()
                    RoutePicker().frame(width: 44, height: 44).accessibilityLabel(tr("Выбрать наушники или колонку"))
                }.padding(.horizontal, 16).padding(.vertical, 10).pane()
                Toggle(isOn: $sound.now.enabled) { VStack(alignment: .leading, spacing: 2) { Text(tr("Обработка звука")).font(.semi(17)); Text(tr("Эквалайзер, бас и усиление")).font(.body(14)).foregroundStyle(Look.dim) } }
                VStack(alignment: .leading, spacing: 22) {
                    slider(tr("Громкость"), "\(Int((sound.now.boost * 100).rounded())) %", $sound.now.boost, 1...2, loud: sound.now.boost > 1.5)
                    if sound.now.boost > 1.5 { Text(tr("Выше 150 % громкие места могут искажаться.")).font(.body(13)).foregroundStyle(Color(hex: 0xFFB199)) }
                    slider(tr("Бас"), tr("+\(Int(sound.now.bass.rounded())) дБ"), $sound.now.bass, 0...Sound.maxDb)
                    Text(tr("Эквалайзер")).font(.semi(17))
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
        .under().switches().foregroundStyle(Look.text).navigationTitle(tr("Звук")).navigationBarTitleDisplayMode(.inline)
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
    private let labels = ["31", "62", "125", "250", "500", tr("1к"), tr("2к"), tr("4к"), tr("8к"), tr("16к")]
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
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Эквалайзер, 10 полос"))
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
                    size(tr("Загрузки"), used.music, store.accent); size(tr("Кэш"), used.cache, store.accent.opacity(0.5)); size(tr("Свободно"), used.free, .white.opacity(0.15))
                }.padding(16).pane()
                Pane(tr("Загрузки"), note: tr("Любимые скачиваются сами, пока приложение открыто или играет музыка.")) {
                    Toggle(tr("Скачивать любимые"), isOn: $store.autoLiked)
                    if store.autoLiked { Toggle(tr("Только по Wi-Fi"), isOn: $store.wifiOnly) }
                    choice(tr("Готовить заранее"), Binding(get: { eco.set.wifi }, set: { eco.set.wifi = $0; eco.set.mobile = $0 })) { ForEach(Economy.Preload.allCases, id: \.self) { Text($0.name).tag($0) } }
                }
                Pane(tr("Кэш"), note: tr("Прослушанное открывается сразу. Старое удаляется само.")) {
                    choice(tr("Размер"), $store.cacheLimit) { Text(tr("500 МБ")).tag(500); Text(tr("1 ГБ")).tag(1000); Text(tr("2 ГБ")).tag(2000); Text(tr("4 ГБ")).tag(4000) }
                    Button { store.clearCache(); measure() } label: { Text(tr("Очистить")).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(RowTouch())
                }
                Pane(tr("Батарея"), note: eco.active ? eco.reason + tr(". Меньше движения и стекла, качество музыки то же.") : tr("Меньше движения и стекла. «Авто» включается при низком заряде и нагреве.")) {
                    choice(tr("Беречь заряд"), $eco.set.mode) { Text(tr("Выкл")).tag(Economy.Mode.off); Text(tr("Авто")).tag(Economy.Mode.auto); Text(tr("Всегда")).tag(Economy.Mode.always) }
                }
            }.padding(.horizontal, Look.side).padding(.top, 8).padding(.bottom, 156).animation(.smooth(duration: 0.3), value: store.autoLiked)
        }
        .under().switches().font(.body(16)).foregroundStyle(Look.text).navigationTitle(tr("Загрузки и память")).navigationBarTitleDisplayMode(.inline)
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
                    Text(tr("Готово \(done) из \(data["total"].int), \(done * 100 / total) %")).font(.semi(16)).foregroundStyle(Crown.gold)
                    ProgressView(value: Double(done), total: Double(total)).tint(Crown.gold)
                }
                Picker(tr("Группа"), selection: $group) { Text(tr("Очередь")).tag("active"); Text(tr("Готово")).tag("done"); Text(tr("Сбои")).tag("retry") }.pickerStyle(.segmented)
            }.padding(20)
            if let data {
                let rows = data["items"].list, tracks = rows.compactMap { Track($0) }
                if tracks.isEmpty { Notice(icon: "checkmark.circle", title: tr("Здесь пусто"), text: tr("Треков в этой группе нет.")) }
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
        .navigationTitle(tr("Разметка по словам")).navigationBarTitleDisplayMode(.inline)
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
        case "working": o["estimatedPercent"].exists ? "\(o["estimatedPercent"].int) %" : tr("Обработка")
        case "done": tr("Готово")
        case "waiting_audio": tr("Ждёт аудио")
        case "queued": tr("В очереди")
        default: tr("Ошибка")
        }
    }
}

private struct PlaybackOptions: View {
    @AppStorage("translateLyrics") private var translateLyrics = false
    @State private var devices: [JSON] = []
    @State private var recap = JSON(nil)
    @State private var chapter = 0
    @State private var revoke = ""
    @State private var error = false
    private func refresh(_ id: String = "") async {
        do {
            error = false
            if !id.isEmpty { try await API.shared.post("me/devices/revoke",["id":id]) }
            devices = try await API.shared.get("me/devices").list
        } catch { self.error = true }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if Store.shared.user != nil {
                Toggle(tr("Перевод текста") + " · " + Lang.shared.name,isOn:$translateLyrics)
                Divider()
                Button { if devices.isEmpty || error { Task { await refresh() } } else { devices.removeAll() } } label: {
                    Label(error ? tr("Повторить") : tr("Устройства"),systemImage:"laptopcomputer.and.iphone")
                }
                ForEach(devices.indices,id: \.self) { k in
                    let d = devices[k]
                    if let song = Track(d["playback"]["track"]) {
                        Button {
                            Task {
                                let source = d["id"].str
                                await refresh()
                                guard !error, let item = devices.first(where: { $0["id"].str == source }),
                                      let current = Track(item["playback"]["track"]), Rooms.shared.room == nil else { return }
                                Player.shared.play([current], offset: Double(item["playback"]["ms"].int)/1000)
                            }
                        } label: {
                            Label(tr("Слушать")+" · "+song.title,systemImage:"play.fill").lineLimit(1)
                        }
                    }
                    HStack {
                        Image(systemName:d["name"].str == "Windows" ? "desktopcomputer" : "iphone")
                        VStack(alignment:.leading) {
                            Text(d["name"].str)
                            Text(d["current"].bool ? tr("Это устройство") : d["seen"].str+" UTC").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !d["current"].bool { Button(tr("Выйти"),role:.destructive) { revoke = d["id"].str } }
                    }
                }
            }
            if recap["available"].bool {
                Divider()
                Text("Твой \(recap["year"].str) · \(recap["minutes"].str) мин").font(.title2.bold())
                let songs = Track.list(recap["tracks"])
                if !songs.isEmpty {
                    let k = chapter % songs.count
                    let song = songs[k]
                    Button {
                        withAnimation(.easeInOut(duration:0.36)) { chapter += 1 }
                    } label: {
                        VStack(spacing:10) {
                            HStack(spacing:4) {
                                ForEach(songs.indices,id:\.self) { j in
                                    Capsule().fill(Color.white.opacity(j <= k ? 1 : 0.22)).frame(height:3)
                                }
                            }
                            Cover(url:song.cover,corner:18).frame(width:140,height:140)
                            Text("#\(k+1)  "+song.title).font(.bold(22)).lineLimit(2)
                            Text(song.artist).font(.medium(15)).foregroundStyle(Look.soft)
                        }.padding(16).frame(maxWidth:.infinity)
                        .background(LinearGradient(colors:[Store.shared.accent.opacity(0.2),.black.opacity(0.55)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:20))
                        .id(k).transition(.scale(scale:0.94).combined(with:.opacity))
                    }.buttonStyle(.plain)
                    Button { Player.shared.play(songs,at:k) } label: { Label(tr("Слушать"),systemImage:"play.fill") }
                }
            }
        }
        .padding(20).background(.thinMaterial,in:RoundedRectangle(cornerRadius:22))
        .padding(.horizontal,Look.side).tint(Look.text)
        .task { if Store.shared.user != nil, let r = try? await API.shared.get("me/recap") { recap = r } }
        .confirmationDialog(tr("Выйти на этом устройстве?"),isPresented:Binding(get:{ !revoke.isEmpty },set:{ if !$0 { revoke = "" } })) {
            Button(tr("Выйти"),role:.destructive) { let id = revoke; Task { await refresh(id) } }
        }
    }
}
