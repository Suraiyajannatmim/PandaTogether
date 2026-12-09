import SwiftUI

/// SwiftUI twin of the Panda's 240×240 LCD faces (same geometry as the firmware),
/// so what you pick on the phone is what the Panda shows.
struct LcdFace: View {
    var code: String = "idle"
    var color: String = "pink"
    var animated: Bool = true

    var body: some View {
        Group {
            if animated {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    FaceCanvas(spec: FaceSpec.spec(for: code), cheek: Theme.cheek(color), heart: Theme.heart(color),
                               t: context.date.timeIntervalSinceReferenceDate, animated: true)
                }
            } else {
                FaceCanvas(spec: FaceSpec.spec(for: code), cheek: Theme.cheek(color), heart: Theme.heart(color), t: 0.45, animated: false)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel(Text(Expressions.find(code)?.label ?? "Panda face"))
    }
}

/// What a Panda shows when no message is waiting (its display mode and the data it needs).
struct IdleInfo: Equatable {
    var mode = "clock"              // clock | face | days | anniversary | sleep | rotate
    var clock24 = false
    var tz = "Asia/Dhaka"
    var start: String?
    var anniversary: String?
}

/// SwiftUI twin of the firmware 6.1 idle screens: clock, day counter, anniversary countdown.
/// Faces (animated face, sleeping) reuse LcdFace.
struct LcdIdle: View {
    let info: IdleInfo
    var color: String = "pink"
    var animated: Bool = true

    var body: some View {
        let mode = effectiveMode
        Group {
            switch mode {
            case "clock":
                TimelineView(.everyMinute) { context in clock(context.date) }
            case "days", "anniversary":
                TimelineView(.everyMinute) { context in counter(mode, now: context.date) }
            case "sleep":
                LcdFace(code: "sleep", color: color, animated: animated)
            default:
                LcdFace(code: "idle", color: color, animated: animated)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Same fallbacks as the firmware: rotate starts on the clock; counters need a start date.
    private var effectiveMode: String {
        switch info.mode {
        case "rotate": return "clock"
        case "days": return info.start == nil ? "clock" : "days"
        case "anniversary": return (info.anniversary ?? info.start) == nil ? "clock" : "anniversary"
        default: return info.mode
        }
    }

    private var zone: TimeZone { TimeZone(identifier: info.tz) ?? TimeZone(identifier: "Asia/Dhaka")! }

    private func screen<Content: View>(@ViewBuilder _ content: @escaping (CGFloat) -> Content) -> some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                RoundedRectangle(cornerRadius: w * 0.14, style: .continuous).fill(Color.black)
                content(w)
            }
        }
    }

    private func clock(_ date: Date) -> some View {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.hour, .minute], from: date)
        let h = c.hour ?? 0, m = c.minute ?? 0
        let shownHour = info.clock24 ? h : (h % 12 == 0 ? 12 : h % 12)
        let time = info.clock24 ? String(format: "%02d:%02d", shownHour, m) : String(format: "%d:%02d", shownHour, m)
        let day = date.formatted(Date.FormatStyle(timeZone: zone).weekday(.wide))
        let full = date.formatted(Date.FormatStyle(timeZone: zone).day().month(.wide).year())
        return screen { w in
            VStack(spacing: w * 0.03) {
                Text(day).font(.system(size: w * 0.075, weight: .heavy, design: .rounded)).foregroundStyle(Theme.cheek(color))
                HStack(alignment: .top, spacing: w * 0.025) {
                    Text(time).font(.system(size: w * 0.26, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(.white)
                    if !info.clock24 {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("AM").foregroundStyle(h < 12 ? Color.white : Color.white.opacity(0.25))
                            Text("PM").foregroundStyle(h >= 12 ? Theme.cheek(color) : Color.white.opacity(0.25))
                        }
                        .font(.system(size: w * 0.06, weight: .heavy, design: .rounded))
                        .padding(.top, w * 0.04)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                Text(full).font(.system(size: w * 0.06, weight: .bold, design: .rounded)).foregroundStyle(Color.white.opacity(0.75))
            }
            .padding(w * 0.06)
        }
        .accessibilityLabel(Text("Clock showing \(time)"))
    }

    private func counter(_ mode: String, now: Date) -> some View {
        let today = DateMath.today(in: info.tz, now: now)
        var big = "", top = "", bottom = ""
        if mode == "days", let start = info.start {
            top = "Day"; big = DateMath.dayNumber(start: start, today: today).formatted(); bottom = "together"
        } else if let base = info.anniversary ?? info.start, let next = DateMath.nextYearly(base, today: today) {
            if next.days == 0 { top = "Happy"; big = "♥"; bottom = "anniversary!" }
            else { top = next.days == 1 ? "day until our" : "days until our"; big = "\(next.days)"; bottom = "anniversary" }
        }
        return screen { w in
            VStack(spacing: w * 0.03) {
                Image(systemName: "heart.fill").font(.system(size: w * 0.08)).foregroundStyle(Theme.heart(color))
                Text(top).font(.system(size: w * 0.07, weight: .bold, design: .rounded)).foregroundStyle(Color.white.opacity(0.6))
                Text(big).font(.system(size: w * 0.22, weight: .black, design: .rounded).monospacedDigit()).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(bottom).font(.system(size: w * 0.08, weight: .heavy, design: .rounded)).foregroundStyle(Theme.cheek(color))
            }
            .padding(w * 0.06)
        }
    }
}

/// The physical robot: white head, black ears, the LCD as its face.
struct PandaHead: View {
    var code: String = "idle"
    var color: String = "pink"
    var size: CGFloat = 120
    var animated: Bool = true
    var online: Bool = true
    /// When set and nothing is waiting (code "idle"), the head shows this display mode.
    var idle: IdleInfo? = nil

    var body: some View {
        ZStack(alignment: .top) {
            HStack {
                Circle().fill(Color(hex: 0x2A2233)).frame(width: size * 0.34, height: size * 0.34)
                Spacer()
                Circle().fill(Color(hex: 0x2A2233)).frame(width: size * 0.34, height: size * 0.34)
            }
            .padding(.horizontal, size * 0.02)
            RoundedRectangle(cornerRadius: size * 0.42, style: .continuous)
                .fill(Color(hex: 0xFFFBFC))
                .shadow(color: Theme.heart(color).opacity(0.35), radius: size * 0.08, y: size * 0.05)
                .frame(width: size, height: size * 0.9)
                .overlay(screen
                    .frame(width: size * 0.66)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.12, style: .continuous))
                )
                .offset(y: size * 0.14)
        }
        .frame(width: size, height: size * 1.04, alignment: .top)
        .saturation(online ? 1 : 0.4)
        .opacity(online ? 1 : 0.8)
    }

    @ViewBuilder private var screen: some View {
        if code == "idle", let idle {
            LcdIdle(info: idle, color: color, animated: animated && online)
        } else {
            LcdFace(code: code, color: color, animated: animated && online)
        }
    }
}

// MARK: - Face model (mirrors drawExpression() in the firmware)

enum EyeKind { case open, wide, teary, sad, angry, side, happy, closed, sleepy, heart, star }
enum MouthKind { case smile, big, flat, frown, pout, o, small, kiss, wavy, drool }
enum Fx { case none, hearts, tears, kiss, hug, sweat, sun, moon, bubbles, question, phone, bowl, zzz, steam, sparkles, confetti, medal, care, glass, letter }

struct FaceSpec {
    var l: EyeKind = .open, r: EyeKind = .open
    var mouth: MouthKind = .smile
    var blush = 1
    var lookX: CGFloat = 0, lookY: CGFloat = 0
    var fx: Fx = .none
    var cheek: Color? = nil

    static func spec(for code: String) -> FaceSpec {
        switch code {
        case "LOVE": return FaceSpec(l: .heart, r: .heart, mouth: .big, blush: 2, fx: .hearts)
        case "MISS": return FaceSpec(l: .teary, r: .teary, mouth: .pout, lookY: 6, fx: .tears)
        case "KISS": return FaceSpec(l: .happy, r: .closed, mouth: .kiss, blush: 2, fx: .kiss)
        case "HUG": return FaceSpec(l: .happy, r: .happy, mouth: .smile, blush: 2, fx: .hug)
        case "SORRY": return FaceSpec(l: .sad, r: .sad, mouth: .wavy, lookY: 8, fx: .sweat)
        case "MORNING": return FaceSpec(l: .happy, r: .happy, mouth: .big, fx: .sun)
        case "NIGHT": return FaceSpec(l: .sleepy, r: .sleepy, mouth: .small, fx: .moon)
        case "THINKING": return FaceSpec(mouth: .flat, lookX: 10, lookY: -10, fx: .bubbles)
        case "OKAY": return FaceSpec(l: .wide, r: .wide, mouth: .o, fx: .question)
        case "CALL": return FaceSpec(l: .wide, r: .wide, mouth: .o, fx: .phone)
        case "HUNGRY": return FaceSpec(mouth: .drool, lookY: 10, fx: .bowl)
        case "SLEEPY": return FaceSpec(l: .closed, r: .closed, mouth: .o, fx: .zzz)
        case "ANGRY": return FaceSpec(l: .angry, r: .angry, mouth: .frown, blush: 0, fx: .steam, cheek: Color(hex: 0xFF3B3B))
        case "SAD": return FaceSpec(l: .sad, r: .sad, mouth: .frown, lookY: 6, fx: .tears)
        case "HAPPY": return FaceSpec(l: .happy, r: .happy, mouth: .big, fx: .sparkles)
        case "JEALOUS": return FaceSpec(l: .side, r: .side, mouth: .pout, blush: 0, lookX: -12, fx: .sweat, cheek: Color(hex: 0x86F28A))
        case "EXCITED": return FaceSpec(l: .star, r: .star, mouth: .big, fx: .confetti)
        case "PROUD": return FaceSpec(l: .happy, r: .happy, mouth: .smile, blush: 2, fx: .medal)
        case "TAKECARE": return FaceSpec(l: .happy, r: .happy, mouth: .smile, fx: .care)
        case "WATER": return FaceSpec(mouth: .smile, fx: .glass)
        case "TEXT": return FaceSpec(fx: .letter)
        case "sleep": return FaceSpec(l: .closed, r: .closed, mouth: .small, fx: .zzz)
        default: return FaceSpec()
        }
    }
}

// MARK: - Drawing

private let white = Color.white
private let tearBlue = Color(hex: 0x62BCFF)
private let gold = Color(hex: 0xFFD43B)

struct FaceCanvas: View {
    let spec: FaceSpec
    let cheek: Color
    let heart: Color
    let t: Double
    let animated: Bool

    var body: some View {
        Canvas { g, size in
            let s = min(size.width, size.height) / 240
            g.scaleBy(x: s, y: s)
            g.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 240, height: 240), cornerRadius: 34), with: .color(Theme.screen))
            drawEye(&g, spec.l, cx: 73, side: -1)
            drawEye(&g, spec.r, cx: 167, side: 1)
            drawCheeks(&g)
            drawMouth(&g)
            drawFx(&g)
        }
    }

    // Helpers ---------------------------------------------------------------
    private func wave(_ period: Double) -> CGFloat { animated ? CGFloat(0.5 + 0.5 * sin(2 * .pi * t / period)) : 0.5 }
    private func phase(_ period: Double, offset: Double = 0) -> CGFloat {
        animated ? CGFloat((t + offset).truncatingRemainder(dividingBy: period) / period) : 0.5
    }
    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
    private func heartPath(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: x - 2 * r, y: y - r, width: 2 * r, height: 2 * r))
        p.addEllipse(in: CGRect(x: x, y: y - r, width: 2 * r, height: 2 * r))
        p.move(to: CGPoint(x: x - 2 * r, y: y + r / 3))
        p.addLine(to: CGPoint(x: x + 2 * r, y: y + r / 3))
        p.addLine(to: CGPoint(x: x, y: y + 2.5 * r))
        p.closeSubpath()
        return p
    }
    private func starPath(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        var p = Path()
        for i in 0..<10 {
            let a = -Double.pi / 2 + Double(i) * .pi / 5
            let rr = i % 2 == 0 ? r : r * 0.45
            let pt = CGPoint(x: x + CGFloat(cos(a)) * rr, y: y + CGFloat(sin(a)) * rr)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
    private func dropPath(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        var p = circle(x, y, r)
        p.move(to: CGPoint(x: x - r, y: y))
        p.addLine(to: CGPoint(x: x + r, y: y))
        p.addLine(to: CGPoint(x: x, y: y - 2 * r - 2))
        p.closeSubpath()
        return p
    }
    private func arc(_ x0: CGFloat, _ y0: CGFloat, _ cx: CGFloat, _ cy: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: x0, y: y0))
        p.addQuadCurve(to: CGPoint(x: x1, y: y1), control: CGPoint(x: cx, y: cy))
        return p
    }
    private func stroke(_ g: inout GraphicsContext, _ p: Path, _ w: CGFloat, _ c: Color = white) {
        g.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
    }

    // Eyes ------------------------------------------------------------------
    private func drawEye(_ g: inout GraphicsContext, _ kind: EyeKind, cx: CGFloat, side: CGFloat) {
        let x = cx + spec.lookX, y: CGFloat = 70 + spec.lookY
        switch kind {
        case .happy: stroke(&g, arc(x - 21, y + 10, x, y - 30, x + 21, y + 10), 8)
        case .closed: g.fill(Path(roundedRect: CGRect(x: x - 22, y: y, width: 44, height: 7), cornerRadius: 3.5), with: .color(white))
        case .sleepy: stroke(&g, arc(x - 20, y + 4, x, y + 28, x + 20, y + 4), 6)
        case .heart:
            let k = 1 + 0.18 * wave(1.1)
            g.fill(heartPath(x, y - 8, 12 * k), with: .color(heart))
        case .star:
            let k = 1 + 0.15 * wave(0.6)
            g.fill(starPath(x, y, 24 * k), with: .color(gold))
        default:
            let w: CGFloat = kind == .wide ? 54 : 46
            let full: CGFloat = kind == .wide ? 72 : 64
            // Natural blink every ~5 s (never in static previews).
            let blinkPhase = animated ? (t + Double(side) * 0.02).truncatingRemainder(dividingBy: 5.2) / 5.2 : 0
            let open: CGFloat = (blinkPhase > 0.93 && blinkPhase < 0.97) ? 0.1 : 1
            let h = max(7, full * open)
            g.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: min(w, h) / 2), with: .color(white))
            guard h > 20 else { return }
            let top = y - h / 2
            switch kind {
            case .sad:
                var p = Path()
                p.move(to: CGPoint(x: x - side * (w / 2 + 2), y: top - 2))
                p.addLine(to: CGPoint(x: x + side * (w / 2 + 2), y: top - 2))
                p.addLine(to: CGPoint(x: x - side * (w / 2 + 2), y: top + 22))
                p.closeSubpath()
                g.fill(p, with: .color(Theme.screen))
            case .angry:
                var p = Path()
                p.move(to: CGPoint(x: x - side * (w / 2 + 2), y: top - 2))
                p.addLine(to: CGPoint(x: x + side * (w / 2 + 2), y: top - 2))
                p.addLine(to: CGPoint(x: x + side * (w / 2 + 2), y: top + 24))
                p.closeSubpath()
                g.fill(p, with: .color(Theme.screen))
            case .side:
                g.fill(Path(CGRect(x: x - w / 2 - 2, y: top - 2, width: w + 4, height: h / 2 + 2)), with: .color(Theme.screen))
            case .teary:
                g.fill(circle(x - 8, y + h / 2 - 10, 6), with: .color(tearBlue))
            default: break
            }
        }
    }

    // Cheeks and mouth ----------------------------------------------------------
    private func drawCheeks(_ g: inout GraphicsContext) {
        guard spec.blush > 0 || spec.cheek != nil else { return }
        let c = spec.cheek ?? cheek
        let r: CGFloat = spec.cheek != nil ? 12 : (spec.blush == 2 ? 15 : 11)
        g.fill(circle(40, 116, r), with: .color(c))
        g.fill(circle(200, 116, r), with: .color(c))
        if spec.blush == 2 {
            for d in [CGFloat(0), 7, 14] {
                var p = Path()
                p.move(to: CGPoint(x: 30 + d, y: 110)); p.addLine(to: CGPoint(x: 26 + d, y: 120))
                p.move(to: CGPoint(x: 190 + d, y: 110)); p.addLine(to: CGPoint(x: 186 + d, y: 120))
                g.stroke(p, with: .color(Theme.screen), lineWidth: 1.6)
            }
        }
    }

    private func drawMouth(_ g: inout GraphicsContext) {
        let cx: CGFloat = 120, cy: CGFloat = 132
        switch spec.mouth {
        case .big:
            var p = Path()   // open "D" smile: flat top, round bottom
            p.move(to: CGPoint(x: cx - 17, y: cy - 8))
            p.addLine(to: CGPoint(x: cx + 17, y: cy - 8))
            p.addCurve(to: CGPoint(x: cx - 17, y: cy - 8), control1: CGPoint(x: cx + 17, y: cy + 15), control2: CGPoint(x: cx - 17, y: cy + 15))
            p.closeSubpath()
            g.fill(p, with: .color(white))
            g.fill(circle(cx, cy + 3, 6), with: .color(spec.cheek ?? cheek))
        case .flat: g.fill(Path(roundedRect: CGRect(x: cx - 14, y: cy - 4, width: 28, height: 5), cornerRadius: 2.5), with: .color(white))
        case .frown: stroke(&g, arc(cx - 15, cy + 4, cx, cy - 14, cx + 15, cy + 4), 6)
        case .pout: stroke(&g, arc(cx - 9, cy + 2, cx, cy - 8, cx + 9, cy + 2), 6)
        case .o: g.stroke(circle(cx, cy - 2, 7), with: .color(white), lineWidth: 5)
        case .small: g.fill(circle(cx, cy - 2, 5), with: .color(white))
        case .kiss: g.fill(heartPath(cx, cy - 10, 6), with: .color(heart))
        case .wavy:
            var p = Path()
            p.move(to: CGPoint(x: cx - 20, y: cy + 3))
            for (i, x) in [cx - 10, cx, cx + 10, cx + 20].enumerated() { p.addLine(to: CGPoint(x: x, y: i % 2 == 0 ? cy - 4 : cy + 3)) }
            stroke(&g, p, 4)
        case .drool:
            stroke(&g, arc(cx - 15, cy - 4, cx, cy + 16, cx + 15, cy - 4), 6)
            g.fill(dropPath(cx + 14, cy + 12 + 24 * phase(1.4), 4), with: .color(tearBlue))
        case .smile: stroke(&g, arc(cx - 15, cy - 4, cx, cy + 16, cx + 15, cy - 4), 6)
        }
    }

    // Effects ---------------------------------------------------------------
    private func drawFx(_ g: inout GraphicsContext) {
        switch spec.fx {
        case .none: break
        case .hearts:
            for (i, x) in [CGFloat(40), 120, 200].enumerated() {
                let p = phase(2.7, offset: Double(i) * 0.9)
                g.opacity = Double(1 - p)
                g.fill(heartPath(x, 190 - 180 * p, 5), with: .color(heart))
                g.opacity = 1
            }
        case .tears:
            g.fill(dropPath(62, 112 + 50 * phase(1.4), 4), with: .color(tearBlue))
            g.fill(dropPath(178, 112 + 50 * phase(1.4, offset: 0.6), 4), with: .color(tearBlue))
        case .kiss:
            let p = phase(1.8)
            g.opacity = Double(1 - p * 0.8)
            g.fill(heartPath(140 + 60 * p, 104 - 60 * p, 5), with: .color(heart))
            g.opacity = 1
        case .hug:
            let k = wave(1.4) * 18
            stroke(&g, { var p = Path(); p.move(to: CGPoint(x: 6, y: 178)); p.addLine(to: CGPoint(x: 46 + k, y: 150 - k / 3)); return p }(), 12)
            stroke(&g, { var p = Path(); p.move(to: CGPoint(x: 234, y: 178)); p.addLine(to: CGPoint(x: 194 - k, y: 150 - k / 3)); return p }(), 12)
            g.fill(heartPath(120, 150, 8 * (1 + 0.18 * wave(1.1))), with: .color(heart))
        case .sweat:
            g.fill(dropPath(196, 40 - 6 * wave(1.6), 5), with: .color(tearBlue))
        case .sun:
            g.fill(circle(194, 34, 12), with: .color(gold))
            let a0 = animated ? t.truncatingRemainder(dividingBy: 8) / 8 * 2 * .pi : 0
            for i in 0..<8 {
                let a = a0 + Double(i) * .pi / 4
                var p = Path()
                p.move(to: CGPoint(x: 194 + cos(a) * 18, y: 34 + sin(a) * 18))
                p.addLine(to: CGPoint(x: 194 + cos(a) * 25, y: 34 + sin(a) * 25))
                stroke(&g, p, 3, gold)
            }
        case .moon:
            g.fill(circle(194, 30, 13), with: .color(gold))
            g.fill(circle(202, 24, 12), with: .color(Theme.screen))
            for (i, pt) in [(CGFloat(24), CGFloat(16)), (48, 30), (72, 14)].enumerated() {
                g.opacity = Double(0.3 + 0.7 * wave(1.4 + Double(i) * 0.3))
                g.fill(starPath(pt.0, pt.1, 5), with: .color(white))
                g.opacity = 1
            }
        case .bubbles:
            let b = 6 * wave(1.6)
            g.fill(circle(170, 40 - b, 4), with: .color(white))
            g.fill(circle(182, 30 - b, 6), with: .color(white))
            g.fill(circle(200, 20 - b, 14), with: .color(white))
            g.fill(heartPath(200, 16 - b, 4), with: .color(heart))
        case .question:
            g.draw(Text("?").font(.system(size: 48, weight: .black, design: .rounded)).foregroundColor(heart),
                   at: CGPoint(x: 200, y: 38 - 6 * wave(1.6)))
        case .phone:
            let sx: CGFloat = animated ? (Int(t * 14) % 2 == 0 ? 2 : -2) : 0
            g.fill(Path(roundedRect: CGRect(x: 208 + sx, y: 42, width: 20, height: 34), cornerRadius: 5), with: .color(white))
            g.fill(Path(CGRect(x: 211 + sx, y: 47, width: 14, height: 20)), with: .color(Theme.screen))
            let rp = phase(1)
            g.opacity = Double(1 - rp)
            g.stroke(circle(218, 59, 16 + 12 * rp), with: .color(heart), lineWidth: 1.5)
            g.opacity = 1
        case .bowl:
            var p = Path()   // bowl: flat rim, round bottom
            p.move(to: CGPoint(x: 200, y: 64))
            p.addLine(to: CGPoint(x: 236, y: 64))
            p.addCurve(to: CGPoint(x: 200, y: 64), control1: CGPoint(x: 236, y: 88), control2: CGPoint(x: 200, y: 88))
            p.closeSubpath()
            g.fill(p, with: .color(white))
            g.fill(Path(CGRect(x: 198, y: 62, width: 40, height: 4)), with: .color(Color(hex: 0xFF8C2E)))
            for (i, x) in [CGFloat(208), 218, 228].enumerated() {
                let s = 4 * sin(t * 5 + Double(i))
                stroke(&g, arc(x, 56, x + CGFloat(s) + 4, 48, x, 40), 2, Color(hex: 0x8A8A8A))
            }
        case .zzz:
            for i in 0..<3 {
                let p = phase(2.1, offset: Double(i) * 0.5)
                g.opacity = Double(min(1, p * 4) * (1 - p))
                g.draw(Text("z").font(.system(size: CGFloat(12 + i * 5), weight: .black, design: .rounded)).foregroundColor(white),
                       at: CGPoint(x: 160 + CGFloat(i) * 14 + 14 * p, y: 48 - CGFloat(i) * 14 - 30 * p))
                g.opacity = 1
            }
        case .steam:
            for (i, x) in [CGFloat(24), 216].enumerated() {
                let p = phase(1, offset: Double(i) * 0.4)
                g.opacity = Double(0.9 * (1 - p))
                g.fill(circle(x, 20, 9 * (0.5 + p)), with: .color(Color(hex: 0x9A9A9A)))
                g.opacity = 1
            }
        case .sparkles:
            for (i, pt) in [(CGFloat(24), CGFloat(22)), (216, 30), (26, 170), (214, 168)].enumerated() {
                g.opacity = Double(0.2 + 0.8 * wave(1.4 + Double(i) * 0.25))
                g.fill(starPath(pt.0, pt.1, 6), with: .color(gold))
                g.opacity = 1
            }
        case .confetti:
            let colors = [gold, heart, tearBlue]
            for (i, x) in [CGFloat(18), 46, 74, 102, 130, 158, 186, 214].enumerated() {
                let y = -10 + 250 * phase(2, offset: Double(i) * 0.25)
                g.fill(Path(CGRect(x: x, y: y, width: 5, height: 9)), with: .color(colors[i % 3]))
            }
        case .medal:
            let b = 4 * wave(1.5)
            var r1 = Path(); r1.move(to: CGPoint(x: 180, y: 12 + b)); r1.addLine(to: CGPoint(x: 192, y: 12 + b)); r1.addLine(to: CGPoint(x: 186, y: 32 + b)); r1.closeSubpath()
            var r2 = Path(); r2.move(to: CGPoint(x: 194, y: 12 + b)); r2.addLine(to: CGPoint(x: 206, y: 12 + b)); r2.addLine(to: CGPoint(x: 200, y: 32 + b)); r2.closeSubpath()
            g.fill(r1, with: .color(heart)); g.fill(r2, with: .color(heart))
            g.fill(circle(193, 40 + b, 12), with: .color(gold))
            g.fill(starPath(193, 40 + b, 7), with: .color(white))
        case .care:
            stroke(&g, { var p = Path(); p.move(to: CGPoint(x: 84, y: 178)); p.addLine(to: CGPoint(x: 101, y: 162)); return p }(), 10)
            stroke(&g, { var p = Path(); p.move(to: CGPoint(x: 156, y: 178)); p.addLine(to: CGPoint(x: 139, y: 162)); return p }(), 10)
            g.fill(heartPath(120, 152, 8 * (1 + 0.18 * wave(1.6))), with: .color(heart))
        case .glass:
            g.fill(Path(CGRect(x: 204, y: 34, width: 28, height: 42)), with: .color(white))
            g.fill(Path(CGRect(x: 207, y: 34, width: 22, height: 39)), with: .color(Theme.screen))
            let level = 8 + 22 * wave(1.8)
            g.fill(Path(CGRect(x: 207, y: 73 - level, width: 22, height: level)), with: .color(tearBlue))
        case .letter:
            let b = 6 * wave(1.6)
            g.fill(Path(roundedRect: CGRect(x: 196, y: 24 - b, width: 32, height: 22), cornerRadius: 3), with: .color(white))
            stroke(&g, { var p = Path(); p.move(to: CGPoint(x: 196, y: 26 - b)); p.addLine(to: CGPoint(x: 212, y: 38 - b)); p.addLine(to: CGPoint(x: 228, y: 26 - b)); return p }(), 2, Theme.screen)
        }
    }
}
