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

/// The last hours of the year.
struct NewYear: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { c in
            let day = Calendar.current.dateComponents([.month, .day, .year], from: c.date), eve = day.month == 12 && day.day == 31
            if eve || (day.month == 1 && day.day == 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(eve ? "До Нового года" : "С Новым годом!").font(.semi(16)).foregroundStyle(Look.soft)
                    Spacer()
                    if eve, let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: c.date)) {
                        let left = Int(midnight.timeIntervalSince(c.date).rounded(.up))
                        Text(String(format: "%02d:%02d:%02d", left / 3600, left / 60 % 60, left % 60)).font(.bold(28)).monospacedDigit().contentTransition(.numericText(countsDown: true)).animation(.smooth(duration: 0.3), value: left)
                    } else { Text(String(day.year ?? 0)).font(.bold(28)) }
                }.foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 12).pane().padding(.horizontal, Look.side).padding(.top, 14)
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
        zip(keys, Look.accents.dropFirst()).map { key, accent in
            let c = Color(hex: accent.1)
            return solid ? AppIcon(id: "\(key)-solid", name: accent.0 + ", яркая", ink: Look.night, back: [c.mix(with: .white, by: 0.3), c, c.mix(with: .black, by: 0.25)])
                : AppIcon(id: key == "pink" ? nil : key, name: accent.0, ink: c, back: [c.mix(with: Look.night, by: 0.72), Color(hex: 0x1B1122), Look.night])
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

/// The owner's crown: one flat shape in one colour, small, next to the name.
struct Crown: View {
    var side: CGFloat = 20
    static let gold = Color(hex: 0xF5C451)
    var body: some View { Shape().fill(Crown.gold).frame(width: side * 1.16, height: side).accessibilityLabel("Владелец проекта") }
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
    static let all = [("", "Обычный"), ("medeo", "Medeo"), ("pixelify", "Pixelify"), ("playfair", "Playfair"), ("barcode", "Barcode"), ("broken-fax", "Broken Fax"), ("comic", "Comic")]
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
