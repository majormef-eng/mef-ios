import Metal
import os
import SwiftUI

/// What moves by itself: the wave of the first page, the colours behind the player. All of it is drawn on one thread of its own.
/// A page that slides in, a list under a finger never wait for a picture, and a picture never waits for them.
protocol Painter: AnyObject {
    /// one frame, on the thread of the pictures
    func paint(_ drawable: CAMetalDrawable)
}

enum Pictures {
    private static let loop: CFRunLoop = {
        let ready = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var made: CFRunLoop?
        let t = Thread {
            made = CFRunLoopGetCurrent()
            RunLoop.current.add(Port(), forMode: .common)
            ready.signal()
            while true { autoreleasepool { _ = RunLoop.current.run(mode: .default, before: .distantFuture) } }
        }
        t.name = "pictures"
        t.qualityOfService = .userInteractive
        t.start()
        ready.wait()
        return made!
    }()
    static func run(_ work: @escaping () -> Void) { CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue, work); CFRunLoopWakeUp(loop) }
}

final class LivingView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    /// called by the screen's clock, on the thread of the pictures
    private final class Beat: NSObject {
        let layer: CAMetalLayer, painter: Painter
        let on = OSAllocatedUnfairLock(initialState: false)
        init(_ layer: CAMetalLayer, _ painter: Painter) { self.layer = layer; self.painter = painter }
        @objc func tick() {
            guard on.withLock({ $0 }), layer.drawableSize.width > 1 else { return }
            autoreleasepool { if let d = layer.nextDrawable() { painter.paint(d) } }
        }
    }
    let painter: Painter
    var metal: CAMetalLayer { layer as! CAMetalLayer }
    private let part: CGFloat
    private var beat: Beat?, link: CADisplayLink?, watch: [NSObjectProtocol] = [], active = true
    /// how often it is drawn
    var rate: Float = 60 { didSet { if rate != oldValue { pace() } } }
    /// covered by something or scrolled away: it stands still
    var asleep = false { didSet { if asleep != oldValue { turn() } } }

    /// `part` of the screen's resolution
    init(_ device: MTLDevice, _ painter: Painter, part: CGFloat, clear: Bool) {
        self.painter = painter; self.part = part
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = clear ? .clear : .black
        metal.device = device
        metal.pixelFormat = .bgra8Unorm
        metal.isOpaque = !clear
        let b = Beat(metal, painter), l = CADisplayLink(target: b, selector: #selector(Beat.tick))
        beat = b; link = l
        l.isPaused = true
        pace()
        Pictures.run { l.add(to: .current, forMode: .default) }
    }
    required init?(coder: NSCoder) { nil }
    deinit { let l = link; Pictures.run { l?.invalidate() }; watch.forEach(NotificationCenter.default.removeObserver) }
    private func pace() { let l = link, r = rate; Pictures.run { l?.preferredFrameRateRange = CAFrameRateRange(minimum: r / 2, maximum: r, preferred: r) } }
    private func turn() {
        let on = active && !asleep && window != nil, l = link
        beat?.on.withLock { $0 = on }
        Pictures.run { l?.isPaused = !on }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, watch.isEmpty {
            func on(_ name: Notification.Name, _ v: Bool) { watch.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.active = v; self?.turn() } }) }
            on(UIApplication.willResignActiveNotification, false); on(UIApplication.didBecomeActiveNotification, true)
        }
        turn()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let s = traitCollection.displayScale * part, size = CGSize(width: max(1, (bounds.width * s).rounded()), height: max(1, (bounds.height * s).rounded()))
        if metal.drawableSize != size { metal.drawableSize = size }
    }
}
