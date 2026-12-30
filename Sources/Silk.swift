import Metal
import os
import SwiftUI

/// The colours around the cover, drifting with the music.
struct SilkView: UIViewRepresentable {
    let cover: String
    var playing: Bool
    var awake = true
    /// how fast the folds go
    var swell = 1.0
    final class Memory { var cover = "" }
    func makeCoordinator() -> Memory { Memory() }
    func makeUIView(context: Context) -> UIView {
        guard let device = MTLCreateSystemDefaultDevice(), let silk = Silk(device) else { return UIView() }
        // soft folds have no fine detail: a third of the pixels looks the same. Until its first picture the calm colours behind it are seen
        return LivingView(device, silk, part: 0.34, clear: true)
    }
    func updateUIView(_ v: UIView, context: Context) {
        guard let v = v as? LivingView, let silk = v.painter as? Silk else { return }
        v.rate = Economy.shared.frames || Store.shared.power != .high ? 30 : 60
        v.asleep = !awake
        silk.wish.withLockUnchecked { $0.playing = playing; $0.swell = swell }
        let memory = context.coordinator
        if memory.cover != cover {
            memory.cover = cover
            Task { if let p = await Images.shared.palette(cover), memory.cover == cover { silk.show(p) } }
        }
    }
}

final class Silk: Painter {
    private struct Uniforms { var size = SIMD2<Float>(), clock: Float = 0, blend: Float = 1 }
    struct Wish { var playing = false, swell = 1.0, next: MTLTexture? }
    let wish = OSAllocatedUnfairLock(uncheckedState: Wish())
    private let device: MTLDevice
    private let line: MTLCommandQueue
    /// made once, on the thread of the pictures
    private static let state: MTLRenderPipelineState? = {
        let d = MTLRenderPipelineDescriptor()
        guard let device = MTLCreateSystemDefaultDevice(), let lib = device.makeDefaultLibrary() else { return nil }
        d.vertexFunction = lib.makeFunction(name: "quadVertex")
        d.fragmentFunction = lib.makeFunction(name: "silkFragment")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try? device.makeRenderPipelineState(descriptor: d)
    }()
    private var old: MTLTexture?, new: MTLTexture?
    private var changed = 0.0, last = 0.0, clock = 4.0, pace = 0.22

    init?(_ device: MTLDevice) {
        guard let line = device.makeCommandQueue() else { return nil }
        self.device = device; self.line = line
    }
    func show(_ p: Cloth) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: p.w, height: p.h, mipmapped: false)
        guard let t = device.makeTexture(descriptor: d) else { return }
        t.replace(region: MTLRegionMake2D(0, 0, p.w, p.h), mipmapLevel: 0, withBytes: p.bytes, bytesPerRow: p.w * 4)
        wish.withLockUnchecked { $0.next = t }
    }
    func paint(_ drawable: CAMetalDrawable) {
        let w = wish.withLockUnchecked { $0 }, playing = w.playing, now = CACurrentMediaTime(), dt = min(0.1, max(0, now - last))
        // one change after another: a song skipped quickly does not make the colours jump
        if let next = w.next, next !== new, old == nil || now - changed > 0.9 { old = new; new = next; changed = now }
        guard let new, let state = Silk.state, let buffer = line.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
        guard let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        last = now
        // music carries the folds; on pause they almost stop
        pace += ((playing ? 1 : 0.22) - pace) * (1 - exp(-dt / 0.7))
        clock += dt * pace * 0.62 * w.swell
        var u = Uniforms(size: [Float(drawable.texture.width), Float(drawable.texture.height)], clock: Float(clock), blend: old == nil ? 1 : Float(min(1, (now - changed) / 0.9)))
        e.setRenderPipelineState(state)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.setFragmentTexture(old ?? new, index: 0); e.setFragmentTexture(new, index: 1)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        e.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

extension Images {
    func palette(_ url: String) async -> Cloth? {
        // small soft colours: any size that is here already will do
        var from = best(url)
        if from == nil { from = await load(url, 400) }
        guard let cg = from?.cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) { Images.cloth(cg, Melted.screen) }.value
    }
}
