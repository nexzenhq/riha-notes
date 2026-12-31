import UIKit

extension CGColor {
  /// From the signed ARGB ints that JS sends and page files store.
  static func argb(_ c: Int32) -> CGColor {
    func channel(_ shift: Int32) -> CGFloat { CGFloat((c >> shift) & 255) / 255 }
    return CGColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: channel(24))
  }

  func faded(_ share: Double) -> CGColor { copy(alpha: alpha * share) ?? self }
}

/// Draws paper templates and notebook covers as vectors, so they stay sharp at any zoom.
/// A port of Paper.kt; keep them alike.
enum Paper {
  private static let mm = ptPerMm

  /// `scale` is pixels per point: small previews get thicker lines so the pattern stays visible.
  static func draw(_ c: CGContext, _ spec: PageSpec, scale: CGFloat) {
    let w = spec.width, h = spec.height
    c.setFillColor(.argb(spec.color))
    c.fill(spec.bounds)
    if spec.paper.hasPrefix("cover-") { return cover(c, String(spec.paper.dropFirst(6)), spec) }

    let dark = luminance(spec.color) < 0.4
    let line = Pencil(c, color: dark ? 0x33FF_FFFF : 0x4050_6A85, width: max(0.6, 0.9 / scale))
    let strong = Pencil(c, color: dark ? 0x66FF_FFFF : argb(0x8050_6A85), width: max(0.9, 1 / scale))

    switch spec.paper {
    case "dotted": dots(c, w, h, 5 * mm, line)
    case "squared": grid(w, h, 5 * mm, line)
    case "squared-large": grid(w, h, 8 * mm, line)
    case "ruled": rules(0, w, 28 * mm, h - 8 * mm, 7 * mm, line)
    case "ruled-wide": rules(0, w, 28 * mm, h - 8 * mm, 9 * mm, line)
    case "ruled-margin":
      rules(0, w, 28 * mm, h - 8 * mm, 7 * mm, line)
      Pencil(c, color: argb(0x80D9_684F), width: strong.width).line(28 * mm, 0, 28 * mm, h)
    case "cornell":
      let top = 26 * mm, foot = h - 52 * mm, cue = w * 0.3
      rules(cue, w, top + 7 * mm, foot - 1, 7 * mm, line)
      strong.line(0, top, w, top); strong.line(0, foot, w, foot); strong.line(cue, top, cue, foot)
    case "checklist":
      for y in stride(from: 32 * mm, to: h - 8 * mm, by: 9 * mm) {
        line.line(14 * mm, y, w - 12 * mm, y)
        strong.box(CGRect(x: 14 * mm, y: y - 6 * mm, width: 4.5 * mm, height: 4.5 * mm), corner: 2)
      }
    case "two-column":
      rules(10 * mm, w / 2 - 4 * mm, 28 * mm, h - 10 * mm, 7 * mm, line)
      rules(w / 2 + 4 * mm, w - 10 * mm, 28 * mm, h - 10 * mm, 7 * mm, line)
    case "weekly": weekly(w, h, line, strong)
    case "monthly": monthly(w, h, strong)
    case "daily": daily(w, h, line, strong)
    case "music":
      for y in stride(from: 24 * mm, to: h - 18 * mm, by: 21 * mm) {
        for i in 0...4 { strong.line(10 * mm, y + CGFloat(i) * 2 * mm, w - 10 * mm, y + CGFloat(i) * 2 * mm) }
      }
    default: break
    }
  }

  /// One line colour and width.
  private struct Pencil {
    let c: CGContext
    let color: Int32
    let width: CGFloat

    init(_ c: CGContext, color: Int32, width: CGFloat) {
      self.c = c
      self.color = color
      self.width = width
    }

    private func ready() {
      c.setStrokeColor(.argb(color))
      c.setLineWidth(width)
      c.setLineCap(.butt)
    }

    func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
      ready()
      c.strokeLineSegments(between: [CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y1)])
    }

    func box(_ r: CGRect, corner: CGFloat = 0) {
      ready()
      c.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil))
      c.strokePath()
    }

    /// `y` is the baseline.
    func text(_ text: String, _ x: CGFloat, _ y: CGFloat) {
      let font = UIFont.systemFont(ofSize: 9)
      UIGraphicsPushContext(c)
      (text as NSString).draw(
        at: CGPoint(x: x, y: y - font.ascender),
        withAttributes: [.font: font, .foregroundColor: UIColor(cgColor: .argb(color))]
      )
      UIGraphicsPopContext()
    }
  }

  private static func rules(_ x0: CGFloat, _ x1: CGFloat, _ from: CGFloat, _ to: CGFloat, _ step: CGFloat, _ p: Pencil) {
    for y in stride(from: from, through: to, by: step) { p.line(x0, y, x1, y) }
  }

  private static func grid(_ w: CGFloat, _ h: CGFloat, _ step: CGFloat, _ p: Pencil) {
    for x in stride(from: w.truncatingRemainder(dividingBy: step) / 2, through: w, by: step) { p.line(x, 0, x, h) }
    rules(0, w, h.truncatingRemainder(dividingBy: step) / 2, h, step, p)
  }

  private static func dots(_ c: CGContext, _ w: CGFloat, _ h: CGFloat, _ step: CGFloat, _ p: Pencil) {
    let size = max(1.5, p.width * 1.5)
    c.setFillColor(CGColor.argb(p.color).faded(2))
    for y in stride(from: h.truncatingRemainder(dividingBy: step) / 2, through: h, by: step) {
      for x in stride(from: w.truncatingRemainder(dividingBy: step) / 2, through: w, by: step) {
        c.addEllipse(in: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size))
      }
    }
    c.fillPath()
  }

  private static func weekly(_ w: CGFloat, _ h: CGFloat, _ line: Pencil, _ strong: Pencil) {
    let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "Notes"]
    let m = 12 * mm, top = 26 * mm
    let cw = (w - m * 2) / 2, ch = (h - top - m) / 4
    for (i, day) in days.enumerated() {
      let x = m + CGFloat(i % 2) * cw, y = top + CGFloat(i / 2) * ch
      strong.box(CGRect(x: x, y: y, width: cw, height: ch))
      strong.text(day, x + 6, y + 13)
      rules(x + 6, x + cw - 6, y + 13 + 7 * mm, y + ch - 4, 7 * mm, line)
    }
  }

  private static func monthly(_ w: CGFloat, _ h: CGFloat, _ strong: Pencil) {
    let m = 12 * mm, top = 34 * mm
    let cw = (w - m * 2) / 7, ch = (h - top - m) / 6
    for (i, day) in ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].enumerated() {
      strong.text(day, m + CGFloat(i) * cw + 4, top - 5)
    }
    for i in 0...7 { strong.line(m + CGFloat(i) * cw, top, m + CGFloat(i) * cw, top + ch * 6) }
    for i in 0...6 { strong.line(m, top + CGFloat(i) * ch, w - m, top + CGFloat(i) * ch) }
  }

  private static func daily(_ w: CGFloat, _ h: CGFloat, _ line: Pencil, _ strong: Pencil) {
    let m = 12 * mm, top = 26 * mm, split = w * 0.55
    let rows = 17, rh = (h - top - m) / CGFloat(rows)
    for i in 0..<rows {
      let y = top + CGFloat(i) * rh
      line.line(m, y, split, y)
      strong.text(String(format: "%02d:00", 6 + i), m, y + 12)
    }
    strong.line(m + 34, top, m + 34, h - m)
    let x = split + 8 * mm, mid = top + (h - top - m) * 0.45
    strong.text("To do", x, top + 10)
    for y in stride(from: top + 10 + 8 * mm, to: mid, by: 8 * mm) {
      strong.box(CGRect(x: x, y: y - 4 * mm, width: 4 * mm, height: 4 * mm), corner: 2)
      line.line(x + 6 * mm, y, w - m, y)
    }
    strong.text("Notes", x, mid + 10)
    rules(x, w - m, mid + 10 + 7 * mm, h - m, 7 * mm, line)
  }

  /// Our own cover artwork: one motif drawn in tints of the chosen colour.
  private static func cover(_ c: CGContext, _ motif: String, _ spec: PageSpec) {
    let base = spec.color, w = spec.width, h = spec.height
    let white: Int32 = -1, black = argb(0xFF00_0000)
    let light = mix(base, white, 0.22), lighter = mix(base, white, 0.45), deep = mix(base, black, 0.18)
    func fill(_ color: Int32) { c.setFillColor(.argb(color)) }
    func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
      c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }
    c.saveGState()
    c.clip(to: spec.bounds)
    switch motif {
    case "hills":
      for i in 0...4 {
        let n = CGFloat(i), y = h * (0.45 + n * 0.12), a = h * 0.05
        fill(mix(light, deep, n / 4))
        c.move(to: CGPoint(x: 0, y: y))
        for s in 1...24 { c.addLine(to: CGPoint(x: w * CGFloat(s) / 24, y: y + a * sin(n * 1.3 + CGFloat(s) * 0.38))) }
        c.addLine(to: CGPoint(x: w, y: h)); c.addLine(to: CGPoint(x: 0, y: h))
        c.fillPath()
        if i == 0 { fill(lighter); circle(w * 0.7, h * 0.27, w * 0.12) }
      }
    case "petals":
      for (n, spot) in [(0.3, 0.3), (0.74, 0.55), (0.32, 0.8)].enumerated() {
        let r = w * (0.21 - CGFloat(n) * 0.025), cx = w * spot.0, cy = h * spot.1
        for k in 0..<6 {
          fill(k % 2 == 0 ? light : lighter)
          c.saveGState()
          c.translateBy(x: cx, y: cy)
          c.rotate(by: CGFloat(k * 60 + n * 20) * .pi / 180)
          c.fillEllipse(in: CGRect(x: -r * 0.27, y: -r, width: r * 0.54, height: r * 0.88))
          c.restoreGState()
        }
        fill(deep); circle(cx, cy, r * 0.17)
      }
    case "terrazzo":
      var random = JavaRandom(seed: 7)
      for _ in 0..<90 {
        fill([light, lighter, deep][random.nextInt(3)])
        let cx = random.nextFloat() * w, cy = random.nextFloat() * h, r = w * (0.012 + random.nextFloat() * 0.03)
        let sides = 4 + random.nextInt(3), turn = random.nextFloat() * 6
        c.addLines(between: (0..<sides).map { k in
          let a = turn + CGFloat(k) * 2 * .pi / CGFloat(sides), rr = r * (0.65 + random.nextFloat() * 0.5)
          return CGPoint(x: cx + rr * cos(a), y: cy + rr * sin(a))
        })
        c.fillPath()
      }
    case "arches":
      let s = w / 4
      for row in 0...Int(h / s) {
        for col in 0...3 {
          for (k, color) in [light, base, deep].enumerated() {
            let r = s / 2 * (1 - CGFloat(k) * 0.3), cx = CGFloat(col) * s + s / 2, foot = CGFloat(row + 1) * s
            fill(color)
            c.addArc(center: CGPoint(x: cx, y: foot - s / 2), radius: r, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
            c.addLine(to: CGPoint(x: cx + r, y: foot)); c.addLine(to: CGPoint(x: cx - r, y: foot))
            c.fillPath()
          }
        }
      }
    case "stitch":
      let m = w * 0.07
      c.setStrokeColor(.argb(lighter)); c.setLineWidth(w * 0.006); c.setLineCap(.round)
      c.setLineDash(phase: 0, lengths: [w * 0.025, w * 0.022])
      c.addPath(CGPath(roundedRect: spec.bounds.insetBy(dx: m, dy: m), cornerWidth: w * 0.03, cornerHeight: w * 0.03, transform: nil))
      c.strokePath()
      fill(light)
      let label = CGRect(x: w * 0.25, y: h * 0.2, width: w * 0.5, height: h * 0.12)
      c.addPath(CGPath(roundedRect: label, cornerWidth: 6, cornerHeight: 6, transform: nil))
      c.fillPath()
    case "bands":
      for (i, color) in [deep, base, light, lighter, light].enumerated() {
        fill(color)
        c.fill(CGRect(x: 0, y: h * (0.55 + CGFloat(i) * 0.05), width: w, height: h * 0.05))
      }
    default: break
    }
    // Spine shade, so it reads as a bound book.
    fill(0x1F00_0000); c.fill(CGRect(x: 0, y: 0, width: w * 0.045, height: h))
    fill(0x14FF_FFFF); c.fill(CGRect(x: w * 0.045, y: 0, width: w * 0.007, height: h))
    c.restoreGState()
  }

  private static func argb(_ c: UInt32) -> Int32 { Int32(bitPattern: c) }

  private static func channels(_ c: Int32) -> [CGFloat] { [16, 8, 0].map { CGFloat((c >> $0) & 255) } }

  private static func luminance(_ c: Int32) -> CGFloat {
    zip(channels(c), [0.299, 0.587, 0.114]).reduce(0) { $0 + $1.0 * $1.1 } / 255
  }

  private static func mix(_ a: Int32, _ b: Int32, _ t: CGFloat) -> Int32 {
    let mixed = zip(channels(a), channels(b)).map { UInt32($0 + ($1 - $0) * t) }
    return argb(0xFF00_0000 | mixed[0] << 16 | mixed[1] << 8 | mixed[2])
  }
}

/// `java.util.Random`, so the speckled cover has the same speckles on every device.
private struct JavaRandom {
  private var seed: UInt64
  init(seed: UInt64) { self.seed = (seed ^ 0x5DEECE66D) & (1 << 48 - 1) }

  private mutating func next(_ bits: UInt64) -> Int {
    seed = (seed &* 0x5DEECE66D &+ 0xB) & (1 << 48 - 1)
    return Int(seed >> (48 - bits))
  }

  /// Right for the small bounds used here, where Java's retry for uneven ranges practically never happens.
  mutating func nextInt(_ bound: Int) -> Int { next(31) % bound }
  mutating func nextFloat() -> CGFloat { CGFloat(next(24)) / CGFloat(1 << 24) }
}
