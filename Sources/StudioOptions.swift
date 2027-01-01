import SwiftUI

struct SupportPane: View {
    @State private var links: [String:URL] = [:]
    private let services = ["Boosty","DonationAlerts"]
    var body: some View {
        Pane(tr("Поддержать разработчиков"), note:tr("Поддержка добровольная. Все функции MEF доступны и без неё.")) {
            ForEach(services,id:\.self) { label in
                if let url = links[label] {
                    Link(destination:url) { HStack {
                        Label(label,systemImage:"heart"); Spacer()
                        Image(systemName:"arrow.up.right").foregroundStyle(Look.dim)
                    }.frame(maxWidth:.infinity).contentShape(.rect) }
                } else {
                    HStack { Text(label); Spacer(); Text(tr("Недоступно")).font(.body(13)) }.foregroundStyle(Look.dim)
                }
            }
        }.task {
            guard let response = try? await API.shared.get("support") else { return }
            for row in response["items"].list {
                let id = row["id"].str, name = id == "boosty" ? "Boosty" : "DonationAlerts"
                let host = id == "boosty" ? "boosty.to" : "donationalerts.com"
                if ["boosty","donationalerts"].contains(id), let u = URL(string:row["url"].str),
                   u.scheme == "https", u.user == nil, u.password == nil, u.port == nil,
                   [host,"www."+host].contains(u.host?.lowercased() ?? "") { links[name] = u }
            }
        }
    }
}

struct ExtraSettings: View {
    @Bindable private var store = Store.shared
    var body: some View {
        Pane(tr("Главная"),note:tr("Показывать перед разделом «Для тебя»")) {
            Toggle(tr("Любимые"),isOn:$store.homeLikes)
            Toggle(tr("Плейлисты"),isOn:$store.homeLists)
        }.switches()
        if store.user != nil {
            Pane {
                NavigationLink { QuietList() } label: {
                    HStack { Label(tr("Чёрный список"),systemImage:"nosign"); Spacer(); Image(systemName:"chevron.right").foregroundStyle(Look.dim) }
                }
            }
        }
    }
}

struct ModelColor: View {
    @Bindable private var store = Store.shared
    var body: some View {
        Pane(tr("Цвет 3D-модели")) {
            Picker(tr("Палитра"),selection:$store.figureTint) {
                Text(tr("Как в приложении")).tag(0)
                Text(tr("Свой цвет")).tag(1)
                Text(tr("Радуга")).tag(2)
                Text("RGB").tag(3)
            }
            if store.figureTint == 1 {
                ColorPicker(tr("Свой оттенок"),selection:Binding(get:{ Color(hex:store.figureHex) },set:{ store.figureHex = $0.hex }),supportsOpacity:false)
            }
            Toggle(tr("RGB для акцентов приложения"),isOn:$store.rgb)
        }.switches()
    }
}

struct LiveAccent: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let store = Store.shared
    var body: some View {
        let running = store.rgb && !reduce && phase == .active && store.power != .low
        Color.clear.frame(width:0,height:0).task(id:running) {
            if !running { store.resetHue(); return }
            while !Task.isCancelled {
                let t = Date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:18)/18
                store.accent = Color(hue:t,saturation:0.52,brightness:1)
                do { try await Task.sleep(for:.milliseconds(100)) } catch { break }
            }
        }
    }
}

struct BuildAndLab: View {
    @State private var show = false
    @State private var taps = 0
    @State private var last = Date.distantPast
    var body: some View {
        Button {
            let now = Date()
            taps = now.timeIntervalSince(last) <= 1.1 ? taps + 1 : 1; last = now
            if taps >= 3 { taps = 0; show = true }
        } label: {
            Text("MEF Music \(API.version)  ·  \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")")
                .font(.body(13)).foregroundStyle(Look.dim).padding(9).contentShape(.rect)
        }
        .sheet(isPresented:$show) { NavigationStack { ExperimentalView() }.sheetBack() }
    }
}

struct ExperimentalView: View {
    @AppStorage("buddy") private var buddy = "fox"
    @AppStorage("buddyLarge") private var large = false
    @AppStorage("buddyRight") private var right = true
    @AppStorage("buddyHigh") private var high = true
    @AppStorage("buddyStill") private var still = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(spacing:18) {
                Companion(key:buddy.isEmpty ? "fox" : buddy, side:210, still:still).frame(height:222)
                Pane(tr("Модель поверх интерфейса"),note:tr("Перетащи модель к краю экрана. Коснись её, чтобы она подпрыгнула.")) {
                    Picker(tr("Персонаж"),selection:$buddy) {
                        Text(tr("Выключено")).tag("")
                        Text(tr("Розовый лис")).tag("fox")
                        Text(tr("Лунный кот")).tag("cat")
                        Text(tr("Фигура из шапки")).tag("field")
                    }
                    Toggle(tr("Крупнее"),isOn:$large)
                    Toggle(tr("Справа"),isOn:$right)
                    Toggle(tr("Вверху"),isOn:$high)
                    Toggle(tr("Без движения"),isOn:$still)
                }.switches()
            }.padding(Look.side)
        }.navigationTitle(tr("Экспериментальные функции")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement:.confirmationAction) { Button(tr("Готово")) { dismiss() } } }
    }
}

struct Companion: View {
    let key: String, side: CGFloat, still: Bool
    @State private var sheet: CGImage?
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    private let store = Store.shared
    var body: some View {
        let pause = still || reduce || phase != .active || store.power == .low
        Group {
            if key == "field" {
                FieldView(mode:store.shownVisual,playing:Player.shared.playing,snow:false,badge:true,freeze:pause).clipShape(.circle).blendMode(.screen)
            } else if let sheet {
                TimelineView(.animation(minimumInterval:0.05, paused:pause)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate, i = pause ? 0 : Int(t*20)%64
                    let tile = sheet.width / 8
                    if let frame = sheet.cropping(to: CGRect(x: i % 8 * tile, y: i / 8 * tile, width: tile, height: tile)) {
                        Image(decorative: frame, scale: 1).resizable().interpolation(.medium)
                    }
                }
            }
        }.frame(width:side,height:side)
        .task(id:key) {
            sheet = nil
            guard ["fox","cat"].contains(key),
                  let path = Bundle.main.url(forResource: key, withExtension: "png", subdirectory: "gallery")
                    ?? Bundle.main.url(forResource: key, withExtension: "png") else { return }
            let image = await Task.detached(priority:.utility) {
                UIImage(contentsOfFile: path.path)?.cgImage
            }.value
            if !Task.isCancelled { sheet = image }
        }
    }
}

struct BuddyOverlay: View {
    let festive: Bool
    @AppStorage("buddy") private var buddy = "fox"
    @AppStorage("buddyRight") private var right = true
    @AppStorage("buddyHigh") private var high = true
    @AppStorage("buddyLarge") private var large = false
    @AppStorage("buddyStill") private var still = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @GestureState private var drag = CGSize.zero
    @State private var bounce = false
    var body: some View {
        if !buddy.isEmpty || festive {
            GeometryReader { box in
                let side: CGFloat = large ? 117 : 85
                let greetingWidth = min(152, max(84, box.size.width - side - 40))
                let x = festive ? 23 + greetingWidth + side*0.5 : right ? box.size.width-side*0.5 : side*0.5
                let y = high ? side*0.5+49 : max(side*0.5,box.size.height-132-side*0.5)
                if festive {
                    HolidayGreeting().frame(width: greetingWidth)
                        .position(x: 18 + greetingWidth*0.5, y: y)
                }
                if !buddy.isEmpty {
                    Companion(key:buddy,side:side,still:still).contentShape(.circle)
                    .accessibilityLabel(tr("Модель поверх интерфейса"))
                    .onTapGesture {
                        guard !still && !reduce else { return }
                        withAnimation(.easeOut(duration:0.16)) { bounce = true }
                        withAnimation(.spring(duration:0.4,bounce:0.48).delay(0.17)) { bounce = false }
                    }
                    .gesture(DragGesture(minimumDistance:5).updating($drag) { v,s,_ in s = v.translation }.onEnded { v in
                        right = x+v.translation.width > box.size.width/2
                        high = y+v.translation.height < box.size.height/2
                    })
                    .position(x:x+drag.width,y:y+drag.height-(bounce ? 22 : 0))
                }
            }
        }
    }
}
