import CoreImage
import SwiftUI

/// A cover that fills the top of a screen from edge to edge and melts away below. The fading and the blur are part of
/// the pictures, made once away from the screen's thread: nothing is masked or blurred while a page moves.
struct Melted: @unchecked Sendable {
    /// how tall the picture is for its width
    static let tall: CGFloat = 1.2
    /// the cover begins this much lower than the picture: what is above it is the cover's own edge, gone soft
    static let drop: CGFloat = 0.13
    let picture: UIImage, glow: UIImage
}

extension Images {
    enum Shape: String { case page, card }
    func ready(_ url: String, melted shape: Shape) -> Melted? { melts.object(forKey: "\(shape.rawValue) \(url)" as NSString)?.value }
    func melt(_ url: String, _ shape: Shape) async -> Melted? {
        if let m = ready(url, melted: shape) { return m }
        guard !url.isEmpty, let full = await load(url, shape == .page ? 1200 : 600) else { return nil }
        return await bake(full, url, shape)
    }
    /// out of whatever size is already here: something to show at once
    func quick(_ url: String, _ shape: Shape) async -> Melted? {
        if let m = ready(url, melted: shape) { return m }
        guard let small = best(url) else { return nil }
        return await Task.detached(priority: .userInitiated) { Images.make(small, shape) }.value
    }
    private func bake(_ image: UIImage, _ url: String, _ shape: Shape) async -> Melted? {
        guard let made = await Task.detached(priority: .userInitiated, operation: { Images.make(image, shape) }).value else { return nil }
        melts.setObject(Box(made), forKey: "\(shape.rawValue) \(url)" as NSString, cost: shape == .page ? 6 << 20 : 1 << 20)
        return made
    }
    final class Box { let value: Melted; init(_ v: Melted) { value = v } }

    nonisolated private static func make(_ image: UIImage, _ shape: Shape) -> Melted? {
        guard let cg = image.cgImage else { return nil }
        let w = shape == .page ? 1179 : 618, h = shape == .page ? Int(1179 * Melted.tall) : 618
        guard let picture = fade(cg, w, h, 0.46, drop: shape == .page ? (Double(w) * Melted.drop).rounded() : 0), let glow = glow(cg) else { return nil }
        return Melted(picture: picture, glow: glow)
    }
    /// the top is whole, the last `part` of the height goes out softly
    nonisolated private static func fade(_ cg: CGImage, _ w: Int, _ h: Int, _ part: Double, drop: Double) -> UIImage? {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.interpolationQuality = .high
        let least = min(cg.width, cg.height), side = Double(h) - drop
        guard let square = cg.cropping(to: CGRect(x: (cg.width - least) / 2, y: (cg.height - least) / 2, width: least, height: least)) else { return nil }
        let place = CGRect(x: (Double(w) - side) / 2, y: 0, width: side, height: side)
        c.draw(square, in: place)
        if drop > 0 {
            // the cover looks into a mirror above itself, the mirror melts: there is no edge between them
            c.saveGState()
            c.clip(to: CGRect(x: 0, y: side - 1, width: Double(w), height: drop + 1))
            c.translateBy(x: 0, y: side * 2); c.scaleBy(x: 1, y: -1)
            c.draw(square, in: place)
            c.restoreGState()
            let strip = CGRect(x: 0, y: 0, width: Double(w), height: drop.rounded())
            if let top = c.makeImage()?.cropping(to: strip), let soft = melt(top, space) { c.draw(soft, in: CGRect(x: 0, y: Double(h) - strip.height, width: strip.width, height: strip.height)) }
        }
        let stops: [(CGFloat, CGFloat)] = [(0, 0), (0.12, 0.03), (0.3, 0.2), (0.5, 0.5), (0.7, 0.81), (0.87, 0.965), (1, 1)]
        let parts: [CGFloat] = stops.flatMap { s -> [CGFloat] in [0, 0, 0, s.1] }, marks: [CGFloat] = stops.map { $0.0 }
        guard let g = CGGradient(colorSpace: space, colorComponents: parts, locations: marks, count: marks.count) else { return nil }
        c.setBlendMode(.destinationIn)
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: Double(h) * part), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        return c.makeImage().map { UIImage(cgImage: $0) }
    }
    /// a strip with nothing sharp left in it at its top, and gone at its bottom
    nonisolated private static func melt(_ strip: CGImage, _ space: CGColorSpace) -> CGImage? {
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        func sheet(_ w: Int, _ h: Int) -> CGContext? { let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info); c?.interpolationQuality = .high; return c }
        guard let tiny = sheet(14, 3), let out = sheet(strip.width, strip.height) else { return nil }
        tiny.draw(strip, in: CGRect(x: 0, y: 0, width: 14, height: 3))
        guard let few = tiny.makeImage(), let g = CGGradient(colorSpace: space, colorComponents: [0, 0, 0, 0, 0, 0, 0, 0.6, 0, 0, 0, 1], locations: [0, 0.4, 1], count: 3) else { return nil }
        // a little larger than its place: the last row of small points is not stretched into a stripe
        out.draw(few, in: CGRect(x: -20, y: -20, width: strip.width + 40, height: strip.height + 40))
        out.setBlendMode(.destinationIn)
        out.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: strip.height), options: [])
        return out.makeImage()
    }
    /// the lower part of the cover, melted into a few soft colours that white words can stand on
    nonisolated private static func glow(_ cg: CGImage) -> UIImage? {
        let w = 40, h = 88
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let info = CGImageAlphaInfo.premultipliedLast.rawValue, space = CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info) else { return nil }
        c.interpolationQuality = .high
        // the upper third of the cover is left out: what is close to its lower edge goes on
        c.draw(cg, in: CGRect(x: 0, y: 0, width: Double(w), height: Double(h) * 1.5))
        var p = (0..<3).map { k in (0..<w * h).map { Float(px[$0 * 4 + k]) / 255 } }
        for _ in 0..<3 {
            for k in 0..<3 { p[k] = soften(p[k], w, h, 6, across: true); p[k] = soften(p[k], w, h, 9, across: false) }
        }
        var out = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<w * h {
            let gray: Float = 0.3 * p[0][i] + 0.59 * p[1][i] + 0.11 * p[2][i]
            let rgb = (0..<3).map { k -> Float in min(1, max(0, gray + (p[k][i] - gray) * 1.55)) }
            let luma: Float = 0.3 * rgb[0] + 0.59 * rgb[1] + 0.11 * rgb[2]
            let to: Float = 0.055 + 0.30 * pow(luma, 0.9), k: Float = min(2.4, to / max(luma, 0.02))
            for c in 0..<3 { out[i * 4 + c] = UInt8(min(1, max(0, rgb[c] * k)) * 255) }
        }
        guard let d = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info), let small = d.makeImage() else { return nil }
        return UIImage(cgImage: small)
    }
    nonisolated private static func soften(_ from: [Float], _ w: Int, _ h: Int, _ r: Int, across: Bool) -> [Float] {
        var out = from
        let lines = across ? h : w, long = across ? w : h, step = across ? 1 : w
        for l in 0..<lines {
            let base = across ? l * w : l
            var sum: Float = 0
            for k in -r...r { sum += from[base + min(long - 1, max(0, k)) * step] }
            for i in 0..<long {
                out[base + i * step] = sum / Float(r * 2 + 1)
                sum += from[base + min(long - 1, i + r + 1) * step] - from[base + max(0, i - r) * step]
            }
        }
        return out
    }
    /// a cover in one colour, for the tile of a genre
    func tile(_ url: String, _ hex: Int) async -> UIImage? {
        let key = "tile \(hex) \(url)" as NSString
        if let m = tiles.object(forKey: key) { return m }
        guard let cover = await load(url, 400) else { return nil }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let input = CIImage(image: cover) else { return nil }
            let c = UIColor(Color(hex: hex)), dark = CIColor(color: Images.mix(c, .black, 0.72)), light = CIColor(color: Images.mix(c, .white, 0.34))
            let out = input.applyingFilter("CIPhotoEffectMono").applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.12])
                .applyingFilter("CIFalseColor", parameters: ["inputColor0": dark, "inputColor1": light])
            return CIContext().createCGImage(out, from: input.extent).map { UIImage(cgImage: $0) }
        }.value
        if let image { tiles.setObject(image, forKey: key) }
        return image
    }
    nonisolated private static func mix(_ a: UIColor, _ b: UIColor, _ k: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, w: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &w); b.getRed(&r2, green: &g2, blue: &b2, alpha: &w)
        return UIColor(red: r1 + (r2 - r1) * k, green: g1 + (g2 - g1) * k, blue: b1 + (b2 - b1) * k, alpha: 1)
    }
}

/// The colours of a cover behind a whole page, going out into black.
struct Glow: View {
    let url: String
    var height: CGFloat = 860
    @State private var image: UIImage?
    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            if let image = image ?? Images.shared.ready(url, melted: .page)?.glow {
                Image(uiImage: image).resizable().interpolation(.high).frame(height: height)
                    .overlay { LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.42), .init(color: .black.opacity(0.62), location: 0.72), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom) }
                    .transition(.opacity)
            }
        }
        .task(id: url) {
            guard !url.isEmpty else { return }
            if let q = await Images.shared.quick(url, .page), image == nil { withAnimation(.easeOut(duration: 0.3)) { image = q.glow } }
            if let m = await Images.shared.melt(url, .page) { withAnimation(.easeOut(duration: 0.3)) { image = m.glow } }
        }
        .accessibilityHidden(true)
    }
}

/// The picture on top of a page: albums, playlists, artists. Pulled down it grows; scrolled away it goes with its page, so
/// that the words always stand on the same dark part of it. The dark edge under the clock belongs to the screen: `shade`.
struct Top: View {
    let url: String
    /// a list without a cover of its own: its sign on a quiet ground
    var icon = "music.note"
    @State private var image: UIImage?
    var body: some View {
        Color.clear.aspectRatio(1 / Melted.tall, contentMode: .fit)
            .background {
                Group {
                    if let image = image ?? Images.shared.ready(url, melted: .page)?.picture { Image(uiImage: image).resizable().transition(.opacity) }
                    else if url.isEmpty, !icon.isEmpty { Image(systemName: icon).font(.system(size: 72, weight: .medium)).foregroundStyle(.white.opacity(0.22)).padding(.top, 30).transition(.opacity) }
                }.visualEffect { v, g in
                    let y = g.frame(in: .scrollView).minY, h = max(1, g.size.height)
                    return v.scaleEffect((h + max(0, y)) / h, anchor: .bottom)
                }
            }
            .task(id: url) {
                guard !url.isEmpty else { return }
                if let q = await Images.shared.quick(url, .page), image == nil { withAnimation(.easeOut(duration: 0.18)) { image = q.picture } }
                if let m = await Images.shared.melt(url, .page) { withAnimation(.easeOut(duration: 0.25)) { image = m.picture } }
            }
            .accessibilityHidden(true)
    }
}

/// A tall card: a square cover that runs out into its own colours, with words on them.
struct Pick<Words: View>: View {
    let cover: String
    var width: CGFloat = 206
    @ViewBuilder let words: Words
    @State private var melted: Melted?
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Look.surface
            if let m = melted ?? Images.shared.ready(cover, melted: .card) {
                Image(uiImage: m.glow).resizable().interpolation(.high)
                VStack(spacing: 0) { Image(uiImage: m.picture).resizable().aspectRatio(1, contentMode: .fit); Spacer(minLength: 0) }
            }
            words.foregroundStyle(.white).padding(14)
        }
        .frame(width: width, height: width * 1.33).clipShape(.rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12), lineWidth: 0.6) }.contentShape(.rect)
        .task(id: cover) { if melted == nil, let m = await Images.shared.melt(cover, .card) { withAnimation(.easeOut(duration: 0.25)) { melted = m } } }
    }
}
