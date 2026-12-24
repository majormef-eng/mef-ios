import MetalKit
import SwiftUI

/// The layout of Scene.metal's Uniforms.
private struct Uniforms {
    var proj = matrix_identity_float4x4, view = matrix_identity_float4x4
    var tint = SIMD4<Float>(), brand = SIMD4<Float>(), tint2 = SIMD4<Float>(), shockDir = SIMD4<Float>(0, 1, 0, 0)
    var time: Float = 0, bass: Float = 0, mid: Float = 0, high: Float = 0, kick: Float = 0, scale: Float = 1
    var shell: Float = 1, shock: Float = 1, aspect: Float = 1, bloom: Float = 1, aberration: Float = 0, flash: Float = 0
    var bands0 = SIMD16<Float>(), bands1 = SIMD16<Float>()
}

/// 3D to the music, behind the tabs. Stops when nobody sees it.
struct SceneView: UIViewRepresentable {
    var tint: Color
    var brand: Color
    func makeCoordinator() -> SceneRenderer? { MTLCreateSystemDefaultDevice().flatMap { SceneRenderer($0) } }
    func makeUIView(context: Context) -> MTKView {
        let v = Still(frame: .zero, device: context.coordinator?.device)
        v.delegate = context.coordinator
        v.colorPixelFormat = .bgra8Unorm
        v.preferredFramesPerSecond = 60
        v.autoResizeDrawable = false
        v.isUserInteractionEnabled = false
        v.backgroundColor = UIColor(Look.canvas)
        return v
    }
    func updateUIView(_ v: MTKView, context: Context) {
        v.preferredFramesPerSecond = Economy.shared.frames ? 30 : 60
        context.coordinator?.tint = v.rgb(tint)
        context.coordinator?.brand = v.rgb(brand)
    }
    private final class Still: MTKView {
        private var watch: [NSObjectProtocol] = []
        override func didMoveToWindow() {
            super.didMoveToWindow()
            isPaused = window == nil
            watch.forEach(NotificationCenter.default.removeObserver)
            watch = window == nil ? [] : [
                NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.isPaused = true } },
                NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.isPaused = false } },
            ]
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            // the points and the bloom look the same at a lower resolution and cost far less
            let s = contentScaleFactor * 0.6
            drawableSize = CGSize(width: max(1, bounds.width * s), height: max(1, bounds.height * s))
        }
    }
}
private extension UIView {
    func rgb(_ c: Color) -> SIMD4<Float> { let r = c.resolve(in: EnvironmentValues()); return [r.red, r.green, r.blue, 1] }
}

@MainActor final class SceneRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    var tint = SIMD4<Float>(0.3, 0.2, 0.3, 1), brand = SIMD4<Float>(1, 0.62, 0.81, 1)
    private let line: MTLCommandQueue
    private let back, cloud, bars, bright, blur, last: MTLRenderPipelineState
    private let points, dust: MTLBuffer
    private var scene: MTLTexture?, a: MTLTexture?, b: MTLTexture?
    private let born = CACurrentMediaTime()
    private var u = Uniforms()
    private var shockAt: Float = -10
    private var lastKick: Float = 0

    init?(_ device: MTLDevice) {
        guard let line = device.makeCommandQueue(), let lib = device.makeDefaultLibrary() else { return nil }
        func make(_ v: String, _ f: String, _ format: MTLPixelFormat = .bgra8Unorm, add: MTLBlendFactor? = nil) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: v)
            d.fragmentFunction = lib.makeFunction(name: f)
            let c = d.colorAttachments[0]!
            c.pixelFormat = format
            if let add { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = add; c.destinationAlphaBlendFactor = add }
            do { return try device.makeRenderPipelineState(descriptor: d) } catch { Log.add("3d \(f): \(error.localizedDescription)"); return nil }
        }
        guard let back = make("quadVertex", "backFragment"), let cloud = make("cloudVertex", "dotFragment", add: .one), let bars = make("barVertex", "barFragment", add: .oneMinusSourceAlpha),
              let bright = make("quadVertex", "brightFragment"), let blur = make("quadVertex", "blurFragment"), let last = make("quadVertex", "finalFragment", .bgra8Unorm) else { return nil }
        let golden = Float.pi * (3 - Float(5).squareRoot())
        let planet: [Float] = (0..<8000).flatMap { i -> [Float] in
            let y = 1 - Float(i) / 7999 * 2, r = max(0, 1 - y * y).squareRoot(), t = golden * Float(i)
            return [cos(t) * r, y, sin(t) * r, .random(in: 0...1)]
        }
        let specks: [Float] = (0..<1200).flatMap { _ -> [Float] in let d = SceneRenderer.direction(); return [d.x, d.y, d.z, .random(in: 0...0.35)] }
        guard let points = device.makeBuffer(bytes: planet, length: planet.count * 4), let dust = device.makeBuffer(bytes: specks, length: specks.count * 4) else { return nil }
        self.device = device; self.line = line
        self.back = back; self.cloud = cloud; self.bars = bars; self.bright = bright; self.blur = blur; self.last = last
        self.points = points; self.dust = dust
    }
    nonisolated private static func direction() -> SIMD4<Float> {
        let y = Float.random(in: -1...1), t = Float.random(in: 0...(2 * .pi)), s = (1 - y * y).squareRoot()
        return [cos(t) * s, y, sin(t) * s, 0]
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        func texture(_ part: CGFloat) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: max(1, Int(size.width / part)), height: max(1, Int(size.height / part)), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        scene = texture(1); a = texture(4); b = texture(4)
        u.aspect = Float(size.width / max(1, size.height)); u.scale = Float(size.height) / 900
    }

    func draw(in view: MTKView) {
        guard let scene, let a, let b, let drawable = view.currentDrawable, let buffer = line.makeCommandBuffer() else { return }
        let t = Float(CACurrentMediaTime() - born), l = Pulse.now
        if l.kick > 0.9, lastKick <= 0.9 { shockAt = t; u.shockDir = SceneRenderer.direction() }
        lastKick = l.kick
        let shock = min(1, max(0, (t - shockAt) / 1.1))
        u.time = t; u.bass = l.bass; u.mid = l.mid; u.high = l.high; u.kick = l.kick
        for i in 0..<16 { u.bands0[i] = l.bands[i]; u.bands1[i] = l.bands[16 + i] }
        u.tint = tint; u.brand = brand; u.tint2 = simd_min(tint * 2.2 + 0.1, SIMD4(repeating: 1))
        u.bloom = 0.5 + l.bass * 0.6 + l.kick * 0.5; u.aberration = 0.004 + l.kick * 0.018; u.flash = l.kick
        // a slow orbit, punched in by every kick
        let distance = 6 - l.kick * 0.5 - l.bass * 0.25, orbit = t * 0.1, shake = l.kick * 0.035
        u.view = look(from: [sin(orbit) * distance + shake * sin(t * 61), 0.55 + sin(t * 0.21) * 0.25, cos(orbit) * distance], to: [0, 0.05 + shake * cos(t * 53), 0])
        u.proj = lens((50 - l.kick * 7) * .pi / 180, u.aspect)

        func pass(_ target: MTLTexture, _ run: (MTLRenderCommandEncoder) -> Void) {
            let d = MTLRenderPassDescriptor()
            d.colorAttachments[0].texture = target; d.colorAttachments[0].loadAction = .dontCare; d.colorAttachments[0].storeAction = .store
            guard let e = buffer.makeRenderCommandEncoder(descriptor: d) else { return }
            run(e)
            e.endEncoding()
        }
        func set(_ e: MTLRenderCommandEncoder, _ u: Uniforms) {
            withUnsafeBytes(of: u) { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 0); e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
        }
        pass(scene) { e in
            set(e, u)
            e.setRenderPipelineState(back); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            var planet = u; planet.shell = 1; planet.shock = shock
            set(e, planet)
            e.setRenderPipelineState(cloud); e.setVertexBuffer(points, offset: 0, index: 1); e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 8000)
            var far = u; far.shell = 3.4; far.bass *= 0.35; far.shock = 1
            set(e, far)
            e.setVertexBuffer(dust, offset: 0, index: 1); e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 1200)
            set(e, u)
            e.setRenderPipelineState(bars); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 384)
        }
        func filter(_ from: MTLTexture, _ to: MTLTexture, _ state: MTLRenderPipelineState, _ dir: SIMD2<Float> = .zero) {
            pass(to) { e in
                var dir = dir
                e.setRenderPipelineState(state); e.setFragmentTexture(from, index: 0); e.setFragmentBytes(&dir, length: 8, index: 1)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
        }
        filter(scene, a, bright)
        for _ in 0..<2 { filter(a, b, blur, [1 / Float(a.width), 0]); filter(b, a, blur, [0, 1 / Float(a.height)]) }
        pass(drawable.texture) { e in
            set(e, u)
            e.setRenderPipelineState(last); e.setFragmentTexture(scene, index: 0); e.setFragmentTexture(a, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        buffer.present(drawable)
        buffer.commit()
    }
    private func lens(_ fov: Float, _ aspect: Float) -> float4x4 {
        let f = 1 / tan(fov / 2), near: Float = 0.1, far: Float = 50
        var m = float4x4(columns: ([f / aspect, 0, 0, 0], [0, f, 0, 0], [0, 0, far / (near - far), -1], [0, 0, near * far / (near - far), 0]))
        // the planet sits in the upper half of the screen: y + 0.45 w
        for c in 0..<4 { m[c][1] += 0.45 * m[c][3] }
        return m
    }
    private func look(from eye: SIMD3<Float>, to: SIMD3<Float>) -> float4x4 {
        let z = simd_normalize(eye - to), x = simd_normalize(simd_cross([0, 1, 0], z)), y = simd_cross(z, x)
        return float4x4(columns: ([x.x, y.x, z.x, 0], [x.y, y.y, z.y, 0], [x.z, y.z, z.z, 0], [-simd_dot(x, eye), -simd_dot(y, eye), -simd_dot(z, eye), 1]))
    }
}

/// Moves with the kick of the music, only in the 3D mode.
struct Thump: ViewModifier {
    var strength: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !Store.shared.scene || !Player.shared.playing || still || Economy.shared.calm)) { _ in
            let l = Store.shared.scene && Player.shared.playing && !still && !Economy.shared.calm ? Pulse.now : Pulse.Level()
            content.scaleEffect(1 + strength * CGFloat(l.kick * 0.028 + l.bass * 0.018))
        }
    }
}
extension View { func thump(_ strength: CGFloat = 1) -> some View { modifier(Thump(strength: strength)) } }

/// What is behind a page: the scene behind the tabs, a calm colour elsewhere, snow in winter.
struct PageBack: View {
    var root = false
    private let store = Store.shared
    @State private var tint = Look.raised
    var body: some View {
        ZStack {
            Look.canvas
            if store.glass == 2, !(root && store.scene) {
                // glass needs light behind it: the cover that plays, or the accent colour
                if let cover = Player.shared.track?.cover, !cover.isEmpty { Backdrop(url: cover, dim: 0.62) }
                else {
                    RadialGradient(colors: [store.accent.opacity(0.3), .clear], center: .init(x: 0.9, y: 0.12), startRadius: 0, endRadius: 420)
                    RadialGradient(colors: [Color(hex: 0x6A5BD6).opacity(0.24), .clear], center: .init(x: 0.05, y: 0.7), startRadius: 0, endRadius: 460)
                }
            }
            if root && store.scene {
                SceneView(tint: tint, brand: store.accent)
                // the words and the lists above stay readable
                LinearGradient(colors: [Look.canvas.opacity(0.15), Look.canvas.opacity(0.88)], startPoint: .init(x: 0.5, y: 0.3), endPoint: .init(x: 0.5, y: 0.66))
            }
            if store.winter, !Economy.shared.noSnow { Snow() }
        }
        .ignoresSafeArea()
        .task(id: Player.shared.track?.cover) { if let c = Player.shared.track?.cover { tint = await Images.shared.tint(c) } }
    }
}
