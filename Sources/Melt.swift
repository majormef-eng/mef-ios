import CoreImage
import SwiftUI

/// A cover that fills the top of a screen from edge to edge and goes on below in its own colours. The fading and the blur are part of
/// the pictures, made once away from the screen's thread: nothing is masked or blurred while a page moves.
struct Melted: @unchecked Sendable {
    /// how tall the picture is for its width
    static let tall: CGFloat = 1.2
    /// the cover begins this much lower than the picture: what is above it is the cover's own edge, gone soft
    static let drop: CGFloat = 0.13
    /// the part of the sheet around the cover that fills the screen, in covers: from the left, to the right, from above, down to
    static let screen: [Float] = [0.0327, 0.9673, -0.1215, 1.906]
    let picture: UIImage, glow: UIImage
}

extension Images {
    /// a page, a card on a shelf, and a page out of a small cover: quick enough to be made while the finger is still there
    enum Shape: String { case page, card, sketch }
    func ready(_ url: String, melted shape: Shape) -> Melted? { melts.object(forKey: "\(shape.rawValue) \(url)" as NSString)?.value }
    func melt(_ url: String, _ shape: Shape) async -> Melted? {
        if let m = ready(url, melted: shape) { return m }
        if url.isEmpty { return nil }
        let key = "\(shape.rawValue) \(url)"
        if let running = making[key] { return await running.value }
        let task = Task { () -> Melted? in
            var from = best(url)
            // a sketch is made of whatever is already here
            if shape != .sketch { from = await load(url, shape == .page ? 1200 : 600) }
            guard let from else { return nil }
            return await bake(from, url, shape)
        }
        making[key] = task
        let made = await task.value
        making[key] = nil
        return made
    }
    /// What is ready: a page moves in with its cover and its colours on it. Nothing is ever made here, on the screen's thread.
    func soon(_ url: String) -> Melted? { url.isEmpty ? nil : ready(url, melted: .page) ?? ready(url, melted: .sketch) }
    /// a finger lies on this cover: its page will need it in a moment
    func foresee(_ url: String) { if !url.isEmpty, soon(url) == nil { Task { _ = await melt(url, .sketch) } } }
    private func bake(_ image: UIImage, _ url: String, _ shape: Shape) async -> Melted? {
        guard let made = await Task.detached(priority: .userInitiated, operation: { Images.make(image, shape) }).value else { return nil }
        melts.setObject(Box(made), forKey: "\(shape.rawValue) \(url)" as NSString, cost: shape == .page ? 6 << 20 : 1 << 20)
        return made
    }
    final class Box { let value: Melted; init(_ v: Melted) { value = v } }

    nonisolated private static func make(_ image: UIImage, _ shape: Shape) -> Melted? {
        guard let cg = image.cgImage else { return nil }
        let card = shape == .card, w = card ? 618 : shape == .page ? 1179 : 414, h = card ? 618 : Int(Double(w) * Melted.tall)
        guard let picture = fade(cg, w, h, 0.46, drop: card ? 0 : (Double(w) * Melted.drop).rounded()), let glow = cloth(cg, card ? [0, 1, 0, 1.33] : Melted.screen)?.image else { return nil }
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
        calm(c, w, h, part, drop, side)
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
    nonisolated private static func smooth(_ k: Float) -> Float { let v = min(1, max(0, k)); return v * v * (3 - 2 * v) }
    /// White words are read on it: what is lighter than this is held back, everything else keeps its own colour.
    nonisolated private static func held(_ luma: Float, _ k: Float) -> Float { luma <= 0.32 ? 1 : 1 + ((0.32 + (luma - 0.32) * 0.2) / luma - 1) * k }
    /// light parts of a cover are held back where its name stands, and a little under the clock
    nonisolated private static func calm(_ c: CGContext, _ w: Int, _ h: Int, _ part: Double, _ drop: Double, _ side: Double) {
        c.flush()
        guard let data = c.data else { return }
        let long = c.bytesPerRow
        for y in 0..<h {
            let from = Double(h - y) / (Double(h) * part), top = Double(y) / (Double(w) * 0.36), at = (Double(y) - drop) / side
            let low: Float = 1 - smooth(Float(from))
            let up: Float = drop > 0 ? 0.75 * (1 - smooth(Float(top))) : 0
            let name: Float = smooth(Float((at - 0.5) / 0.35))
            let k = max(low, max(up, name))
            if k <= 0.002 { continue }
            let row = data.advanced(by: y * long).assumingMemoryBound(to: UInt8.self)
            for x in 0..<w {
                let p = row + x * 4
                let luma = (0.11 * Float(p[0]) + 0.59 * Float(p[1]) + 0.3 * Float(p[2])) / 255
                if luma <= 0.32 { continue }
                let m = held(luma, k)
                p[0] = UInt8(Float(p[0]) * m); p[1] = UInt8(Float(p[1]) * m); p[2] = UInt8(Float(p[2]) * m)
            }
        }
    }
    /// The cover goes on past its own edges: it looks into a mirror there, and the further from it, the softer it gets. Where the
    /// cover goes out, the same colours lie under it: no border is seen and nothing has to be darkened.
    nonisolated static func cloth(_ cg: CGImage, _ part: [Float]) -> Cloth? {
        let n = 64, pad = 34, w = Int(((part[1] - part[0]) * 64).rounded()), h = Int(((part[3] - part[2]) * 64).rounded())
        let info = CGImageAlphaInfo.premultipliedLast.rawValue, space = CGColorSpaceCreateDeviceRGB(), least = min(cg.width, cg.height)
        var small = [UInt8](repeating: 0, count: n * n * 4)
        guard let square = cg.cropping(to: CGRect(x: (cg.width - least) / 2, y: (cg.height - least) / 2, width: least, height: least)),
              let c = CGContext(data: &small, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space, bitmapInfo: info) else { return nil }
        c.interpolationQuality = .high
        c.draw(square, in: CGRect(x: 0, y: 0, width: n, height: n))
        c.flush()
        func mirror(_ i: Int) -> Int { let p = ((i % (2 * n)) + 2 * n) % (2 * n); return p < n ? p : 2 * n - 1 - p }
        let fw = w + pad * 2, fh = h + pad * 2, x0 = Int((part[0] * 64).rounded()) - pad, y0 = Int((part[2] * 64).rounded()) - pad
        let across = (0..<fw).map { mirror(x0 + $0) }
        var near = [[Float]](repeating: [Float](repeating: 0, count: fw * fh), count: 3)
        for y in 0..<fh { let j = mirror(y0 + y) * n; for x in 0..<fw { for k in 0..<3 { near[k][y * fw + x] = Float(small[(j + across[x]) * 4 + k]) / 255 } } }
        for _ in 0..<3 { for k in 0..<3 { near[k] = soften(near[k], fw, fh, 5, across: true); near[k] = soften(near[k], fw, fh, 5, across: false) } }
        var far = near
        for _ in 0..<3 { for k in 0..<3 { far[k] = soften(far[k], fw, fh, 11, across: true); far[k] = soften(far[k], fw, fh, 11, across: false) } }
        var out = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let u = part[0] + (Float(x) + 0.5) / 64, v = part[2] + (Float(y) + 0.5) / 64
            let dx = max(0, max(-u, u - 1)), dy = max(0, max(-v, v - 1)), k = smooth((dx * dx + dy * dy).squareRoot() / 0.34), i = (y + pad) * fw + x + pad
            let r = near[0][i] + (far[0][i] - near[0][i]) * k, g = near[1][i] + (far[1][i] - near[1][i]) * k, b = near[2][i] + (far[2][i] - near[2][i]) * k
            // so many colours at once turn grey: a little of their strength is given back
            let gray = 0.3 * r + 0.59 * g + 0.11 * b, rich = 1.12 + 0.18 * k
            let r2 = min(1, max(0, gray + (r - gray) * rich)), g2 = min(1, max(0, gray + (g - gray) * rich)), b2 = min(1, max(0, gray + (b - gray) * rich))
            let m = held(0.3 * r2 + 0.59 * g2 + 0.11 * b2, 1) * 255, o = (y * w + x) * 4
            out[o] = UInt8(r2 * m); out[o + 1] = UInt8(g2 * m); out[o + 2] = UInt8(b2 * m)
        } }
        return Cloth(bytes: out, w: w, h: h)
    }
    nonisolated private static func soften(_ from: [Float], _ w: Int, _ h: Int, _ r: Int, across: Bool) -> [Float] {
        let lines = across ? h : w, long = across ? w : h, step = across ? 1 : w
        return from.withUnsafeBufferPointer { from in
            [Float](unsafeUninitializedCapacity: from.count) { out, count in
                for l in 0..<lines {
                    let base = across ? l * w : l
                    var sum: Float = 0
                    for k in -r...r { sum += from[base + min(long - 1, max(0, k)) * step] }
                    for i in 0..<long {
                        out[base + i * step] = sum / Float(r * 2 + 1)
                        sum += from[base + min(long - 1, i + r + 1) * step] - from[base + max(0, i - r) * step]
                    }
                }
                count = from.count
            }
        }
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

/// The soft colours around a cover: small, opaque, red first.
struct Cloth: Sendable {
    let bytes: [UInt8], w: Int, h: Int
    var image: UIImage? {
        var px = bytes
        let space = CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let small = c.makeImage(),
              let large = CGContext(data: nil, width: w * 4, height: h * 4, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        // enlarged once with care: the screen only stretches it, and its points must not be seen
        large.interpolationQuality = .high
        large.draw(small, in: CGRect(x: 0, y: 0, width: w * 4, height: h * 4))
        return large.makeImage().map { UIImage(cgImage: $0) }
    }
}

/// A picture that turns softly into another one. Core Animation does it, away from the page: nothing on the page is laid out
/// or drawn again while it happens.
struct Plate: UIViewRepresentable {
    let image: UIImage?
    var soft = 0.4
    func makeUIView(context: Context) -> PlateView { let v = PlateView(); v.show(image, 0); return v }
    func updateUIView(_ v: PlateView, context: Context) { v.show(image, soft) }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PlateView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}
final class PlateView: UIView {
    private var shown: UIImage?
    private let born = CACurrentMediaTime()
    override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; layer.contentsGravity = .resize }
    required init?(coder: NSCoder) { nil }
    func show(_ image: UIImage?, _ soft: Double) {
        guard image !== shown else { return }
        // the page has only begun to move: its picture is simply there
        let soft = shown == nil && CACurrentMediaTime() - born < 0.25 ? 0 : soft
        shown = image
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if soft > 0, window != nil {
            let f = CATransition()
            f.type = .fade; f.duration = soft; f.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(f, forKey: "soft")
        }
        layer.contents = image?.cgImage
        CATransaction.commit()
    }
}

/// The colours of a cover behind a whole page. They stand still, only the cover itself leaves with the page.
struct Glow: View {
    let url: String
    @State private var done: (url: String, image: UIImage)?
    var body: some View {
        Plate(image: done?.url == url ? done?.image : Images.shared.soon(url)?.glow ?? done?.image).background(.black)
            .task(id: url) {
                if Images.shared.soon(url) == nil, let s = await Images.shared.melt(url, .sketch), !Task.isCancelled { done = (url, s.glow) }
                if let m = await Images.shared.melt(url, .page), !Task.isCancelled { done = (url, m.glow) }
            }
            .accessibilityHidden(true)
    }
}

/// The picture on top of a page: albums, playlists, artists. Pulled down it grows; scrolled away it goes with its page, so
/// that the words always stand on the same part of it.
struct Top: View {
    let url: String
    /// a list without a cover of its own: its sign on a quiet ground
    var icon = "music.note"
    @State private var done: (url: String, image: UIImage)?
    var body: some View {
        Color.clear.aspectRatio(1 / Melted.tall, contentMode: .fit)
            .background {
                ZStack {
                    if url.isEmpty, !icon.isEmpty { Image(systemName: icon).font(.system(size: 72, weight: .medium)).foregroundStyle(.white.opacity(0.22)).padding(.top, 30).transition(.opacity) }
                    Plate(image: done?.url == url ? done?.image : Images.shared.soon(url)?.picture ?? done?.image)
                }.visualEffect { v, g in
                    let y = g.frame(in: .scrollView).minY, h = max(1, g.size.height)
                    return v.scaleEffect((h + max(0, y)) / h, anchor: .bottom)
                }
            }
            .task(id: url) {
                if Images.shared.soon(url) == nil, let s = await Images.shared.melt(url, .sketch), !Task.isCancelled { done = (url, s.picture) }
                if let m = await Images.shared.melt(url, .page), !Task.isCancelled { done = (url, m.picture) }
            }
            .accessibilityHidden(true)
    }
}

/// A tall card: a square cover that runs out into its own colours, with words on them.
struct Pick<Words: View>: View {
    let cover: String
    var width: CGFloat = 206
    var mix = 0
    @ViewBuilder let words: Words
    @State private var melted: Melted?
    @Environment(\.held) private var held
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Look.surface
            if let m = melted ?? Images.shared.ready(cover, melted: .card) {
                Image(uiImage: m.glow).resizable().interpolation(.high)
                VStack(spacing: 0) { Image(uiImage: m.picture).resizable().aspectRatio(1, contentMode: .fit); Spacer(minLength: 0) }
            }
            if mix > 0 {
                VStack(spacing:0) {
                    Canvas { context,size in
                        var path = Path()
                        let step = size.width/30
                        for n in 1..<30 {
                            let d = CGFloat(n)*step
                            path.move(to:CGPoint(x:d,y:0)); path.addLine(to:CGPoint(x:d,y:size.height))
                            path.move(to:CGPoint(x:0,y:d)); path.addLine(to:CGPoint(x:size.width,y:d))
                        }
                        context.stroke(path,with:.color(.black.opacity(0.56)),lineWidth:step*0.28)
                    }.frame(width:width,height:width).overlay(alignment:.topLeading) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("MEF").font(.bold(16))
                            Spacer()
                            Text("МИ")
                            HStack { Text("КС"); Spacer(); Text(String(mix)) }
                        }.font(.bold(38)).foregroundStyle(.white).padding(14).background(.black.opacity(0.24))
                    }
                    Spacer(minLength:0)
                }
            }
            words.foregroundStyle(.white).padding(14)
        }
        .frame(width: width, height: width * 1.33).clipShape(.rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12), lineWidth: 0.6) }.contentShape(.rect)
        .task(id: cover) {
            // the friend hears another song now: the card is the same, the cover is not
            let m = await Images.shared.melt(cover, .card)
            if !Task.isCancelled, m?.picture !== melted?.picture { withAnimation(.easeOut(duration: 0.25)) { melted = m } }
        }
        .onChange(of: held) { if held { Images.shared.foresee(cover) } }
    }
}
