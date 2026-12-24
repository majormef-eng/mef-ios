import SwiftUI

/// How much glass there is: 0 none, 1 only the buttons, 2 everything (Настройки → Оформление).
extension View {
    /// a panel that holds things: a solid sheet, or the system's Liquid Glass
    @ViewBuilder func pane(_ radius: CGFloat = 24, tint: Color? = nil, touch: Bool = false) -> some View {
        if Store.shared.glass == 2 { glassEffect(Glass.regular.tint(tint).interactive(touch), in: .rect(cornerRadius: radius)) }
        else { background { RoundedRectangle(cornerRadius: radius).fill(Look.surface).overlay(RoundedRectangle(cornerRadius: radius).fill(tint ?? .clear)) } }
    }
    /// a light pane for things there are many of: the look of glass for the price of a flat fill, so lists stay smooth
    func sheet(_ radius: CGFloat = 16, tint: Color? = nil) -> some View { modifier(LightPane(radius: radius, tint: tint)) }
    /// one line for every edge: panels stand 20 points from the side, bare rows reach a little further so their covers stand there
    func rowEdge() -> some View { padding(.horizontal, Store.shared.glass == 2 ? 20 : 10) }
    /// a capsule to choose from: styles, presets, services
    @ViewBuilder func chip(_ on: Bool, _ color: Color? = nil) -> some View {
        let fill = color ?? Store.shared.accent
        if Store.shared.glass == 2 { glassEffect(on ? Glass.regular.tint(fill.opacity(color == nil ? 1 : 0.45)).interactive() : Glass.regular.interactive(), in: .capsule) }
        else { background(on ? fill.opacity(color == nil ? 1 : 0.28) : Look.raised, in: .capsule) }
    }
    /// the quiet button and the main one
    @ViewBuilder func soft() -> some View { if Store.shared.glass > 0 { buttonStyle(.glass) } else { buttonStyle(Flat(main: false)) } }
    @ViewBuilder func main() -> some View { if Store.shared.glass > 0 { buttonStyle(.glassProminent) } else { buttonStyle(Flat(main: true)) } }
    /// what is behind the rows of a system list, and behind a sheet
    @ViewBuilder func rowBack() -> some View { listRowBackground(Store.shared.glass == 2 ? Color.white.opacity(0.07) : Look.surface) }
    @ViewBuilder func sheetBack() -> some View { if Store.shared.glass == 2 { presentationBackground { ZStack { Rectangle().fill(.ultraThinMaterial); Look.canvas.opacity(0.5); LinearGradient(colors: [Store.shared.accent.opacity(0.14), .clear], startPoint: .top, endPoint: .center) } } } else { presentationBackground(Look.surface) } }
    /// short messages, on top of whatever is open
    func toasts() -> some View { modifier(Toasts()) }
    /// things arrive one after another when a page opens; what comes later by scrolling is simply there
    func cascade(_ index: Int) -> some View { modifier(Cascade(index: index)) }
}

private struct LightPane: ViewModifier {
    var radius: CGFloat, tint: Color?
    func body(content: Content) -> some View {
        content.background {
            if Store.shared.glass == 2 {
                RoundedRectangle(cornerRadius: radius).fill(.white.opacity(0.055))
                    .overlay { RoundedRectangle(cornerRadius: radius).fill(tint ?? .clear) }
                    .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.03), .white.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.7) }
            } else if let tint { RoundedRectangle(cornerRadius: radius).fill(tint) }
        }
    }
}

struct Flat: ButtonStyle {
    var main: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(.horizontal, 12).padding(.vertical, 7)
            .background(main ? AnyShapeStyle(Store.shared.accent) : AnyShapeStyle(Look.raised), in: .capsule)
            .opacity(enabled ? 1 : 0.45).brightness(configuration.isPressed ? 0.06 : 0)
            .scaleEffect(configuration.isPressed ? 0.95 : 1).animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

/// Everything that is pressed sinks a little under the finger and lights up.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.955 : 1).brightness(configuration.isPressed ? 0.05 : 0)
            .animation(.spring(duration: 0.28, bounce: 0.32), value: configuration.isPressed)
    }
}

private struct Toasts: ViewModifier {
    func body(content: Content) -> some View {
        let text = Store.shared.toast
        content.overlay(alignment: .top) {
            if let text {
                let label = Text(text).font(.semi(14)).foregroundStyle(Look.text).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 11)
                Group { if Store.shared.glass > 0 { label.glassEffect(.regular, in: .capsule) } else { label.background(Look.raised, in: .capsule) } }
                    .padding(.horizontal, 24).padding(.top, 6).transition(.move(edge: .top).combined(with: .opacity))
            }
        }.animation(.spring(duration: 0.4), value: text)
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
        content.opacity(shown ? 1 : 0).offset(y: shown ? 0 : 22).scaleEffect(shown ? 1 : 0.97)
            .onAppear {
                guard !shown else { return }
                if still || Economy.shared.calm || Date.now.timeIntervalSince(born) > 0.7 { shown = true }
                else { withAnimation(.spring(duration: 0.5, bounce: 0.18).delay(Double(min(index, 12)) * 0.035)) { shown = true } }
            }
    }
}

/// A group of rows on one panel, with a title above and a note below.
struct Pane<Content: View>: View {
    var title = ""
    var note = ""
    @ViewBuilder let content: Content
    init(_ title: String = "", note: String = "", @ViewBuilder content: () -> Content) { self.title = title; self.note = note; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).font(.semi(14)).foregroundStyle(Look.soft).padding(.leading, 16).accessibilityAddTraits(.isHeader) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row.frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 7)
                        if row.id != rows.last?.id { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.5).padding(.leading, 16) }
                    }
                }
            }.pane()
            if !note.isEmpty { Text(note).font(.body(13)).foregroundStyle(Look.dim).padding(.horizontal, 16) }
        }
    }
}

/// The cover as soft light behind a page.
struct Backdrop: View {
    let url: String
    var dim = 0.34
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            Look.canvas
            if let image { Image(uiImage: image).resizable().interpolation(.high).scaledToFill().transition(.opacity).id(url) }
            Look.canvas.opacity(dim)
        }
        .clipped()
        .task(id: url) { let new = await Images.shared.backdrop(url); withAnimation(.easeInOut(duration: 0.8)) { image = new } }
        .accessibilityHidden(true)
    }
}
