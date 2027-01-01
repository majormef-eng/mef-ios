import SwiftUI

struct Avatar: View {
    let url: String, name: String
    var side: CGFloat
    var hat = false
    @State private var image: UIImage?
    var body: some View {
        let size = side > 60 ? 400 : 160
        Circle().fill(Look.raised)
            .overlay { Text(name.prefix(1).uppercased()).font(.system(size: side * 0.42, weight: .bold)).foregroundStyle(.white) }
            .overlay { if let image = image ?? Images.shared.ready(url, size) { Image(uiImage: image).resizable().scaledToFill().frame(width: side, height: side).clipShape(.circle).transition(.opacity) } }
            .frame(width: side, height: side)
            .overlay { if hat && Store.shared.winter { Hat().frame(width: side, height: side) } }
            .task(id: url) { let i = url.isEmpty ? nil : await Images.shared.load(url, size); withAnimation(.easeOut(duration: 0.2)) { image = i } }
    }
}

/// Santa's hat in three flat shapes. (0, 0) is the corner of the picture under it and 1 is its side.
struct Hat: View {
    var body: some View {
        Canvas { g, size in
            let s = size.width / 1.6
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x + 0.3) * s, y: (y + 0.45) * s) }
            var cap = Path()
            cap.move(to: p(0.13, 0.17)); cap.addCurve(to: p(0.70, -0.27), control1: p(0.20, -0.14), control2: p(0.42, -0.31))
            cap.addCurve(to: p(1.05, 0.16), control1: p(0.90, -0.24), control2: p(1.02, -0.06))
            cap.addCurve(to: p(0.80, -0.02), control1: p(0.98, 0.06), control2: p(0.90, -0.01)); cap.addLine(to: p(0.84, 0.10)); cap.closeSubpath()
            g.fill(cap, with: .color(Color(hex: 0xD8283C)))
            // the side that is turned away
            var fold = Path()
            fold.move(to: p(0.70, -0.27)); fold.addCurve(to: p(1.05, 0.16), control1: p(0.90, -0.24), control2: p(1.02, -0.06)); fold.addCurve(to: p(0.80, -0.02), control1: p(0.98, 0.06), control2: p(0.90, -0.01))
            fold.addCurve(to: p(0.70, -0.27), control1: p(0.80, -0.12), control2: p(0.77, -0.21))
            g.fill(fold, with: .color(Color(hex: 0xA81A2E)))
            var brim = g
            brim.translateBy(x: p(0.49, 0.125).x, y: p(0.49, 0.125).y); brim.rotate(by: .degrees(-7))
            brim.fill(Path(roundedRect: CGRect(x: -0.44 * s, y: -0.095 * s, width: 0.88 * s, height: 0.19 * s), cornerRadius: 0.095 * s), with: .color(.white))
            let ball = p(1.05, 0.20)
            g.fill(Path(ellipseIn: CGRect(x: ball.x - 0.105 * s, y: ball.y - 0.105 * s, width: 0.21 * s, height: 0.21 * s)), with: .color(.white))
        }
        .modifier(Wide()).allowsHitTesting(false).accessibilityHidden(true)
    }
    /// the hat is wider than the head
    private struct Wide: ViewModifier { func body(content: Content) -> some View { GeometryReader { g in content.frame(width: g.size.width * 1.6, height: g.size.width * 1.6).offset(x: -0.3 * g.size.width, y: -0.45 * g.size.width) } } }
}

struct HolidayCorner: View {
    var body: some View {
        HolidayGreeting().frame(width: 174)
            .padding(.leading, 18).padding(.top, 80)
            .allowsHitTesting(false)
    }
}

struct HolidayGreeting: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var scene
    var body: some View {
        let still = reduce || scene != .active || Economy.shared.calm || Store.shared.power == .low
        TimelineView(.animation(minimumInterval: 0.05, paused: still)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6)
            ZStack(alignment: .top) {
                Garland(moving: !still).frame(height: 34)
                HStack(spacing: 4) {
                    ForEach(Array(tr("С Новым \(2027) годом!").split(separator: " ").enumerated()), id: \.offset) { part in
                        let progress = still ? 1 : min(1, max(0, (phase - Double(part.offset) * 0.13) * 3))
                        Text(String(part.element))
                            .opacity(0.35 + 0.65 * progress)
                            .offset(y: (1 - progress) * 5)
                    }
                }
                .font(.semi(14)).lineLimit(1).minimumScaleFactor(0.65)
                .foregroundStyle(.white).shadow(color: .black, radius: 4)
                .padding(.top, 34)
            }.frame(height: 58)
        }.allowsHitTesting(false)
    }
}

private struct Garland: View {
    let moving: Bool
    private static let colours = [0xFF5A5F, 0xFFC94D, 0x4CD787, 0x5AA9FF, 0xFF8FC8].map { Color(hex: $0) }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moving)) { c in
            let t = moving ? c.date.timeIntervalSinceReferenceDate : 0
            Canvas { g, size in
                func y(_ x: Double) -> Double { let u = (x / size.width * 2).truncatingRemainder(dividingBy: 1); return 5 + 9 * 4 * u * (1 - u) }
                var wire = Path()
                for i in 0...60 { let x = size.width * Double(i) / 60, p = CGPoint(x: x, y: i == 60 ? 5 : y(x)); i == 0 ? wire.move(to: p) : wire.addLine(to: p) }
                g.stroke(wire, with: .color(.white.opacity(0.28)), lineWidth: 1.2)
                for i in 0..<8 {
                    let x = size.width * (Double(i) + 0.5) / 8, at = CGPoint(x: x, y: y(x) + 7), c = Garland.colours[i % 5]
                    let light = moving ? 0.55 + 0.45 * sin(t * 2.1 - Double(i) * 0.95) : 0.85
                    g.fill(Path(ellipseIn: CGRect(x: at.x - 13, y: at.y - 13, width: 26, height: 26)), with: .radialGradient(Gradient(colors: [c.opacity(0.5 * max(0, light)), .clear]), center: at, startRadius: 1, endRadius: 13))
                    g.fill(Path(roundedRect: CGRect(x: at.x - 1.8, y: at.y - 8, width: 3.6, height: 4), cornerRadius: 1), with: .color(.white.opacity(0.4)))
                    g.fill(Path(ellipseIn: CGRect(x: at.x - 3.8, y: at.y - 4.6, width: 7.6, height: 10)), with: .color(c.mix(with: .black, by: 0.45 * (1 - max(0, light)))))
                }
            }
        }.accessibilityHidden(true)
    }
}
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
        zip(keys, Look.accents.dropFirst()).map { key, accent in
            let c = Color(hex: accent.1)
            return solid ? AppIcon(id: "\(key)-solid", name: accent.0 + tr(", яркая"), ink: Look.night, back: [c.mix(with: .white, by: 0.3), c, c.mix(with: .black, by: 0.25)])
                : AppIcon(id: key == "pink" ? nil : key, name: accent.0, ink: c, back: [c.mix(with: Look.night, by: 0.72), Color(hex: 0x1B1122), Look.night])
        }
    }
    /// the letter alone in the colour of the app, for the corner of the home page
    static func mark(_ c: Color) -> AppIcon { AppIcon(id: nil, name: "", ink: c, back: [.clear, .clear]) }
    static var festive: [AppIcon] { [
        AppIcon(id: "santa", name: tr("Санта"), ink: Color(hex: 0xFFF4F4), back: [Color(hex: 0xD92B45), Color(hex: 0x8E1231), Color(hex: 0x4A0A1E)]),
        AppIcon(id: "ice", name: tr("Лёд"), ink: Color(hex: 0xC7F7FF), back: [Color(hex: 0x2B6C8F), Color(hex: 0x123A57), Color(hex: 0x0A1D33)]),
        AppIcon(id: "pine", name: tr("Хвоя"), ink: Color(hex: 0xFFE3A1), back: [Color(hex: 0x1F6A4A), Color(hex: 0x0E3B2B), Color(hex: 0x071F18)]),
    ] }
}

/// The owner's crown: one flat shape in one colour, small, next to the name.
struct Crown: View {
    var side: CGFloat = 20
    static let gold = Color(hex: 0xF5C451)
    var body: some View { Shape().fill(Crown.gold).frame(width: side * 1.16, height: side).accessibilityLabel(tr("Владелец проекта")) }
    private struct Shape: SwiftUI.Shape {
        func path(in r: CGRect) -> Path {
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.width * x, y: r.height * y) }
            var c = Path()
            c.move(to: p(0.14, 0.74)); c.addLine(to: p(0.04, 0.27)); c.addQuadCurve(to: p(0.10, 0.23), control: p(0.03, 0.20)); c.addLine(to: p(0.29, 0.42))
            c.addLine(to: p(0.46, 0.09)); c.addQuadCurve(to: p(0.54, 0.09), control: p(0.50, 0.02)); c.addLine(to: p(0.71, 0.42))
            c.addLine(to: p(0.90, 0.23)); c.addQuadCurve(to: p(0.96, 0.27), control: p(0.97, 0.20)); c.addLine(to: p(0.86, 0.74)); c.closeSubpath()
            c.addRoundedRect(in: CGRect(x: r.width * 0.15, y: r.height * 0.82, width: r.width * 0.70, height: r.height * 0.13), cornerSize: CGSize(width: r.height * 0.05, height: r.height * 0.05))
            return c
        }
    }
}

/// Fonts a person may pick for their name.
@MainActor enum NameFont {
    static var all: [(String, String)] { [("", tr("Обычный")), ("medeo", "Medeo"), ("pixelify", "Pixelify"), ("playfair", "Playfair"), ("barcode", "Barcode"), ("broken-fax", "Broken Fax"), ("comic", "Comic")] }
    static func of(_ id: String, _ size: CGFloat) -> Font {
        switch id {
        case "medeo-pixel", "pixelify": .custom("PixelifySans-Regular", size: size)
        case "playfair": .custom("Playfair-5ptSemiExpandedLight", size: size)
        case "barcode": .custom("LibreBarcode128Text-Regular", size: size * 1.5)
        case "broken-fax": .custom("RubikBrokenFax-Regular", size: size)
        case "comic": .custom("ComicNeue-Bold", size: size)
        default: .hero(size)
        }
    }
}
