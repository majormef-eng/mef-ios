import SwiftUI

/// The player waits below the screen, already drawn, and comes up in one movement. A finger draws it down again: it
/// follows the hand and either falls or returns. Nothing is built while it moves.
struct Curtain: View {
    private let router = Router.shared
    private let player = Player.shared
    @State private var built = false
    @State private var up = false
    @State private var moving = false
    var body: some View {
        GeometryReader { g in
            let top = g.safeAreaInsets.top, bottom = g.safeAreaInsets.bottom, tall = g.size.height + top + bottom, wide = g.size.width
            ZStack(alignment: .top) {
                Color.black.opacity(up ? 0.6 * Double(1 - router.pull / max(1, tall)) : 0).allowsHitTesting(false)
                if built, player.track != nil {
                    PlayerView(top: top, bottom: bottom)
                        .frame(width: wide, height: tall)
                        // one body: what changes in it on the way (the time of the song) does not run ahead of the rest
                        .geometryGroup()
                        .clipShape(.rect(cornerRadius: moving || router.pull > 0 ? 50 : 0, style: .continuous))
                        .offset(y: up ? router.pull : tall + 20)
                        .allowsHitTesting(up).accessibilityHidden(!up)
                }
            }.frame(width: wide, height: tall).ignoresSafeArea()
        }
        // built while nothing else happens: the first touch finds it ready
        .task { try? await Task.sleep(for: .seconds(1.6)); built = true }
        .onChange(of: router.player) { _, on in
            built = true
            moving = true
            router.covered = false
            router.hush(on ? 520 : 400)
            let way: Animation? = router.instant ? nil : on ? .spring(duration: 0.46, bounce: 0) : .interpolatingSpring(mass: 1, stiffness: 270, damping: 32, initialVelocity: router.fall)
            withAnimation(way) { up = on; if on { router.pull = 0 } } completion: {
                if up == router.player { moving = false; router.covered = up }
                if !up { router.pull = 0 }
            }
            router.instant = false; router.fall = 0
        }
    }
}

/// The finger that draws the player down. It begins only downwards, and only where nothing else is scrolled.
struct PullDown: UIGestureRecognizerRepresentable {
    /// how far from the top it may begin
    var zone: CGFloat
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let p = UIPanGestureRecognizer()
        p.maximumNumberOfTouches = 1
        p.delegate = context.coordinator
        return p
    }
    func updateUIGestureRecognizer(_ r: UIPanGestureRecognizer, context: Context) { context.coordinator.zone = zone }
    func handleUIGestureRecognizerAction(_ r: UIPanGestureRecognizer, context: Context) {
        let router = Router.shared, y = r.translation(in: r.view).y, v = r.velocity(in: r.view).y, tall = r.view?.bounds.height ?? 800
        switch r.state {
        case .began, .changed:
            if router.covered { router.covered = false }
            router.pull = max(0, y)
        case .ended where y > 40 && (y > tall * 0.22 || v > 700):
            router.fall = Double(min(30, max(0, v / max(60, tall - y))))
            router.player = false
        default: withAnimation(.spring(duration: 0.4, bounce: 0.12)) { router.pull = 0 } completion: { if router.player, router.pull == 0 { router.covered = true } }
        }
    }
    final class Judge: NSObject, UIGestureRecognizerDelegate {
        var zone: CGFloat = .infinity
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer, let view = p.view else { return false }
            let v = p.velocity(in: view)
            return v.y > 0 && v.y > abs(v.x) * 1.1 && p.location(in: view).y < zone
        }
    }
}
