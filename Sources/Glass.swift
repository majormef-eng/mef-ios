import SwiftUI

/// How much glass there is: 0 none, 1 the buttons, 2 the buttons and the windows that slide in (Настройки → Оформление).
/// Lists and panels are never glass: what is read stays calm.
extension View {
    /// a panel that holds things
    func pane(_ radius: CGFloat = 22, tint: Color? = nil) -> some View {
        background { RoundedRectangle(cornerRadius: radius).fill(Look.surface).overlay(RoundedRectangle(cornerRadius: radius).fill(tint ?? .clear)) }
    }
    /// a capsule to choose from: styles, presets, services
    func chip(_ on: Bool) -> some View { foregroundStyle(on ? .black : .white).background(on ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.13)), in: .capsule) }
    /// the quiet button and the main one
    @ViewBuilder func soft() -> some View { if Store.shared.glass > 0 { buttonStyle(.glass) } else { buttonStyle(Flat(main: false)) } }
    func main() -> some View { buttonStyle(Flat(main: true)) }
    /// what is behind the rows of a system list, and behind a sheet
    func rowBack() -> some View { listRowBackground(Color.white.opacity(0.11)) }
    /// Glass is the ground iOS itself gives to a sheet that is not at its full height: see `tall`.
    @ViewBuilder func sheetBack() -> some View {
        #if targetEnvironment(simulator)
        if Tour.words.ground == 1 { scrollContentBackground(.hidden).presentationBackground { Color.clear.glassEffect(.regular, in: .rect).ignoresSafeArea() } }
        else if Store.shared.glass == 2 { scrollContentBackground(.hidden) } else { scrollContentBackground(.hidden).presentationBackground(Color(hex: 0x121213)) }
        #else
        if Store.shared.glass == 2 { scrollContentBackground(.hidden) } else { scrollContentBackground(.hidden).presentationBackground(Color(hex: 0x121213)) }
        #endif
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
    @MainActor static var tall: PresentationDetent {
        #if targetEnvironment(simulator)
        if Tour.words.ground == 2 { return .fraction(0.98) }
        #endif
        return .fraction(0.93)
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
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(.white.opacity(0.6)).frame(width: 30, height: 44).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel("Стереть") }
        }.padding(.leading, 16).padding(.trailing, text.isEmpty ? 16 : 9).frame(height: 48).contentShape(.capsule).onTapGesture { typing = true }
        Group { if Store.shared.glass > 0 { field.glassEffect(.regular.interactive(), in: .capsule) } else { field.background(Look.raised, in: .capsule) } }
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
        Button(action: run) { Round.face(icon, side, on) }.buttonStyle(Press()).accessibilityLabel(name)
    }
    @ViewBuilder static func face(_ icon: String, _ side: CGFloat, _ on: Bool = false) -> some View {
        let i = Image(systemName: icon).font(.system(size: side * 0.4, weight: .semibold)).foregroundStyle(on ? Store.shared.accent : .white).contentTransition(.symbolEffect(.replace)).frame(width: side, height: side).contentShape(.circle)
        if Store.shared.glass > 0 { i.glassEffect(.regular.interactive(), in: .circle) } else { i.background(.white.opacity(0.15), in: .circle) }
    }
}

/// The white button that starts the music.
struct PlayButton: View {
    var title = "Слушать", icon = "play.fill"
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
        }.buttonStyle(Press()).sensoryFeedback(.impact(weight: .medium), trigger: on).accessibilityLabel(on ? "Пауза" : "Слушать")
    }
}
/// A quiet sign beside it.
struct Sign: View {
    let icon: String, name: String
    var on = false
    let run: () -> Void
    var body: some View {
        Button(action: run) { Image(systemName: icon).font(.system(size: 22, weight: .regular)).foregroundStyle(on ? Store.shared.accent : .white.opacity(0.82)).contentTransition(.symbolEffect(.replace)).frame(width: 46, height: 48).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel(name)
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

/// Everything that is pressed sinks a little under the finger and lights up.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).opacity(configuration.isPressed ? 0.78 : 1)
            .animation(.spring(duration: configuration.isPressed ? 0.16 : 0.36, bounce: configuration.isPressed ? 0 : 0.3), value: configuration.isPressed)
    }
}

private struct Shade: ViewModifier {
    var color: Color, after: CGFloat, cover: String?
    @State private var passed = false
    func body(content: Content) -> some View {
        content.scrollEdgeEffectHidden(true, for: .top)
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
                    let label = Text(text).font(.semi(14)).foregroundStyle(Look.text).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 11)
                    Group { if Store.shared.glass > 0 { label.glassEffect(.regular, in: .capsule) } else { label.background(Look.raised, in: .capsule) } }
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
