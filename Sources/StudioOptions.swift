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
