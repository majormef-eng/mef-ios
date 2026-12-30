import SwiftUI

/// Three ways to run on one phone: everything on, calmer, the least. It sets the glass, the living colours and how often the
/// pictures are drawn; each of them can still be changed by itself afterwards.
enum Power: Int, CaseIterable, Identifiable {
    case low, middle, high
    var id: Int { rawValue }
    var name: String { [tr("Низкий"), tr("Средний"), tr("Максимум")][rawValue] }
    var about: String {
        [tr("Без стекла и живого фона, заряда хватает дольше."), tr("Обычное стекло, фон движется спокойнее."), tr("Прозрачное стекло, живой фон и вся плавность.")][rawValue]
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

/// Three words in one capsule. The white part goes to the finger, wherever it touches or draws.
struct PowerSwitch: View {
    private let store = Store.shared
    var body: some View {
        GeometryReader { g in
            let wide = (g.size.width - 8) / 3, at = store.power.rawValue
            ZStack(alignment: .leading) {
                Capsule().fill(.white).frame(width: wide).offset(x: CGFloat(at) * wide)
                HStack(spacing: 0) {
                    ForEach(Power.allCases) { p in
                        Text(p.name).font(.semi(16)).tracking(-0.2).foregroundStyle(p == store.power ? .black : .white).frame(width: wide).frame(maxHeight: .infinity)
                            .accessibilityAddTraits(p == store.power ? [.isButton, .isSelected] : .isButton).accessibilityAction { pick(p) }
                    }
                }
            }.padding(4).contentShape(.capsule)
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in if let p = Power(rawValue: min(2, max(0, Int((d.location.x - 4) / wide)))) { pick(p) } })
        }
        .frame(height: 54).floating(.capsule, flat: Look.raised, touch: false).sensoryFeedback(.selection, trigger: store.power)
    }
    private func pick(_ p: Power) { if p != store.power { withAnimation(.spring(duration: 0.42, bounce: 0.18)) { p.use() } } }
}

/// The switch with one line under it, for the settings.
struct PowerChoice: View {
    private let store = Store.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PowerSwitch()
            Text(store.power.about).font(.body(14)).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true).id(store.power).transition(.opacity)
        }
    }
}

/// Asked once after an update. The whole screen is the example: it lives the way that is chosen below.
struct PowerPage: View {
    let done: () -> Void
    private let store = Store.shared
    @State private var here = false
    private var song: Track? { Player.shared.track ?? store.history.first ?? store.likes.first ?? store.chart.first }
    var body: some View {
        let cover = song?.cover ?? ""
        VStack(spacing: 0) {
            Text(tr("Каким будет MEF")).font(.hero(34)).tracking(-1.3).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 18)
            Spacer(minLength: 20)
            TimelineView(.animation(minimumInterval: store.power == .high ? nil : 1 / 60, paused: store.power == .low)) { c in
                let t = c.date.timeIntervalSinceReferenceDate, k = store.power == .low ? 0.0 : 1
                Cover(url: cover, size: 900, corner: 26).frame(maxWidth: 292).shadow(color: .black.opacity(0.28), radius: 30, y: 18)
                    .rotation3DEffect(.degrees(9 * sin(t * 0.62) * k), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                    .rotation3DEffect(.degrees(5 * sin(t * 0.47 + 0.6) * k), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                    .offset(y: 5 * sin(t * 0.8) * k)
            }
            Spacer(minLength: 20)
            HStack(spacing: 10) {
                HStack(spacing: 11) {
                    Cover(url: cover, corner: 8).frame(width: 36)
                    VStack(alignment: .leading, spacing: 0) { Text(song?.title ?? tr("Моя волна")).font(.semi(14.5)); Text(song?.artist ?? "MEF").font(.body(12.5)).foregroundStyle(Look.soft) }.lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "pause.fill").font(.system(size: 20))
                }.padding(.leading, 10).padding(.trailing, 20).frame(height: 56).floating(.capsule, flat: Look.raised, touch: false)
                Image(systemName: "heart.fill").font(.system(size: 20)).frame(width: 56, height: 56).floating(.circle, flat: Look.raised, touch: false)
            }.accessibilityHidden(true)
            Spacer(minLength: 34)
            PowerSwitch()
            Text(store.power.about + (store.power == Power.fits ? tr(" Подходит этому iPhone.") : "")).font(.body(15)).foregroundStyle(.white.opacity(0.78)).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
                .id(store.power).transition(.opacity).padding(.top, 12).padding(.bottom, 14)
            PlayButton(title: tr("Готово"), icon: "checkmark", wide: true, run: done)
        }
        .foregroundStyle(.white).padding(.horizontal, 22).padding(.bottom, 10)
        .opacity(here ? 1 : 0).offset(y: here ? 0 : 18)
        .background {
            ZStack {
                Glow(url: cover)
                if !cover.isEmpty, store.silk { SilkView(cover: cover, playing: true, swell: 2.4).transition(.opacity) }
            }.ignoresSafeArea()
        }
        .onAppear { withAnimation(.smooth(duration: 0.7).delay(0.1)) { here = true } }
    }
}
