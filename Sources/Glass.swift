import SwiftUI

/// How much glass there is (Настройки → Оформление). 0: none, the bar at the bottom is our own. 1: the bar, the buttons and frosted
/// windows, as iOS does it. 2: clear glass everywhere, panels too, and the colours of the music under the settings.
/// The states are Apple's own: Glass.identity, .regular, .clear. The view stays the same one, so a change of mind melts.
extension View {
    /// a control that floats over a page
    func floating(_ shape: some Shape, flat: Color = .white.opacity(0.15), level: Int? = nil, touch: Bool = true) -> some View {
        let g = level ?? Store.shared.glass
        return background(g == 0 ? flat : .clear, in: shape).glassEffect(g == 0 ? .identity : g == 1 ? .regular.interactive(touch) : .clear.interactive(touch), in: shape)
    }
    /// a panel that holds things
    func pane(_ radius: CGFloat = 22, tint: Color? = nil) -> some View {
        let clear = Store.shared.glass == 2, shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background { shape.fill(clear ? Color.white.opacity(0.06) : Look.surface).overlay(shape.fill(tint ?? .clear)) }.glassEffect(clear ? .clear : .identity, in: shape)
    }
    /// a capsule to choose from: styles, presets, services
    func chip(_ on: Bool) -> some View {
        foregroundStyle(on ? .black : .white).background(on ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.13)), in: .capsule)
            .overlay { if !on, Store.shared.glass == 2 { Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.06), .white.opacity(0.2)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7) } }
    }
    /// the quiet button and the main one
    @ViewBuilder func soft() -> some View { if Store.shared.glass == 2 { buttonStyle(.glass(.clear)) } else if Store.shared.glass == 1 { buttonStyle(.glass) } else { buttonStyle(Flat(main: false)) } }
    /// under a page without a cover of its own: the colours of what plays, once everything is clear glass
    func under() -> some View { background { Under().ignoresSafeArea() } }
    func main() -> some View { buttonStyle(Flat(main: true)) }
    /// what is behind the rows of a system list, and behind a sheet
    func rowBack() -> some View { listRowBackground(Color.white.opacity(0.11)) }
    /// Glass is the ground iOS itself gives to a sheet that is not at its full height: see `tall`.
    @ViewBuilder func sheetBack() -> some View {
        let page = scrollContentBackground(.hidden).tint(Store.shared.accent)
        switch Store.shared.glass {
        case 2: page
        case 1: page.presentationBackground(.thickMaterial)
        default: page.presentationBackground(Color(hex: 0x121213))
        }
    }
    /// the page goes under the clock and the title: they get their ground once the picture has left
    func shade(_ color: Color, after: CGFloat, cover: String? = nil) -> some View { modifier(Shade(color: color, after: after, cover: cover)) }
    /// short messages, on top of whatever is open
    func toasts() -> some View { modifier(Toasts()) }
    /// the first screen arrives as a whole, one part a moment after another; everything else is simply there
    func cascade(_ index: Int) -> some View { modifier(Cascade(index: index)) }
}

extension PresentationDetent {
    /// The highest a sheet goes. At `large` iOS lays something opaque under it and the glass is gone; a little lower it stays.
    static let tall = PresentationDetent.fraction(0.98)
}

private struct Under: View {
    private let store = Store.shared
    var body: some View {
        let cover = Player.shared.track?.cover ?? store.history.first?.cover ?? store.likes.first?.cover ?? store.chart.first?.cover ?? ""
        ZStack { Look.canvas; if store.glass == 2, !cover.isEmpty { Glow(url: cover).opacity(0.6).transition(.opacity) } }.animation(.easeInOut(duration: 0.4), value: store.glass)
    }
}

/// The field to search with, at the top of its page; the lists go under it.
struct Seeker: View {
    @Binding var text: String
    let hint: String
    @FocusState private var typing: Bool
    var body: some View {
        let field = HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).accessibilityHidden(true)
            TextField(hint, text: $text, prompt: Text(hint).foregroundStyle(.white.opacity(0.6))).font(.body(17)).foregroundStyle(.white).focused($typing).submitLabel(.search).autocorrectionDisabled()
            // its place is always there: the words in the field do not move when it comes
            Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(.white.opacity(0.6)).frame(width: 30, height: 44).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel(tr("Стереть")).opacity(text.isEmpty ? 0 : 1).disabled(text.isEmpty).animation(.easeOut(duration: 0.15), value: text.isEmpty)
        }.padding(.leading, 16).padding(.trailing, 9).frame(height: 48).contentShape(.capsule).onTapGesture { typing = true }
        field.floating(.capsule, flat: Look.raised)
            .padding(.horizontal, Look.side).padding(.top, 4).padding(.bottom, 8)
    }
}

/// A round button that floats over a page.
struct Round: View {
    let icon: String, name: String
    var side: CGFloat = 48
    var on = false
    let run: () -> Void
    var body: some View {
        Button(action: run) { Round.face(icon, side, on) }.buttonStyle(Press(0.9)).accessibilityLabel(name)
    }
    static func face(_ icon: String, _ side: CGFloat, _ on: Bool = false) -> some View {
        Image(systemName: icon).font(.system(size: side * 0.4, weight: .semibold)).foregroundStyle(on ? Store.shared.accent : .white).contentTransition(.symbolEffect(.replace)).frame(width: side, height: side).contentShape(.circle).floating(.circle)
    }
}

/// The white button that starts the music.
struct PlayButton: View {
    var title = tr("Слушать"), icon = "play.fill"
    var wide = false
    let run: () -> Void
    var body: some View {
        Button(action: run) {
            HStack(spacing: 8) { Image(systemName: icon).font(.system(size: 17)).contentTransition(.symbolEffect(.replace)); Text(title).font(.semi(17)).contentTransition(.opacity) }
                .foregroundStyle(.black).padding(.horizontal, 22).frame(maxWidth: wide ? .infinity : nil).frame(height: 48).background(.white, in: .capsule).contentShape(.capsule)
        }.buttonStyle(Press()).animation(.smooth(duration: 0.25), value: title)
    }
}

/// The one main button of a page: round and white, on the right, always in the same place.
struct PlayRound: View {
    var on = false
    var side: CGFloat = 58
    let run: () -> Void
    var body: some View {
        Button(action: run) {
            Image(systemName: on ? "pause.fill" : "play.fill").font(.system(size: side * 0.4)).foregroundStyle(.black).contentTransition(.symbolEffect(.replace.downUp)).offset(x: on ? 0 : side * 0.03)
                .frame(width: side, height: side).background(.white, in: .circle).contentShape(.circle)
        }.buttonStyle(Press(0.9)).sensoryFeedback(.impact(weight: .medium), trigger: on).accessibilityLabel(on ? tr("Пауза") : tr("Слушать"))
    }
}
/// A quiet sign beside it.
struct Sign: View {
    let icon: String, name: String
    var on = false
    let run: () -> Void
    var body: some View {
        Button(action: run) { Image(systemName: icon).font(.system(size: 22, weight: .regular)).foregroundStyle(on ? Store.shared.accent : .white.opacity(0.82)).contentTransition(.symbolEffect(.replace)).frame(width: 46, height: 48).contentShape(.rect) }.buttonStyle(Press(0.86)).accessibilityLabel(name)
    }
}

struct Flat: ButtonStyle {
    var main: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(.horizontal, 12).padding(.vertical, 7)
            .background(main ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.13)), in: .capsule)
            .opacity(enabled ? 1 : 0.45).brightness(configuration.isPressed ? 0.06 : 0)
            .scaleEffect(configuration.isPressed ? 0.95 : 1).animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

/// A finger lies on it. The covers inside use this moment: what the page behind them needs is made before it opens.
private struct HeldKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var held: Bool { get { self[HeldKey.self] } set { self[HeldKey.self] = newValue } } }

/// Everything that is pressed sinks under the finger by about the same few points, so a small sign shrinks more than a card,
/// and comes back with a little spring.
struct Press: ButtonStyle {
    var to: CGFloat = 0.96
    init(_ to: CGFloat = 0.96) { self.to = to }
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isPressed
        configuration.label.environment(\.held, on).scaleEffect(on ? to : 1).opacity(on ? 0.8 : 1).animation(.spring(duration: on ? 0.13 : 0.42, bounce: on ? 0 : 0.38), value: on)
    }
}

private struct Shade: ViewModifier {
    var color: Color, after: CGFloat, cover: String?
    @State private var passed = false
    func body(content: Content) -> some View {
        // the bar draws nothing of its own, not even in its first moment
        content.scrollEdgeEffectHidden(true, for: .top).toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .onScrollGeometryChange(for: Bool.self) { [after] in $0.contentOffset.y > after } action: { _, v in withAnimation(.easeOut(duration: 0.22)) { passed = v } }
            .overlay(alignment: .top) {
                if let cover {
                    // the same colours that lie behind the page: its rows go out into them, not into something dark
                    GeometryReader { g in
                        Glow(url: cover).frame(width: g.size.width, height: g.size.height).frame(height: 136, alignment: .top).clipped()
                            .mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.94), location: 0.62), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                    }.ignoresSafeArea().opacity(passed ? 1 : 0).allowsHitTesting(false)
                } else {
                    LinearGradient(stops: [.init(color: color.opacity(0.96), location: 0), .init(color: color.opacity(0.86), location: 0.62), .init(color: color.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 136).ignoresSafeArea(edges: .top).opacity(passed ? 1 : 0).allowsHitTesting(false)
                }
            }
    }
}
private struct Toasts: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            let text = Store.shared.toast
            ZStack {
                if let text {
                    let label = HStack(spacing: 14) {
                        Text(text).font(.semi(14)).foregroundStyle(Look.text).multilineTextAlignment(.center)
                        if let act = Store.shared.toastAct { Button { Store.shared.toast = nil; act.run() } label: { Text(act.name).font(.bold(14)).foregroundStyle(Store.shared.accent).padding(.vertical, 6).contentShape(.rect) }.buttonStyle(Press()) }
                    }.padding(.horizontal, 18).padding(.vertical, Store.shared.toastAct == nil ? 11 : 5)
                    label.floating(.capsule, flat: Look.raised, touch: false)
                        .padding(.horizontal, 24).padding(.top, 6).transition(.move(edge: .top).combined(with: .opacity))
                }
            }.animation(.spring(duration: 0.4), value: text)
        }
    }
}

// ---------- the cascade

private struct BornKey: EnvironmentKey { static let defaultValue = Date.distantPast }
extension EnvironmentValues { var born: Date { get { self[BornKey.self] } set { self[BornKey.self] = newValue } } }
/// Remembers when its content opened: `cascade` counts from there.
struct Fresh<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var born = Date.now
    var body: some View { content.environment(\.born, born) }
}
private struct Cascade: ViewModifier {
    var index: Int
    @Environment(\.born) private var born
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = false
    func body(content: Content) -> some View {
        content.opacity(shown ? 1 : 0).offset(y: shown ? 0 : 16)
            .onAppear {
                guard !shown else { return }
                if still || Economy.shared.calm || Date.now.timeIntervalSince(born) > 0.7 { shown = true }
                else { withAnimation(.smooth(duration: 0.55).delay(Double(min(index, 8)) * 0.05)) { shown = true } }
            }
    }
}

/// A group of rows on one panel, with a title above and a note below.
struct Pane<Content: View>: View {
    var title = ""
    var note = ""
    /// where the lines between the rows begin
    var inset: CGFloat = 16
    @ViewBuilder let content: Content
    init(_ title: String = "", note: String = "", inset: CGFloat = 16, @ViewBuilder content: () -> Content) { self.title = title; self.note = note; self.inset = inset; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !title.isEmpty { Text(title).font(.bold(20)).tracking(-0.2).foregroundStyle(Look.text).accessibilityAddTraits(.isHeader) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row.frame(maxWidth: .infinity, minHeight: 36, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8)
                        if row.id != rows.last?.id { Rectangle().fill(Look.line).frame(height: 0.5).padding(.leading, inset) }
                    }
                }
            }.pane()
            if !note.isEmpty { Text(note).font(.body(13)).foregroundStyle(Look.dim).padding(.horizontal, 4) }
        }
    }
}
