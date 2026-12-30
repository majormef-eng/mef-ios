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

/// The board that counts the year down: from the first of December until midnight, then a week of greetings.
struct NewYear: View {
    /// another moment instead of now: for the pictures of the cloud's simulator
    @MainActor static var shift: TimeInterval = 0
    @State private var seen = true
    @State private var salute: Date?
    @State private var before = false
    @Environment(\.accessibilityReduceMotion) private var still
    private var calm: Bool { still || Economy.shared.calm || Store.shared.power == .low }
    private static let gold = Color(hex: 0xFFD479)
    var body: some View {
        let start = Date(timeIntervalSinceReferenceDate: Date.now.timeIntervalSinceReferenceDate.rounded(.down))
        TimelineView(.periodic(from: start, by: 1)) { c in
            let now = c.date.addingTimeInterval(NewYear.shift), day = Calendar.current.dateComponents([.year, .month, .day], from: now)
            let year = day.year ?? 0, count = day.month == 12, greet = day.month == 1 && (day.day ?? 9) <= 7
            if count || greet {
                VStack(spacing: 0) {
                    Garland(moving: seen && !calm).frame(height: 38)
                    Group { if count { board(now, year) } else { greeting(year) } }.padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 18)
                }
                .frame(maxWidth: .infinity).foregroundStyle(.white).clipShape(.rect(cornerRadius: 26, style: .continuous)).pane(26, tint: Color(hex: 0x3A0F1C).opacity(0.35))
                .overlay { if let salute, !calm { Salute(from: salute).allowsHitTesting(false) } }
                .contentShape(.rect).onTapGesture { if greet { fire() } }
                .onScrollVisibilityChange(threshold: 0.05) { seen = $0 }
                // midnight came while somebody was looking
                .onChange(of: greet) { old, new in if new, !old { fire() } }
                .accessibilityElement(children: .combine)
            }
        }
    }
    private func fire() {
        let at = Date.now
        salute = at
        Task { try? await Task.sleep(for: .seconds(8)); if salute == at { salute = nil } }
    }
    @ViewBuilder private func board(_ now: Date, _ year: Int) -> some View {
        let cal = Calendar.current, end = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? now
        let left = max(0, Int(end.timeIntervalSince(now).rounded(.up))), days = left / 86400
        let begin = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now, gone = now.timeIntervalSince(begin) / max(1, end.timeIntervalSince(begin))
        VStack(spacing: 14) {
            Text(tr("До \(String(year + 1)) года")).font(.bold(19)).tracking(-0.3)
            if left <= 10 {
                Text("\(left)").font(.system(size: 104, weight: .heavy, design: .rounded)).monospacedDigit().foregroundStyle(NewYear.gold).id(left)
                    .transition(calm ? .opacity : .asymmetric(insertion: .scale(scale: 1.7).combined(with: .opacity), removal: .scale(scale: 0.5).combined(with: .opacity)))
                    .frame(height: 104).animation(calm ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.4), value: left)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    if days > 0 { tile(days, word(days, "день", "дня", "дней")) }
                    tile(left / 3600 % 24, word(left / 3600 % 24, "час", "часа", "часов"))
                    tile(left / 60 % 60, word(left / 60 % 60, "минута", "минуты", "минут"))
                    tile(left % 60, word(left % 60, "секунда", "секунды", "секунд"))
                }
            }
            HStack(spacing: 10) {
                Text(String(year)).foregroundStyle(.white.opacity(0.6))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule().fill(LinearGradient(colors: [Color(hex: 0xE8A33D), NewYear.gold], startPoint: .leading, endPoint: .trailing)).frame(width: max(5, g.size.width * gone))
                    }
                }.frame(height: 5)
                Text(String(year + 1)).foregroundStyle(NewYear.gold)
            }.font(.semi(13)).monospacedDigit()
        }
    }
    private func tile(_ n: Int, _ name: String) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) { Digit(n: n / 10, calm: calm); Digit(n: n % 10, calm: calm) }
                .frame(maxWidth: .infinity).frame(height: 70).background(.white.opacity(0.1), in: .rect(cornerRadius: 16, style: .continuous))
                .overlay { Rectangle().fill(.black.opacity(0.28)).frame(height: 1) }.clipShape(.rect(cornerRadius: 16, style: .continuous))
            Text(name).font(.medium(12.5)).foregroundStyle(.white.opacity(0.66)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
    private func greeting(_ year: Int) -> some View {
        VStack(spacing: 2) {
            Text(tr("С Новым \(String(year)) годом!")).font(.bold(22)).tracking(-0.4).multilineTextAlignment(.center)
            Text(String(year)).font(.system(size: 76, weight: .heavy, design: .rounded)).monospacedDigit().tracking(-2)
                .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFF1C9), NewYear.gold, Color(hex: 0xE39B2F)], startPoint: .top, endPoint: .bottom)).frame(height: 84)
        }.padding(.top, 6)
    }
}
/// One digit that rolls down when it changes; its neighbours do not move.
private struct Digit: View {
    let n: Int, calm: Bool
    var body: some View {
        ZStack {
            Text("\(n)").font(.system(size: 42, weight: .bold, design: .rounded)).monospacedDigit().id(n)
                .transition(calm ? .opacity : .asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .move(edge: .bottom).combined(with: .opacity)))
        }.frame(width: 28, height: 70).clipped().animation(calm ? .easeInOut(duration: 0.2) : .spring(duration: 0.42, bounce: 0.12), value: n)
    }
}
/// A wire with thirteen lamps that glow one after another.
private struct Garland: View {
    let moving: Bool
    private static let colours = [0xFF5A5F, 0xFFC94D, 0x4CD787, 0x5AA9FF, 0xFF8FC8].map { Color(hex: $0) }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moving)) { c in
            let t = moving ? c.date.timeIntervalSinceReferenceDate : 0
            Canvas { g, size in
                // three bows of wire from edge to edge
                func y(_ x: Double) -> Double { let u = (x / size.width * 3).truncatingRemainder(dividingBy: 1); return 5 + 15 * 4 * u * (1 - u) }
                var wire = Path()
                for i in 0...60 { let x = size.width * Double(i) / 60, p = CGPoint(x: x, y: i == 60 ? 5 : y(x)); i == 0 ? wire.move(to: p) : wire.addLine(to: p) }
                g.stroke(wire, with: .color(.white.opacity(0.28)), lineWidth: 1.2)
                for i in 0..<13 {
                    let x = size.width * (Double(i) + 0.5) / 13, at = CGPoint(x: x, y: y(x) + 7), c = Garland.colours[i % 5]
                    let light = moving ? 0.55 + 0.45 * sin(t * 2.1 - Double(i) * 0.95) : 0.85
                    g.fill(Path(ellipseIn: CGRect(x: at.x - 13, y: at.y - 13, width: 26, height: 26)), with: .radialGradient(Gradient(colors: [c.opacity(0.5 * max(0, light)), .clear]), center: at, startRadius: 1, endRadius: 13))
                    g.fill(Path(roundedRect: CGRect(x: at.x - 1.8, y: at.y - 8, width: 3.6, height: 4), cornerRadius: 1), with: .color(.white.opacity(0.4)))
                    g.fill(Path(ellipseIn: CGRect(x: at.x - 3.8, y: at.y - 4.6, width: 7.6, height: 10)), with: .color(c.mix(with: .black, by: 0.45 * (1 - max(0, light)))))
                }
            }
        }.accessibilityHidden(true)
    }
}
/// Eight seconds of fireworks. Every spark is a function of the time alone: nothing is kept between two pictures.
private struct Salute: View {
    let from: Date
    var body: some View {
        TimelineView(.animation) { c in
            Canvas { g, size in
                let t = c.date.timeIntervalSince(from)
                for n in 0..<16 {
                    let u = t - Double(n) * 0.4
                    guard u > 0, u < 1.7 else { continue }
                    func chance(_ k: Int) -> Double { let v = sin(Double(n * 127 + k * 311) * 12.9898) * 43758.5453; return v - v.rounded(.down) }
                    let centre = CGPoint(x: size.width * (0.12 + 0.76 * chance(1)), y: size.height * (0.12 + 0.5 * chance(2))), tone = [Color(hex: 0xFFD479), Color(hex: 0xFF7A90), Color(hex: 0x7FD0FF), Color(hex: 0x9BF0B0), .white][n % 5]
                    let wide = 50 + 60 * chance(3), out = 1 - exp(-3.2 * u), fade = max(0, 1 - u / 1.7)
                    for i in 0..<34 {
                        let a = Double(i) / 34 * 2 * .pi + chance(4), r = wide * out * (0.55 + 0.45 * chance(i + 5))
                        let p = CGPoint(x: centre.x + cos(a) * r, y: centre.y + sin(a) * r + 34 * u * u), s = 1.4 + 1.8 * fade
                        g.fill(Path(ellipseIn: CGRect(x: p.x - s, y: p.y - s, width: s * 2, height: s * 2)), with: .color(tone.opacity(fade)))
                    }
                }
            }
        }.accessibilityHidden(true)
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
