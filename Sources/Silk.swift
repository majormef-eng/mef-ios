import MetalKit
import SwiftUI

/// The colours around the cover, drifting with the music.
struct SilkView: UIViewRepresentable {
    let cover: String
    var playing: Bool
    var awake = true
    func makeCoordinator() -> Silk? { MTLCreateSystemDefaultDevice().flatMap { Silk($0) } }
    func makeUIView(context: Context) -> MTKView {
        let v = Still(frame: .zero, device: context.coordinator?.device)
        v.delegate = context.coordinator
        v.colorPixelFormat = .bgra8Unorm
        v.autoResizeDrawable = false
        v.isUserInteractionEnabled = false
        // until its first picture the calm colours behind it are seen
        v.isOpaque = false
        v.backgroundColor = .clear
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        // soft folds have no fine detail: a third of the pixels looks the same
        v.part = 0.34
        return v
    }
    func updateUIView(_ v: MTKView, context: Context) {
        v.preferredFramesPerSecond = Economy.shared.frames ? 30 : 60
        (v as? Still)?.asleep = !awake
        guard let silk = context.coordinator else { return }
        silk.playing = playing
        if silk.cover != cover {
            silk.cover = cover
            Task { if let p = await Images.shared.palette(cover), silk.cover == cover { silk.show(p) } }
        }
    }
}

@MainActor final class Silk: NSObject, MTKViewDelegate {
    private struct Uniforms { var size = SIMD2<Float>(), clock: Float = 0, blend: Float = 1 }
    let device: MTLDevice
    var cover = "", playing = false
    private let line: MTLCommandQueue, state: MTLRenderPipelineState
    private var old: MTLTexture?, new: MTLTexture?
    private var changed = 0.0, last = 0.0, clock = 4.0, pace = 0.22

    init?(_ device: MTLDevice) {
        let d = MTLRenderPipelineDescriptor()
        guard let line = device.makeCommandQueue(), let lib = device.makeDefaultLibrary() else { return nil }
        d.vertexFunction = lib.makeFunction(name: "quadVertex")
        d.fragmentFunction = lib.makeFunction(name: "silkFragment")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let state = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        self.device = device; self.line = line; self.state = state
    }
    func show(_ p: Cloth) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: p.w, height: p.h, mipmapped: false)
        guard let t = device.makeTexture(descriptor: d) else { return }
        t.replace(region: MTLRegionMake2D(0, 0, p.w, p.h), mipmapLevel: 0, withBytes: p.bytes, bytesPerRow: p.w * 4)
        old = new; new = t
        changed = CACurrentMediaTime()
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard let new, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable, let buffer = line.makeCommandBuffer(), let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime(), dt = min(0.1, max(0, now - last))
        last = now
        // music carries the folds; on pause they almost stop
        pace += ((playing ? 1 : 0.22) - pace) * (1 - exp(-dt / 0.7))
        clock += dt * pace * 0.62
        var u = Uniforms(size: [Float(view.drawableSize.width), Float(view.drawableSize.height)], clock: Float(clock), blend: old == nil ? 1 : Float(min(1, (now - changed) / 0.9)))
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
        guard let cg = await load(url, 400)?.cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) { Images.cloth(cg, Melted.screen) }.value
    }
}
