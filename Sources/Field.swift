import MetalKit
import SwiftUI

/// The layout of Field.metal's FieldUniforms.
private struct FieldUniforms {
    var brand = SIMD4<Float>(), size = SIMD2<Float>()
    var time: Float = 0, bass: Float = 0, kick: Float = 0, play: Float = 0, blend: Float = 1, snow: Float = 0, hero: Float = 0, sea: Float = 0
    var from: Int32 = 2, to: Int32 = 2
}

/// The look of "Моя волна": lights that are an ocean, a planet, a tree… and fly from one into another when you choose.
struct FieldView: View {
    var mode: Int
    var playing: Bool
    /// stands behind the title of the home page: a figure moves to the side
    var hero = false
    var snow = false
    var body: some View { Field(mode: mode, playing: playing, hero: hero, snow: snow && !Economy.shared.noSnow, tint: Store.shared.accent, covered: Router.shared.player).accessibilityHidden(true) }
}

private struct Field: UIViewRepresentable {
    var mode: Int, playing: Bool, hero: Bool, snow: Bool, tint: Color, covered: Bool
    func makeCoordinator() -> FieldRenderer? { MTLCreateSystemDefaultDevice().flatMap { FieldRenderer($0) } }
    func makeUIView(context: Context) -> MTKView {
        let v = Still(frame: .zero, device: context.coordinator?.device)
        v.part = 0.8
        v.delegate = context.coordinator
        v.colorPixelFormat = .bgra8Unorm
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        v.autoResizeDrawable = false
        v.isUserInteractionEnabled = false
        v.backgroundColor = .black
        return v
    }
    func updateUIView(_ v: MTKView, context: Context) {
        v.preferredFramesPerSecond = Economy.shared.frames || UIAccessibility.isReduceMotionEnabled ? 30 : 60
        (v as? Still)?.asleep = covered
        guard let r = context.coordinator else { return }
        let c = tint.resolve(in: EnvironmentValues())
        r.brand = [c.red, c.green, c.blue, 1]
        r.playing = playing; r.hero = hero; r.snow = snow
        r.show(mode)
    }
}

/// A picture that moves only while somebody can see it, at a part of the screen's resolution.
final class Still: MTKView {
    var part = 0.6
    /// covered by something: it stands still
    var asleep = false { didSet { if asleep != oldValue { isPaused = asleep || window == nil } } }
    private var watch: [NSObjectProtocol] = []
    override func didMoveToWindow() {
        super.didMoveToWindow()
        isPaused = window == nil || asleep
        watch.forEach(NotificationCenter.default.removeObserver)
        watch = window == nil ? [] : [
            NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.isPaused = true } },
            NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.isPaused = self?.asleep ?? true } },
        ]
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let s = contentScaleFactor * part, size = CGSize(width: max(1, bounds.width * s), height: max(1, bounds.height * s))
        if drawableSize != size { drawableSize = size }
    }
    /// nobody looks at a picture that has been scrolled away or covered
    var seen: Bool {
        guard let window else { return false }
        return convert(bounds, to: window).intersects(window.bounds)
    }
}

@MainActor private final class FieldRenderer: NSObject, MTKViewDelegate {
    static let lights = 16000, flakes = 260
    let device: MTLDevice
    var brand = SIMD4<Float>(1, 0.62, 0.81, 1), playing = false, hero = false, snow = false
    private let line: MTLCommandQueue, points: MTLRenderPipelineState, ocean: MTLRenderPipelineState
    private var from = -1, to = -1, changed = 0.0
    private var last = 0.0, clock = 6.0, pace = 0.5, bass = 0.0, kick = 0.0

    init?(_ device: MTLDevice) {
        guard let line = device.makeCommandQueue(), let lib = device.makeDefaultLibrary() else { return nil }
        func make(_ v: String, _ f: String) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: v)
            d.fragmentFunction = lib.makeFunction(name: f)
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm
            c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .one
            do { return try device.makeRenderPipelineState(descriptor: d) } catch { Log.add("field \(f): \(error.localizedDescription)"); return nil }
        }
        guard let points = make("fieldVertex", "fieldFragment"), let ocean = make("wholeVertex", "oceanFragment") else { return nil }
        self.device = device; self.line = line; self.points = points; self.ocean = ocean
    }
    func show(_ mode: Int) {
        guard mode != to else { return }
        from = to < 0 ? mode : to
        // the first figure is simply there
        changed = to < 0 ? 0 : CACurrentMediaTime()
        to = mode
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard (view as? Still)?.seen != false, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable, let buffer = line.makeCommandBuffer(), let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime(), dt = min(0.1, max(0, now - last)), l = playing ? Pulse.now : Pulse.Level()
        last = now
        // the music speeds the clock up and slows it down, it never jumps
        pace += ((playing ? 1 : 0.42) - pace) * (1 - exp(-dt / 0.8))
        clock += dt * pace
        bass += (Double(l.bass) - bass) * (1 - exp(-dt / 0.09))
        kick += (Double(l.kick) - kick) * (1 - exp(-dt / (Double(l.kick) > kick ? 0.03 : 0.16)))
        let blend = Float(min(1, (now - changed) / 1.5))
        var u = FieldUniforms(brand: brand, size: [Float(view.drawableSize.width), Float(view.drawableSize.height)], time: Float(clock), bass: Float(bass), kick: Float(kick),
                              play: Float((pace - 0.42) / 0.58), blend: blend, snow: snow ? 1 : 0, hero: hero ? 1 : 0)
        u.from = Int32(from); u.to = Int32(to)
        u.sea = to == 2 ? (from == 2 ? 1 : max(0, blend * 2 - 1)) : from == 2 ? max(0, 1 - blend * 3) : 0
        let size = MemoryLayout<FieldUniforms>.stride
        if u.sea > 0 {
            e.setRenderPipelineState(ocean)
            e.setFragmentBytes(&u, length: size, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        e.setRenderPipelineState(points)
        e.setVertexBytes(&u, length: size, index: 0)
        if to != 2 || blend < 1 { e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: FieldRenderer.lights) }
        if snow { e.drawPrimitives(type: .point, vertexStart: FieldRenderer.lights, vertexCount: FieldRenderer.flakes) }
        e.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}
