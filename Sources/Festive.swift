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
    @State private var bare = false
    /// the board sways a little, so that its depth is seen
    @State private var lean = false
    @Environment(\.accessibilityReduceMotion) private var still
    private var calm: Bool { still || Economy.shared.calm || Store.shared.power == .low }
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
                .frame(maxWidth: .infinity).foregroundStyle(.white)
                .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(LinearGradient(colors: [Color(hex: 0x2B2F3B), Color(hex: 0x12141B)], startPoint: .top, endPoint: .bottom)) }
                .clipShape(.rect(cornerRadius: 26, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.05), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
                // its side, seen from a little above
                .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(hex: 0x07080C)).offset(y: 6) }
                .shadow(color: .black.opacity(0.55), radius: 18, y: 14)
                .overlay { if let salute, !calm { Snowburst(from: salute, year: String(year)).padding(-56).allowsHitTesting(false) } }
                .rotation3DEffect(.degrees(calm ? 0 : lean ? 3 : -3), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .rotation3DEffect(.degrees(calm ? 0 : lean ? -1.5 : 1.5), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .animation(calm ? nil : .easeInOut(duration: 3.5).repeatForever(autoreverses: true), value: lean)
                .onAppear { lean = true }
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
        salute = at; bare = true
        // the number itself stands before the last sparks have left it
        Task { try? await Task.sleep(for: .seconds(5.6)); if salute == at { bare = false } }
        Task { try? await Task.sleep(for: .seconds(9)); if salute == at { salute = nil } }
    }
    @ViewBuilder private func board(_ now: Date, _ year: Int) -> some View {
        let cal = Calendar.current, end = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? now
        let left = max(0, Int(end.timeIntervalSince(now).rounded(.up))), days = left / 86400
        let begin = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now, gone = now.timeIntervalSince(begin) / max(1, end.timeIntervalSince(begin))
        VStack(spacing: 14) {
            Text(tr("До \(String(year + 1)) года")).font(.bold(19)).tracking(-0.3)
            if left <= 10 {
                Solid(text: "\(left)", size: 104).id(left)
                    .transition(calm ? .opacity : .asymmetric(insertion: .scale(scale: 0.25).combined(with: .opacity), removal: .scale(scale: 1.9).combined(with: .opacity)))
                    .frame(height: 108).animation(calm ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.4), value: left)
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
                        Capsule().fill(LinearGradient(colors: [.white.opacity(0.5), .white], startPoint: .leading, endPoint: .trailing)).frame(width: max(5, g.size.width * gone))
                    }
                }.frame(height: 5)
                Text(String(year + 1)).foregroundStyle(.white)
            }.font(.semi(13)).monospacedDigit()
        }
    }
    private func tile(_ n: Int, _ name: String) -> some View {
        VStack(spacing: 11) {
            HStack(spacing: 3) { Flap(n: n / 10, calm: calm); Flap(n: n % 10, calm: calm) }
            Text(name).font(.medium(12.5)).foregroundStyle(.white.opacity(0.66)).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity)
    }
    private func greeting(_ year: Int) -> some View {
        VStack(spacing: 4) {
            Text(tr("С Новым \(String(year)) годом!")).font(.bold(22)).tracking(-0.4).multilineTextAlignment(.center)
            // while the snow makes the number, the number itself comes slowly after it
            Solid(text: String(year), size: 78).frame(height: 92).opacity(bare && !calm ? 0 : 1).animation(.easeInOut(duration: 1.2), value: bare)
        }.padding(.top, 6)
    }
}
/// White figures with a thickness: layers behind them, each a little lower and darker.
private struct Solid: View {
    let text: String, size: CGFloat
    var body: some View {
        let word = Text(text).font(.system(size: size, weight: .heavy, design: .rounded)).monospacedDigit().tracking(-2)
        word.foregroundStyle(LinearGradient(colors: [.white, Color(hex: 0xDCE8F6), Color(hex: 0xAFC3DA)], startPoint: .top, endPoint: .bottom))
            .background { ZStack { ForEach(1..<6, id: \.self) { i in word.foregroundStyle(Color(hex: 0x5E7088).mix(with: .black, by: Double(i) * 0.1)).offset(y: CGFloat(i) * 1.1) } } }
            .shadow(color: .white.opacity(0.35), radius: 14).shadow(color: .black.opacity(0.5), radius: 10, y: 10)
    }
}
/// One card of a flip board. Its upper half falls towards you and lands as the lower half of the next figure.
private struct Flap: View {
    let n: Int, calm: Bool
    /// what stands now, what falls, and how far: 0...1 the upper half, 1...2 the lower one
    @State private var old: Int?
    @State private var turn = 2.0
    var body: some View {
        FlapFace(n: n, before: old ?? n, turn: turn).frame(maxWidth: 36)
            .onChange(of: n) { was, _ in
                guard !calm else { return }
                old = was; turn = 0
                withAnimation(.easeIn(duration: 0.17)) { turn = 1 } completion: {
                    withAnimation(.spring(duration: 0.26, bounce: 0.25)) { turn = 2 } completion: { old = nil }
                }
            }
            .animation(calm ? .easeInOut(duration: 0.2) : nil, value: n)
    }
}
/// the card at one moment of its turn: made anew for every picture of the movement
private struct FlapFace: View, Animatable {
    let n: Int, before: Int
    var turn: Double
    nonisolated var animatableData: Double { get { turn } set { turn = newValue } }
    private static let tall: CGFloat = 66
    var body: some View {
        ZStack {
            // the thickness of the card and its shadow on the board
            ForEach(1..<5, id: \.self) { i in RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(hex: 0x05060A).mix(with: Color(hex: 0x2A2E3A), by: 0.6 - Double(i) * 0.12)).offset(y: CGFloat(i)) }.shadow(color: .black.opacity(0.6), radius: 5, y: 5)
            VStack(spacing: 0) { half(n, top: true); half(turn < 2 ? before : n, top: false) }
            if turn < 1 {
                half(before, top: true).overlay { Color.black.opacity(0.55 * turn) }.clipShape(Half.shape(true)).rotation3DEffect(.degrees(-90 * turn), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.7).offset(y: -FlapFace.tall / 4)
            } else if turn < 2 {
                half(n, top: false).overlay { Color.black.opacity(0.4 * (2 - turn)) }.clipShape(Half.shape(false)).rotation3DEffect(.degrees(90 * (2 - turn)), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.7).offset(y: FlapFace.tall / 4)
            }
            // the slit and its hinges
            Rectangle().fill(.black.opacity(0.75)).frame(height: 1.5)
            HStack { hinge; Spacer(minLength: 0); hinge }
        }.frame(height: FlapFace.tall)
    }
    private var hinge: some View { RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x4A5060)).frame(width: 2.5, height: 9) }
    private func half(_ n: Int, top: Bool) -> some View {
        Text("\(n)").font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(top ? .white : Color(hex: 0xE4EAF2)).fixedSize()
            .frame(maxWidth: .infinity).frame(height: FlapFace.tall).frame(height: FlapFace.tall / 2, alignment: top ? .top : .bottom)
            .background { LinearGradient(colors: top ? [Color(hex: 0x4B5264), Color(hex: 0x2C313E)] : [Color(hex: 0x232732), Color(hex: 0x31374A)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .top) { if top { Rectangle().fill(.white.opacity(0.35)).frame(height: 1) } }
            .clipShape(Half.shape(top))
    }
    private enum Half { static func shape(_ top: Bool) -> UnevenRoundedRectangle { top ? UnevenRoundedRectangle(topLeadingRadius: 9, topTrailingRadius: 9, style: .continuous) : UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous) } }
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
/// Midnight: snow and sparks come flying in a whirl, become the number of the new year, glimmer and fall as snow. All of it is
/// white. Every flake is a function of the time alone: nothing is kept between two pictures.
private struct Snowburst: View {
    let from: Date, year: String
    @State private var goals: [CGPoint] = []
    var body: some View {
        TimelineView(.animation) { c in
            Canvas { g, size in
                guard let flake = g.resolveSymbol(id: 0) else { return }
                let t = c.date.timeIntervalSince(from), middle = CGPoint(x: size.width / 2, y: size.height * 0.615), wide = min(size.width - 150, 228)
                func part(_ x: Double) -> Double { let v = min(1, max(0, x)); return v * v * (3 - 2 * v) }
                func chance(_ i: Int, _ k: Int) -> Double { let v = sin(Double(i * 131 + k * 317) * 12.9898) * 43758.5453; return v - v.rounded(.down) }
                for (i, goal) in goals.enumerated() {
                    // in its own moment it leaves the whirl and goes to its place
                    let come = part((t - chance(i, 1) * 1.1) / 2.1), a = chance(i, 2) * 2 * .pi + (1 - come) * 5.2, far = (1 - come) * (130 + 190 * chance(i, 3))
                    var x = middle.x + goal.x * wide + cos(a) * far, y = middle.y + goal.y * wide + sin(a) * far * 0.62
                    // and at the end it falls, swinging
                    let fall = max(0, t - 6.4 - chance(i, 4) * 0.9)
                    y += 42 * fall * fall + 14 * fall; x += sin(fall * 3 + Double(i)) * 11 * min(1, fall)
                    let light = part(t / 0.7) * (1 - part((fall - 0.5) / 1.3)) * (0.62 + 0.38 * sin(t * 5 + Double(i) * 1.7)), s = 5.5 + 6 * chance(i, 5) + 7 * (1 - come)
                    guard light > 0.01 else { continue }
                    var one = g
                    one.opacity = light
                    one.draw(flake, in: CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s))
                }
                // a soft wave of light in the moment the number is there
                let ring = (t - 2.7) / 1.5
                if ring > 0, ring < 1 { let r = 40 + 210 * part(ring); g.stroke(Path(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r * 0.5, width: r * 2, height: r)), with: .color(.white.opacity(0.35 * (1 - ring))), lineWidth: 2.5 * (1 - ring) + 0.5) }
            } symbols: { Circle().fill(RadialGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.28), .init(color: .white.opacity(0.28), location: 0.5), .init(color: .clear, location: 1)], center: .center, startRadius: 0, endRadius: 16)).frame(width: 32, height: 32).tag(0) }
        }
        .onAppear { goals = Snowburst.points(year) }.accessibilityHidden(true)
    }
    /// places inside the figures, the width of the number is 1
    private static func points(_ text: String) -> [CGPoint] {
        let w = 160, h = 60
        var px = [UInt8](repeating: 0, count: w * h)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        let base = UIFont.systemFont(ofSize: 60, weight: .heavy), font = UIFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 60)
        let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.white]), size = s.size()
        UIGraphicsPushContext(c)
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
        s.draw(at: CGPoint(x: (CGFloat(w) - size.width) / 2, y: (CGFloat(h) - size.height) / 2))
        UIGraphicsPopContext()
        let inside = px.indices.filter { px[$0] > 128 }
        guard !inside.isEmpty else { return [] }
        return (0..<420).map { i in let at = inside[(i * inside.count / 420 + i % 3) % inside.count]; return CGPoint(x: (Double(at % w) - Double(w) / 2) / Double(w), y: (Double(at / w) - Double(h) / 2) / Double(w)) }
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
