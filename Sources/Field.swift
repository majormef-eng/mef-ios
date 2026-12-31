import Metal
import os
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
    /// not scrolled away
    var seen = true
    var badge = false
    var freeze = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        let store = Store.shared, style = store.figureTint
        let pigment = style == 1 ? Color(hex:store.figureHex) : store.accent
        let multicolor = style == 3 && !reduce && store.power != .low ? -2 : style >= 2 ? -1 : 0
        Field(mode:mode,playing:playing && !freeze,hero:hero,snow:snow && !Economy.shared.noSnow && store.power != .low,tint:pigment,
              covered:(!badge && Router.shared.covered) || !seen, shade:Float(multicolor), freeze:freeze).accessibilityHidden(true)
    }
}

private struct Field: UIViewRepresentable {
    var mode: Int, playing: Bool, hero: Bool, snow: Bool, tint: Color, covered: Bool, shade: Float, freeze: Bool
    func makeUIView(context: Context) -> UIView {
        guard let device = MTLCreateSystemDefaultDevice(), let r = FieldRenderer(device) else { let v = UIView(); v.backgroundColor = .black; return v }
        return LivingView(device, r, part: 0.8, clear: false)
    }
    func updateUIView(_ v: UIView, context: Context) {
        guard let v = v as? LivingView, let r = v.painter as? FieldRenderer else { return }
        let c = tint.resolve(in: EnvironmentValues())
        r.wish.withLock { $0 = .init(brand: [shade < 0 ? shade : c.red, c.green, c.blue, freeze ? 0 : 1], playing: playing, hero: hero, snow: snow, mode: mode) }
        v.rate = Economy.shared.frames || Store.shared.power != .high || UIAccessibility.isReduceMotionEnabled ? 30 : 60
        v.asleep = covered
    }
}

private final class FieldRenderer: Painter {
    static let lights = 16000, flakes = 260
    /// what the page asks for; everything else belongs to the thread that draws
    struct Wish { var brand = SIMD4<Float>(1, 0.62, 0.81, 1), playing = false, hero = false, snow = false, mode = -1 }
    let wish = OSAllocatedUnfairLock(initialState: Wish())
    private let line: MTLCommandQueue
    /// How the lights are drawn: made once, by the first picture, on the thread of the pictures. A page that opens never waits for it.
    private struct Kit { let points: MTLRenderPipelineState, ocean: MTLRenderPipelineState }
    private static let kit: Kit? = {
        guard let device = MTLCreateSystemDefaultDevice(), let lib = device.makeDefaultLibrary() else { return nil }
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
        return Kit(points: points, ocean: ocean)
    }()
    private var from = -1, to = -1, changed = 0.0, ear = Pulse.Ear()
    private var last = 0.0, clock = 6.0, pace = 0.5, bass = 0.0, kick = 0.0

    init?(_ device: MTLDevice) { guard let line = device.makeCommandQueue() else { return nil }; self.line = line }
    private func show(_ mode: Int) {
        guard mode != to else { return }
        from = to < 0 ? mode : to
        // the first figure is simply there
        changed = to < 0 ? 0 : CACurrentMediaTime()
        to = mode
    }
    func paint(_ drawable: CAMetalDrawable) {
        let w = wish.withLock { $0 }
        guard w.mode >= 0, let kit = FieldRenderer.kit, let buffer = line.makeCommandBuffer() else { return }
        show(w.mode)
        let brand = w.brand, playing = w.playing, hero = w.hero, snow = w.snow, pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime(), dt = min(0.1, max(0, now - last)), l = playing ? ear.listen() : Pulse.Level()
        last = now
        // the music speeds the clock up and slows it down, it never jumps
        pace += ((playing ? 1 : 0.42) - pace) * (1 - exp(-dt / 0.8))
        if brand.w > 0 { clock += dt * pace }
        bass += (Double(l.bass) - bass) * (1 - exp(-dt / 0.09))
        kick += (Double(l.kick) - kick) * (1 - exp(-dt / (Double(l.kick) > kick ? 0.03 : 0.16)))
        let blend = Float(min(1, (now - changed) / 1.5))
        var u = FieldUniforms(brand: brand, size: [Float(drawable.texture.width), Float(drawable.texture.height)], time: Float(clock), bass: Float(bass), kick: Float(kick),
                              play: Float((pace - 0.42) / 0.58), blend: blend, snow: snow ? 1 : 0, hero: hero ? 1 : 0)
        u.from = Int32(from); u.to = Int32(to)
        u.sea = to == 2 ? (from == 2 ? 1 : max(0, blend * 2 - 1)) : from == 2 ? max(0, 1 - blend * 3) : 0
        let size = MemoryLayout<FieldUniforms>.stride
        if u.sea > 0 {
            e.setRenderPipelineState(kit.ocean)
            e.setFragmentBytes(&u, length: size, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        e.setRenderPipelineState(kit.points)
        e.setVertexBytes(&u, length: size, index: 0)
        if to != 2 || blend < 1 { e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: FieldRenderer.lights) }
        if snow { e.drawPrimitives(type: .point, vertexStart: FieldRenderer.lights, vertexCount: FieldRenderer.flakes) }
        e.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}
