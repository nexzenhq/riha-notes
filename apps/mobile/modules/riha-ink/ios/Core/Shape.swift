import Foundation

typealias Point = SIMD2<Float>

/// A tidied-up shape: a dense polyline.
struct Shape {
  enum Kind {
    case line, polyline, arc, arrow
    /// An unclear open line, smoothed.
    case curve
    case triangle, rectangle, polygon, ellipse
    case heart, star, sparkle, moon, drop, semicircle, infinity, cross, blockArrow
    /// Any other closed drawing, such as a cloud: smoothed between its sharp corners.
    case freeform
  }

  let kind: Kind
  let points: [Point]

  var closed: Bool {
    switch kind {
    case .line, .polyline, .arc, .arrow, .curve: false
    default: true
    }
  }
}

/// The geometry that recognizing shapes is made of.
enum Polyline {
  static func distance(_ a: Point, _ b: Point) -> Float { hypot(a.x - b.x, a.y - b.y) }

  static func length(_ p: [Point]) -> Float { zip(p, p.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) } }

  /// The angle at b, in radians.
  static func angle(_ a: Point, _ b: Point, _ c: Point) -> Double {
    let ux = Double(a.x - b.x), uy = Double(a.y - b.y), vx = Double(c.x - b.x), vy = Double(c.y - b.y)
    let len = hypot(ux, uy) * hypot(vx, vy)
    return len < 1e-9 ? .pi : acos(min(max((ux * vx + uy * vy) / len, -1), 1))
  }

  /// How far p is from the segment a-b.
  static func distance(_ p: Point, _ a: Point, _ b: Point) -> Float {
    let d = b - a, l = d.x * d.x + d.y * d.y
    let t = l < 1e-9 ? 0 : min(max(((p.x - a.x) * d.x + (p.y - a.y) * d.y) / l, 0), 1)
    return distance(a + d * t, p)
  }

  static func maxDeviation(_ p: [Point], _ a: Int, _ b: Int) -> Float {
    stride(from: a + 1, to: b, by: 1).map { distance(p[$0], p[a], p[b]) }.max() ?? 0
  }

  /// Mean distance from the drawing to the outline `poly`.
  static func error(_ p: [Point], _ poly: [Point], samples: Int = 64) -> Float {
    let s = resample(p, samples)
    var sum: Float = 0
    for point in s {
      var best = Float.greatestFiniteMagnitude
      for j in stride(from: 1, to: poly.count, by: 1) { best = min(best, distance(point, poly[j - 1], poly[j])) }
      sum += best
    }
    return sum / Float(s.count)
  }

  static func resample(_ p: [Point], _ count: Int) -> [Point] {
    let step = length(p) / Float(count - 1)
    var out = [p[0]]
    out.reserveCapacity(count)
    var travelled: Float = 0
    for i in stride(from: 1, to: p.count, by: 1) {
      let d = distance(p[i - 1], p[i])
      while out.count < count && d > 0 && travelled + d >= step * Float(out.count) {
        let t = (step * Float(out.count) - travelled) / d
        out.append(p[i - 1] + (p[i] - p[i - 1]) * t)
      }
      travelled += d
    }
    while out.count < count { out.append(p[p.count - 1]) }
    return out
  }

  /// Adds points along long edges so the eraser can cut shapes anywhere.
  static func densify(_ c: [Point], step: Float = 3) -> [Point] {
    var out = [c[0]]
    for i in stride(from: 1, to: c.count, by: 1) {
      let parts = max(1, Int(distance(c[i - 1], c[i]) / step))
      for k in 1...parts { out.append(c[i - 1] + (c[i] - c[i - 1]) * (Float(k) / Float(parts))) }
    }
    return out
  }

  /// Ramer-Douglas-Peucker.
  static func simplify(_ p: [Point], _ tolerance: Float) -> [Point] {
    var keep = [Bool](repeating: false, count: p.count)
    keep[0] = true
    keep[p.count - 1] = true
    var stack = [(0, p.count - 1)]
    while let (a, b) = stack.popLast() {
      var worst = -1, d = tolerance
      for i in stride(from: a + 1, to: b, by: 1) {
        let e = distance(p[i], p[a], p[b])
        if e > d { d = e; worst = i }
      }
      if worst >= 0 { keep[worst] = true; stack += [(a, worst), (worst, b)] }
    }
    return zip(p, keep).filter(\.1).map(\.0)
  }

  /// Gaussian smoothing that leaves both ends in place.
  static func smooth(_ p: [Point]) -> [Point] {
    let s = StrokeBuilder.smooth(p.flatMap { [$0.x, $0.y, 0, 0] }, 0.5)
    return p.indices.map { Point(s[$0 * inkStride], s[$0 * inkStride + 1]) }
  }
}
