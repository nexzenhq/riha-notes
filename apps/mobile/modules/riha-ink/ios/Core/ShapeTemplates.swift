import Foundation

/// Closed shapes that corners alone cannot describe. Each is an outline that gets turned and
/// stretched over the drawing, so where the pen started and which way it went do not matter.
/// A port of ShapeTemplates.kt; keep them alike.
enum ShapeTemplates {
  private struct Template {
    let kind: Shape.Kind
    /// How far, in degrees, the drawing may lean away from the outline either way.
    let turn: Int
    /// Sharp points.
    let corners: Int
    /// Nothing but straight sides.
    let straight: Bool
    let outline: [Point]
    /// Few points, same silhouette: enough for matching.
    let light: [Point]

    init(_ kind: Shape.Kind, _ turn: Int, _ corners: Int, _ straight: Bool, _ outline: [Point]) {
      self.kind = kind
      self.turn = turn
      self.corners = corners
      self.straight = straight
      self.outline = outline
      light = Polyline.simplify(outline, 0.012)
    }
  }

  struct Match {
    let kind: Shape.Kind
    let points: [Point]
    let error: Float
  }

  private static let step = 9

  private static let all: [Template] = [
    Template(.heart, 27, 2, false, curve { t in (16 * pow(sin(t), 3), -(13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t))) }),
    // Hearts drawn with a shallow dip and full sides.
    Template(.heart, 27, 2, false, curve { t in
      (16 * sin(t) * pow(abs(sin(t)), 1.3), -(13.5 * cos(t) - 3.6 * cos(2 * t) - 1.4 * cos(3 * t) - 0.5 * cos(4 * t)))
    }),
    Template(.star, 36, 10, true, spokes(5, 0.42)),
    Template(.star, 27, 8, true, spokes(4, 0.4)),
    Template(.star, 27, 12, true, spokes(6, 0.56)),
    // The five-line star drawn without lifting the pen.
    Template(.star, 36, 5, true, normalized((0..<6).map { i in
      let a = -Double.pi / 2 + Double(i) * 4 * .pi / 5
      return Point(Float(cos(a)), Float(sin(a)))
    })),
    Template(.sparkle, 45, 4, false, curve { t in (sign(cos(t)) * pow(abs(cos(t)), 3), sign(sin(t)) * pow(abs(sin(t)), 3)) }),
    Template(.moon, 180, 2, false, moon(0.45)),
    Template(.moon, 180, 2, false, moon(0.75)),
    Template(.drop, 180, 1, false, curve { t in (sin(t) * pow(sin(t / 2), 1.6) * 0.75, -cos(t)) }),
    Template(.semicircle, 180, 2, false, (0..<64).map { i in
      let a = Double.pi + .pi * Double(i) / 63
      return Point(Float(cos(a)), Float(sin(a)))
    } + [Point(-1, 0)]),
    Template(.infinity, 90, 1, false, curve { t in (cos(t), sin(t) * cos(t) * 0.8) }),
    Template(.cross, 45, 12, true, edges([-1, -3, 1, -3, 1, -1, 3, -1, 3, 1, 1, 1, 1, 3, -1, 3, -1, 1, -3, 1, -3, -1, -1, -1, -1, -3])),
    Template(.blockArrow, 180, 7, true, edges([-3, -0.9, 0.6, -0.9, 0.6, -2, 3, 0, 0.6, 2, 0.6, 0.9, -3, 0.9, -3, -0.9])),
  ]

  /// The outline closest to the drawing `p`, laid over it. Its error is a mean distance in the
  /// drawing's units. Give `corners` for a drawing with straight sides, `cusps` for a curvy one.
  static func best(_ p: [Point], corners: Int? = nil, cusps: Int = 0) -> Match? {
    var best: Match?
    for template in all where template.straight == (corners != nil) {
      if let corners { if abs(corners - template.corners) > (template.corners > 7 ? 1 : 0) { continue } } else if cusps > template.corners + 1 {
        continue
      }
      var near = (turn: 0, error: Float.infinity)
      func attempt(_ turn: Int) {
        let error = error(p, fit(template.light, p, turn))
        if error < near.error { near = (turn, error) }
      }
      for turn in stride(from: -template.turn, through: template.turn, by: step) { attempt(turn) }
      let coarse = near.turn
      for off in [-6, -3, 3, 6] { attempt(coarse + off) }
      if let best, near.error * favour(template.kind) >= best.error * favour(best.kind) { continue }
      let level = Int((Float(near.turn) / 90 + 0.5).rounded(.down)) * 90
      best = Match(kind: template.kind, points: fit(template.outline, p, abs(near.turn - level) <= 9 ? level : near.turn), error: near.error)
    }
    return best
  }

  /// A shallow heart resembles an upside-down drop, but is far likelier to be meant.
  private static func favour(_ kind: Shape.Kind) -> Float { kind == .heart ? 0.75 : 1 }

  /// Both ways round, so an outline cannot win by covering only part of the drawing.
  private static func error(_ p: [Point], _ outline: [Point]) -> Float {
    (Polyline.error(p, outline, samples: 32) + Polyline.error(outline, p, samples: 32)) / 2
  }

  /// Turns `outline` by `turn` degrees and stretches it to fill the same box as `p`.
  private static func fit(_ outline: [Point], _ p: [Point], _ turn: Int) -> [Point] {
    let a = Double(turn) * .pi / 180, c = Float(cos(a)), s = Float(sin(a))
    let from = box(outline, 1, 0), to = box(p, c, s)
    var scale = (to.high - to.low) / (from.high - from.low)
    // Nearly even proportions were meant to be even.
    if abs(scale.x - scale.y) < max(scale.x, scale.y) * 0.12 { scale = Point(repeating: (scale.x + scale.y) / 2) }
    let middle = (to.low + to.high) / 2, origin = (from.low + from.high) / 2
    return outline.map {
      let q = ($0 - origin) * scale + middle
      return Point(q.x * c - q.y * s, q.x * s + q.y * c)
    }
  }

  /// The box around `p` seen along axes turned by cos `c`, sin `s`.
  private static func box(_ p: [Point], _ c: Float, _ s: Float) -> (low: Point, high: Point) {
    var low = Point(repeating: .greatestFiniteMagnitude), high = Point(repeating: -.greatestFiniteMagnitude)
    for q in p {
      let seen = Point(q.x * c + q.y * s, -q.x * s + q.y * c)
      low = pointwiseMin(low, seen)
      high = pointwiseMax(high, seen)
    }
    return (low, high)
  }

  private static func sign(_ v: Double) -> Double { v > 0 ? 1 : v < 0 ? -1 : 0 }

  private static func curve(_ at: (Double) -> (Double, Double)) -> [Point] {
    let n = 240
    return normalized((0...n).map { i in
      let (x, y) = at(2 * .pi * Double(i % n) / Double(n))
      return Point(Float(x), Float(y))
    })
  }

  private static func edges(_ xy: [Float]) -> [Point] {
    normalized(stride(from: 0, to: xy.count, by: 2).map { Point(xy[$0], xy[$0 + 1]) })
  }

  /// Points of a star, alternating between the rim and `inner`.
  private static func spokes(_ count: Int, _ inner: Double) -> [Point] {
    normalized((0...count * 2).map { i in
      let a = -Double.pi / 2 + Double(i) * .pi / Double(count), r = i % 2 == 0 ? 1 : inner
      return Point(Float(r * cos(a)), Float(r * sin(a)))
    })
  }

  /// A crescent opening to the right. `bite` is how deep the inner curve cuts, 0 to 1.
  private static func moon(_ bite: Double) -> [Point] {
    let n = 120
    return normalized((0...2 * n).map { i in
      let a = Double.pi / 2 + .pi * Double(min(i, 2 * n - i)) / Double(n)
      return Point(Float(cos(a) * (i <= n ? 1 : 1 - bite)), Float(sin(a)))
    })
  }

  /// Same size for every outline, so one simplify tolerance suits all.
  private static func normalized(_ p: [Point]) -> [Point] {
    let b = box(p, 1, 0), size = b.high - b.low
    let k = 2 / sqrt(size.x * size.y)
    return p.map { $0 * k }
  }
}
