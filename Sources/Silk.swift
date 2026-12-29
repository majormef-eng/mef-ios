import MetalKit
import SwiftUI

/// The colours of the cover, melted and drifting with the music.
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
    func show(_ p: Palette) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: Palette.side, height: Palette.side, mipmapped: false)
        guard let t = device.makeTexture(descriptor: d) else { return }
        t.replace(region: MTLRegionMake2D(0, 0, Palette.side, Palette.side), mipmapLevel: 0, withBytes: p.bytes, bytesPerRow: Palette.side * 4)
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

/// The cover shrunk to 32 by 32, softened, a bit richer, never too bright for white text.
struct Palette: Sendable {
    static let side = 32
    let bytes: [UInt8]
    init?(_ cg: CGImage) {
        let n = Palette.side
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var p = (0..<3).map { k in (0..<n * n).map { Float(px[$0 * 4 + k]) / 255 } }
        for _ in 0..<3 {
            for across in [true, false] {
                p = p.map { from in (0..<n * n).map { at in
                    let x = at % n, y = at / n
                    var sum: Float = 0
                    for k in -3...3 { sum += across ? from[y * n + min(n - 1, max(0, x + k))] : from[min(n - 1, max(0, y + k)) * n + x] }
                    return sum / 7
                } }
            }
        }
        var out = [UInt8](repeating: 255, count: n * n * 4)
        for i in 0..<n * n {
            let gray = 0.3 * p[0][i] + 0.59 * p[1][i] + 0.11 * p[2][i]
            let rgb = (0..<3).map { min(1, max(0, gray + (p[$0][i] - gray) * 1.65)) }
            let luma = 0.3 * rgb[0] + 0.59 * rgb[1] + 0.11 * rgb[2]
            // dark covers get a little lift, light ones are held down
            let k = min(3, (0.07 + 0.33 * pow(luma, 0.88)) / max(luma, 0.02))
            for c in 0..<3 { out[i * 4 + c] = UInt8(min(1, max(0, rgb[c] * k + 0.012)) * 255) }
        }
        bytes = out
    }
}
extension Images {
    func palette(_ url: String) async -> Palette? {
        guard let cg = await load(url, 120)?.cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) { Palette(cg) }.value
    }
}
