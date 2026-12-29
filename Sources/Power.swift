import SwiftUI

/// Three ways to run on one phone: everything on, calmer, the least. It sets the glass, the living colours and how often the
/// pictures are drawn; each of them can still be changed by itself afterwards.
enum Power: Int, CaseIterable, Identifiable {
    case low, middle, high
    var id: Int { rawValue }
    var name: String { ["Низкий", "Средний", "Максимум"][rawValue] }
    var about: String {
        ["Без стекла и живого фона. Телефон не греется, заряда хватает дольше.", "Обычное стекло, фон движется спокойнее.", "Прозрачное стекло, живой фон и вся плавность."][rawValue]
    }
    /// what suits this phone, by its memory: it goes with the age of the processor
    static var fits: Power {
        let memory = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        return memory > 5.2 ? .high : memory > 3.3 ? .middle : .low
    }
    @MainActor func use() {
        let s = Store.shared
        s.power = self
        s.glassSet = rawValue
        s.silk = self != .low
        s.depth = self != .low
    }
}

/// The three in a column; the chosen one is lit.
struct PowerChoice: View {
    private let store = Store.shared
    var body: some View {
        VStack(spacing: 10) {
            ForEach(Power.allCases.reversed()) { p in
                let on = store.power == p
                Button { withAnimation(.smooth(duration: 0.45)) { p.use() } } label: {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(p.name).font(.semi(17)).tracking(-0.3)
                                if p == Power.fits { Text("для этого iPhone").font(.medium(12)).padding(.horizontal, 8).frame(height: 20).background(.white.opacity(0.18), in: .capsule) }
                            }
                            Text(p.about).font(.body(14)).foregroundStyle(Look.dim).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 24)).foregroundStyle(on ? .white : .white.opacity(0.3)).contentTransition(.symbolEffect(.replace))
                    }.foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 13).contentShape(.rect).pane(18)
                        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white, lineWidth: 2).opacity(on ? 1 : 0) }
                }.buttonStyle(Press(0.975)).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.sensoryFeedback(.selection, trigger: store.power)
    }
}

/// Asked once after an update: the picture above lives the way that is chosen below.
struct PowerPage: View {
    let done: () -> Void
    private let store = Store.shared
    private var cover: String { Player.shared.track?.cover ?? store.history.first?.cover ?? store.likes.first?.cover ?? store.chart.first?.cover ?? "" }
    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                ZStack {
                    Group {
                        Glow(url: cover)
                        if !cover.isEmpty, store.silk { SilkView(cover: cover, playing: true, swell: 2).transition(.opacity) }
                    }.frame(width: g.size.width, height: g.size.width * 2.17).frame(height: g.size.height)
                    VStack(spacing: 22) {
                        TimelineView(.animation(paused: !store.depth)) { c in
                            let t = c.date.timeIntervalSinceReferenceDate, k = store.depth ? 1.0 : 0
                            Cover(url: cover, size: 600, corner: 18).frame(width: min(190, g.size.height * 0.46))
                                .rotation3DEffect(.degrees(11 * sin(t * 0.8) * k), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                                .rotation3DEffect(.degrees(6 * sin(t * 0.57) * k), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                        }
                        HStack(spacing: 10) {
                            HStack(spacing: 11) {
                                Cover(url: cover, corner: 7).frame(width: 34)
                                VStack(alignment: .leading, spacing: 5) { Capsule().frame(width: 92, height: 6); Capsule().frame(width: 58, height: 5).opacity(0.6) }
                                Spacer(minLength: 0)
                                Image(systemName: "pause.fill").font(.system(size: 19))
                            }.padding(.leading, 9).padding(.trailing, 18).frame(height: 52).floating(.capsule, flat: Look.raised)
                            Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium)).frame(width: 52, height: 52).floating(.circle, flat: Look.raised)
                        }.foregroundStyle(.white).padding(.horizontal, 24)
                    }.padding(.top, 44)
                }.frame(width: g.size.width, height: g.size.height).clipped()
            }.ignoresSafeArea(edges: .top)
            VStack(alignment: .leading, spacing: 0) {
                Text("Как будет выглядеть MEF").font(.bold(26)).tracking(-0.7).foregroundStyle(.white)
                Text("Выбери и посмотри наверху. Поменять можно в настройках, «Оформление».").font(.body(15)).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true).padding(.top, 4).padding(.bottom, 16)
                PowerChoice()
                PlayButton(title: "Готово", icon: "checkmark", wide: true, run: done).padding(.top, 16)
            }.fixedSize(horizontal: false, vertical: true).padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 8).background { Look.canvas.ignoresSafeArea() }
        }.background(Look.canvas)
    }
}
