import SwiftUI

/// Quiet snow behind the lists. Core Animation moves it, so the app spends nothing on it.
struct Snow: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Field() }
    func updateUIView(_ view: UIView, context: Context) {}
    private final class Field: UIView {
        override class var layerClass: AnyClass { CAEmitterLayer.self }
        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            guard let emitter = layer as? CAEmitterLayer else { return }
            emitter.emitterShape = .line
            emitter.emitterCells = UIAccessibility.isReduceMotionEnabled ? [] : (0..<4).map { layer in
                let c = CAEmitterCell(), near = CGFloat(layer), flake = layer == 3
                c.contents = Field.picture(flake)
                c.contentsScale = 3
                c.birthRate = flake ? 0.22 : 1.7
                c.lifetime = 40
                c.velocity = 26 + near * 11; c.velocityRange = 9
                c.emissionLongitude = .pi; c.emissionRange = 0.35
                c.xAcceleration = near.truncatingRemainder(dividingBy: 2) == 0 ? 0.7 : -0.6
                c.scale = flake ? 0.5 : 0.17 + near * 0.09; c.scaleRange = 0.06
                c.color = UIColor.white.withAlphaComponent(flake ? 0.3 : 0.2 + near * 0.08).cgColor
                c.spin = flake ? 0.5 : 0; c.spinRange = flake ? 0.9 : 0
                return c
            }
            // the sky is already full when the page opens
            emitter.beginTime = CACurrentMediaTime()
            emitter.timeOffset = 38
        }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let emitter = layer as? CAEmitterLayer else { return }
            emitter.emitterPosition = CGPoint(x: bounds.midX, y: -12)
            emitter.emitterSize = CGSize(width: bounds.width * 1.15, height: 1)
        }
        private static func picture(_ flake: Bool) -> CGImage? {
            UIGraphicsImageRenderer(size: CGSize(width: 14, height: 14), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 3; return f }()).image { c in
                UIColor.white.set()
                guard flake else { c.cgContext.fillEllipse(in: CGRect(x: 1, y: 1, width: 12, height: 12)); return }
                let p = UIBezierPath()
                for i in 0..<3 { let a = CGFloat(i) * .pi / 3, v = CGPoint(x: cos(a) * 6, y: sin(a) * 6); p.move(to: CGPoint(x: 7 - v.x, y: 7 - v.y)); p.addLine(to: CGPoint(x: 7 + v.x, y: 7 + v.y)) }
                p.lineWidth = 1.3; p.lineCapStyle = .round; p.stroke()
            }.cgImage
        }
    }
}

/// A cap of snow on the top edge of a tile.
struct Frost: View {
    var body: some View {
        if Store.shared.winter {
            Canvas { g, size in
                let w = size.width, h = min(size.height * 0.115, 16)
                func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: w * x, y: h * y) }
                var snow = Path()
                snow.move(to: .zero); snow.addLine(to: p(1, 0)); snow.addLine(to: p(1, 0.8))
                snow.addCurve(to: p(0.79, 0.72), control1: p(0.94, 1.6), control2: p(0.88, 0.44))
                snow.addCurve(to: p(0.55, 0.42), control1: p(0.7, 1), control2: p(0.68, 0.22))
                snow.addCurve(to: p(0.28, 0.9), control1: p(0.39, 0.67), control2: p(0.42, 1.36))
                snow.addCurve(to: p(0, 1.08), control1: p(0.12, 0.29), control2: p(0.09, 1.38))
                snow.closeSubpath()
                g.fill(snow.offsetBy(dx: 0, dy: h * 0.16), with: .color(Color(hex: 0x27496D).opacity(0.27)))
                g.fill(snow, with: .linearGradient(Gradient(colors: [.white, Color(hex: 0xF0F9FF), Color(hex: 0xA7C7E3)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 1.25)))
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

struct Avatar: View {
    let url: String, name: String
    var side: CGFloat
    var hat = false
    @State private var image: UIImage?
    var body: some View {
        let size = side > 60 ? 400 : 160
        Circle().fill(LinearGradient(colors: [Store.shared.accent, Store.shared.accent.mix(with: Look.canvas, by: 0.45)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay { Text(name.prefix(1).uppercased()).font(.hero(side * 0.38)).foregroundStyle(Look.onAccent) }
            .overlay { if let image = image ?? Images.shared.ready(url, size) { Image(uiImage: image).resizable().scaledToFill().frame(width: side, height: side).clipShape(.circle) } }
            .overlay { Circle().strokeBorder(.white.opacity(0.16), lineWidth: max(1, side / 60)) }
            .frame(width: side, height: side)
            .overlay(alignment: .topLeading) { if hat && Store.shared.winter { Hat(side: side) } }
            .task(id: url) { image = url.isEmpty ? nil : await Images.shared.load(url, size) }
    }
    /// Santa's hat: (0, 0) is the avatar's top left corner and 1 is its side, as on Android
    private struct Hat: View {
        let side: CGFloat
        var body: some View {
            Canvas { g, _ in
                func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x + 0.2) * side, y: (y + 0.4) * side) }
                func ball(_ x: Double, _ y: Double, _ r: Double, _ c: Color) { let o = p(x, y); g.fill(Path(ellipseIn: CGRect(x: o.x - r * side, y: o.y - r * side, width: 2 * r * side, height: 2 * r * side)), with: .color(c)) }
                var hat = Path()
                hat.move(to: p(0.08, 0.22)); hat.addCurve(to: p(1.11, 0.03), control1: p(0.32, -0.32), control2: p(0.53, -0.39))
                hat.addQuadCurve(to: p(0.78, 0.15), control: p(0.81, -0.06)); hat.closeSubpath()
                g.fill(hat, with: .linearGradient(Gradient(colors: [Color(hex: 0x9A1134), Color(hex: 0xF94551), Color(hex: 0xAD1331)]), startPoint: p(0.12, 0), endPoint: p(0.92, 0.04)))
                for i in 0...20 {
                    let f = Double(i) / 20, x = 0.08 + 0.73 * f, y = 0.23 - 0.13 * f - 0.045 * sin(f * .pi)
                    ball(x, y, 0.087, Color(hex: 0xCFDFEC)); ball(x, y - 0.019, 0.079, .white)
                }
                ball(1.04, 0.045, 0.104, Color(hex: 0xDCEAF6)); ball(1.03, 0.023, 0.09, .white)
            }
            .frame(width: side * 1.5, height: side * 0.8).offset(x: -0.2 * side, y: -0.4 * side)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

struct NewYear: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { c in
            let day = Calendar.current.dateComponents([.month, .day, .year], from: c.date)
            let eve = day.month == 12 && day.day == 31
            if eve || (day.month == 1 && day.day == 1) {
                HStack(spacing: 14) {
                    WaveView(mode: 5, playing: true).frame(width: 80, height: 80)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(eve ? "До Нового года" : "С Новым годом!").font(.semi(16)).foregroundStyle(Color(hex: 0xFFDB92))
                        if eve, let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: c.date)) {
                            let left = Int(midnight.timeIntervalSince(c.date).rounded(.up))
                            Text(String(format: "%02d:%02d:%02d", left / 3600, left / 60 % 60, left % 60)).font(.hero(26)).monospacedDigit()
                        } else { Text(String(day.year ?? 0)).font(.hero(26)) }
                    }.foregroundStyle(.white)
                    Spacer()
                }.padding(12).background(LinearGradient(colors: [Color(hex: 0x103E4C), Color(hex: 0x252449)], startPoint: .leading, endPoint: .trailing), in: .rect(cornerRadius: 22)).padding(.horizontal, 20).padding(.top, 8)
            }
        }
    }
}

/// The m of the icon, drawn: for the choice of icons.
struct BrandMark: View {
    let icon: AppIcon
    var body: some View {
        Canvas { g, size in
            let k = size.width / 1024, s = 16.4 * k, ox = 240.6 * k, oy = 223 * k
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
            g.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: icon.back), center: CGPoint(x: size.width * 0.65, y: size.height * 0.28), startRadius: 0, endRadius: size.width))
            var m = Path()
            m.move(to: p(3.5, 28.5)); m.addLine(to: p(3.5, 12.8))
            m.addArc(center: p(9.9, 12.8), radius: 6.4 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            m.addLine(to: p(16.3, 28.5)); m.move(to: p(16.3, 12.8))
            m.addArc(center: p(22.7, 12.8), radius: 6.4 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            m.addLine(to: p(29.1, 27.7))
            g.stroke(m, with: .color(icon.ink), style: StrokeStyle(lineWidth: 4.6 * s, lineCap: .round, lineJoin: .round))
            var c = g
            c.translateBy(x: p(26.03, 28.8).x, y: p(26.03, 28.8).y); c.rotate(by: .degrees(-24))
            c.fill(Path(ellipseIn: CGRect(x: -5.6 * s, y: -4 * s, width: 11.2 * s, height: 8 * s)), with: .color(icon.ink))
        }.aspectRatio(1, contentMode: .fit)
    }
}

/// The icons of the Home Screen: the same colours as on Android. The pictures are made by icons.mjs.
struct AppIcon: Identifiable, Hashable {
    /// nil is the usual icon
    let id: String?, name: String, ink: Color, back: [Color]
    static let keys = ["pink", "red", "orange", "yellow", "lime", "green", "teal", "sky", "blue", "violet"]
    static func all(solid: Bool) -> [AppIcon] {
        zip(keys, Look.accents).map { key, accent in
            let c = Color(hex: accent.1)
            return solid ? AppIcon(id: "\(key)-solid", name: accent.0 + ", яркая", ink: Look.onAccent, back: [c.mix(with: .white, by: 0.3), c, c.mix(with: .black, by: 0.25)])
                : AppIcon(id: key == "pink" ? nil : key, name: accent.0, ink: c, back: [c.mix(with: Look.canvas, by: 0.72), Color(hex: 0x1B1122), Look.canvas])
        }
    }
    /// the letter alone in the colour of the app, for the corner of the home page
    static func mark(_ c: Color) -> AppIcon { AppIcon(id: nil, name: "", ink: c, back: [.clear, .clear]) }
    static let festive = [
        AppIcon(id: "santa", name: "Санта", ink: Color(hex: 0xFFF4F4), back: [Color(hex: 0xD92B45), Color(hex: 0x8E1231), Color(hex: 0x4A0A1E)]),
        AppIcon(id: "ice", name: "Лёд", ink: Color(hex: 0xC7F7FF), back: [Color(hex: 0x2B6C8F), Color(hex: 0x123A57), Color(hex: 0x0A1D33)]),
        AppIcon(id: "pine", name: "Хвоя", ink: Color(hex: 0xFFE3A1), back: [Color(hex: 0x1F6A4A), Color(hex: 0x0E3B2B), Color(hex: 0x071F18)]),
    ]
}

/// The owner's crown.
struct Crown: View {
    var side: CGFloat = 20
    static let gold = Color(hex: 0xFFD787)
    var body: some View {
        Image(systemName: "crown.fill").font(.system(size: side)).foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFF3BD), Crown.gold, Color(hex: 0xC07A1E)], startPoint: .top, endPoint: .bottom)).accessibilityLabel("Владелец проекта")
    }
}

/// Fonts a person may pick for their name.
enum NameFont {
    static let all = [("", "Обычный"), ("medeo", "Medeo"), ("pixelify", "Pixelify"), ("playfair", "Playfair"), ("barcode", "Barcode"), ("broken-fax", "Broken Fax"), ("comic", "Comic")]
    static func of(_ id: String, _ size: CGFloat) -> Font {
        switch id {
        case "medeo-pixel", "pixelify": .custom("PixelifySans-Regular", size: size).weight(.semibold)
        case "playfair": .custom("Playfair-5ptSemiExpandedLight", size: size).weight(.bold)
        case "barcode": .custom("LibreBarcode128Text-Regular", size: size * 1.5)
        case "broken-fax": .custom("RubikBrokenFax-Regular", size: size)
        case "comic": .custom("ComicNeue-Bold", size: size)
        default: .hero(size)
        }
    }
}
