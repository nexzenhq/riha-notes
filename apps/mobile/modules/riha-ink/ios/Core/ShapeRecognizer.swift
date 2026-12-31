import Foundation

/// Turns a rough drawing into the shape it was probably meant to be.
/// A port of ShapeRecognizer.kt; keep them alike.
enum ShapeRecognizer {
  /// Lines within this many degrees of horizontal or vertical snap to it.
  private static let snapDegrees = 5.0
  /// Samples around a closed drawing when looking at its corners.
  private static let ring = 128

  /// Unclear drawings come back smoothed. Nil only for a dot.
  static func recognize(_ p: [Point]) -> Shape? {
    let n = p.count
    if n < 2 { return nil }
    let length = Polyline.length(p)
    if length < 4 { return nil }
    let gap = Polyline.distance(p[0], p[n - 1])
    if Polyline.maxDeviation(p, 0, n - 1) < length * 0.05 && gap > length * 0.85 { return line(p[0], p[n - 1]) }
    return gap < length * 0.18 ? closedShape(p, length) : openShape(p, length)
  }

  private static func shape(_ match: ShapeTemplates.Match) -> Shape { Shape(kind: match.kind, points: Polyline.densify(match.points)) }

  /// `target` is a point the end has been joined to, which wins over levelling the line.
  static func line(_ from: Point, _ to: Point, target: Point? = nil) -> Shape {
    if let target { return Shape(kind: .line, points: Polyline.densify([from, target])) }
    let angle = atan2(Double(to.y - from.y), Double(to.x - from.x)) * 180 / .pi
    let nearest = (angle / 90 + 0.5).rounded(.down) * 90
    var end = to
    if abs(angle - nearest) < snapDegrees { if abs(nearest).truncatingRemainder(dividingBy: 180) == 0 { end.y = from.y } else { end.x = from.x } }
    return Shape(kind: .line, points: Polyline.densify([from, end]))
  }

  private static func closedShape(_ p: [Point], _ length: Float) -> Shape {
    let loop = p + [p[0]]
    let even = Polyline.resample(p, 64)
    let coarse = Outline(loop, mergeCorners(closedCorners(loop, length * 0.045), length * 0.09), closed: true)
    let fine = Outline(loop, mergeCorners(closedCorners(loop, length * 0.018), length * 0.03), closed: true)
    // Fewer corners are the simpler story, unless they miss a good part of the drawing.
    let samples = Polyline.resample(loop, ring + 1)
    let (dent, point) = bends(samples)
    // Corners that all turn outwards cannot explain a dent.
    func fits(_ o: Outline, _ most: Int, _ limit: Float) -> Bool {
      !(o.convex && dent > 0.6) && (3...most).contains(o.count) && o.straight && o.error < length * limit
    }
    let simple = fits(coarse, 12, 0.018) ? coarse : nil
    let detailed = fits(fine, 14, 0.01) ? fine : nil
    let angular: Outline?
    if let simple, detailed.map({ simple.error < $0.error * 1.8 }) ?? true { angular = simple } else { angular = detailed }
    let curvy = ShapeTemplates.best(even, cusps: cusps(samples, 1).count).flatMap { $0.error < length * 0.018 ? $0 : nil }
    let spiky = ShapeTemplates.best(even, corners: (angular ?? fine).count).flatMap { $0.error < length * (angular != nil ? 0.018 : 0.011) ? $0 : nil }
    if let spiky {
      if let curvy, curvy.error < spiky.error { return shape(curvy) }
      return shape(spiky)
    }
    if let angular {
      // Lines that explain the drawing no better than a known outline are just cutting its curves.
      if let curvy, curvy.error < angular.error * 0.8 { return shape(curvy) }
      return polygon(angular.corners)
    }

    let soft = cusps(samples, 0.8)
    let ellipse = fitEllipse(p)
    let round = Polyline.error(p, ellipse.points)
    if let curvy, curvy.error < round * 0.8 { return shape(curvy) }
    // A dent or a real point, like those of a heart, means no circle was meant. The ends of a flat
    // ellipse are pointy by nature.
    let flat = min(ellipse.a, ellipse.b) < max(ellipse.a, ellipse.b) * 0.6
    if round < length * 0.02 && soft.count < 3 && dent < 0.45 && point < (flat ? 1.8 : 0.95) { return Shape(kind: .ellipse, points: ellipse.points) }
    return Shape(kind: .freeform, points: smoothRing(samples, soft))
  }

  /// Straight lines through `corners`, and whether the drawing really consists of such lines.
  private struct Outline {
    let corners: [Point]
    let error: Float
    /// Whether every corner turns the same way.
    let convex: Bool
    let straight: Bool
    var count: Int { corners.count }

    init(_ p: [Point], _ corners: [Point], closed: Bool) {
      self.corners = corners
      let count = corners.count
      error = count < 3 ? .greatestFiniteMagnitude : Polyline.error(p, closed ? corners + [corners[0]] : corners)
      convex = Outline.turnsOneWay(corners, closed)
      straight = count >= 3 && Outline.check(p, corners, closed, convex: convex)
    }

    private static func turnsOneWay(_ corners: [Point], _ closed: Bool) -> Bool {
      let count = corners.count
      if count < 3 { return true }
      return Set((closed ? 0..<count : 1..<count - 1).map { i -> Bool in
        let before = corners[i] - corners[(i + count - 1) % count], after = corners[(i + 1) % count] - corners[i]
        return before.x * after.y - before.y * after.x > 0
      }).count < 2
    }

    private static func check(_ p: [Point], _ corners: [Point], _ closed: Bool, convex: Bool) -> Bool {
      let n = 256, count = corners.count
      let e = calmed(Polyline.resample(p, n + 1))
      var at = corners.map { c in
        (0...n).min { Polyline.distance(e[$0], c) < Polyline.distance(e[$1], c) } ?? 0
      }
      if !closed { at[0] = 0; at[count - 1] = n }
      func index(_ i: Int) -> Int { closed ? (i + 2 * n) % n : min(max(i, 0), n) }
      // The way the ring was turned may run against the corner order; walk forwards either way.
      func span(_ a: Int, _ b: Int) -> Int { closed ? (at[b] - at[a] + n) % n : at[b] - at[a] }
      var here = 0.0, total = 0.0, bulge = 0.0, length = 0.0
      for i in 0..<(closed ? count : count - 1) {
        let j = (i + 1) % count, steps = span(i, j)
        if steps < 2 { return false }
        let side = Polyline.distance(corners[i], corners[j])
        let nx = -(corners[j].y - corners[i].y) / side, ny = (corners[j].x - corners[i].x) / side
        var sum = 0.0
        for k in 0...steps {
          let q = e[index(at[i] + k)] - corners[i]
          sum += Double(q.x * nx + q.y * ny)
        }
        bulge += abs(sum / Double(steps + 1))
        length += Double(side)
      }
      for i in closed ? 0..<count : 1..<count - 1 {
        let before = (i + count - 1) % count, after = (i + 1) % count
        let whole = .pi - Polyline.angle(corners[before], corners[i], corners[after])
        let w = min(max(min(span(before, i), span(i, after)) / 5, 2), 10)
        let local = .pi - Polyline.angle(e[index(at[i] - w)], e[at[i] % (n + 1)], e[index(at[i] + w)])
        // One round corner is enough to call it a curve.
        if local < whole * 0.3 { return false }
        here += local
        total += whole
      }
      // Curves bend all along, and their stretches between corners lean to one side.
      // Between many corners that zigzag in and out, even waves and petals look nearly straight.
      return here > total * (count > 4 && !convex ? 0.68 : 0.55) && bulge < length * (count > 4 ? 0.033 : 0.045)
    }

    /// Averages out jitter between neighbours, which would otherwise look like bending.
    private static func calmed(_ e: [Point]) -> [Point] {
      e.indices.map { i in i < 2 || i >= e.count - 2 ? e[i] : (e[i - 2] + e[i - 1] + e[i] + e[i + 1] + e[i + 2]) / 5 }
    }
  }

  private static func polygon(_ corners: [Point]) -> Shape {
    if corners.count == 4, let rectangle = rectangle(corners) { return Shape(kind: .rectangle, points: Polyline.densify(rectangle)) }
    let c = regular(corners) ?? level(corners)
    return Shape(kind: corners.count == 3 ? .triangle : .polygon, points: Polyline.densify(c + [c[0]]))
  }

  /// Evens out pentagons, hexagons and the like, if the drawing is close to one.
  private static func regular(_ c: [Point]) -> [Point]? {
    let n = c.count
    if !(5...8).contains(n) { return nil }
    let cx = c.reduce(0) { $0 + Double($1.x) } / Double(n), cy = c.reduce(0) { $0 + Double($1.y) } / Double(n)
    let radii = c.map { hypot(Double($0.x) - cx, Double($0.y) - cy) }
    let radius = radii.reduce(0, +) / Double(n)
    if radii.contains(where: { abs($0 - radius) > radius * 0.15 }) { return nil }
    let step = 2 * Double.pi / Double(n)
    let angles = c.map { atan2(Double($0.y) - cy, Double($0.x) - cx) }
    let way: Double = sin(angles[1] - angles[0]) > 0 ? 1 : -1
    // How far each corner sits from where a regular one would put it, relative to the first.
    let off = angles.indices.map { i -> Double in
      let d = angles[i] - angles[0] - way * Double(i) * step
      return atan2(sin(d), cos(d))
    }
    let lean = off.reduce(0, +) / Double(n)
    if off.contains(where: { abs($0 - lean) > step * 0.2 }) { return nil }
    var phase = angles[0] + lean
    // Settle with a corner or a flat side at the top.
    let half = step / 2
    let nearest = ((phase + .pi / 2) / half + 0.5).rounded(.down) * half - .pi / 2
    if abs(phase - nearest) < 9 * .pi / 180 { phase = nearest }
    return (0..<n).map { i in
      let a = phase + way * Double(i) * step
      return Point(Float(cx + radius * cos(a)), Float(cy + radius * sin(a)))
    }
  }

  /// Makes nearly horizontal and vertical sides exactly that.
  private static func level(_ corners: [Point]) -> [Point] {
    var c = corners
    for i in c.indices {
      let j = (i + 1) % c.count
      let dx = abs(c[j].x - c[i].x), dy = abs(c[j].y - c[i].y)
      guard let axis = dy < dx * 0.15 ? 1 : dx < dy * 0.15 ? 0 : nil else { continue }
      let mean = (c[i][axis] + c[j][axis]) / 2
      c[i][axis] = mean
      c[j][axis] = mean
    }
    return c
  }

  /// Squares up four corners if they are all roughly right angles.
  private static func rectangle(_ c: [Point]) -> [Point]? {
    for i in 0..<4 where abs(Polyline.angle(c[(i + 3) % 4], c[i], c[(i + 1) % 4]) - .pi / 2) > 0.3 { return nil }
    // Tilt averaged over all four sides, each folded into one quarter turn.
    var sx = 0.0, sy = 0.0
    for i in 0..<4 {
      let d = c[(i + 1) % 4] - c[i], a = atan2(Double(d.y), Double(d.x)) * 4, w = hypot(Double(d.x), Double(d.y))
      sx += cos(a) * w
      sy += sin(a) * w
    }
    var tilt = atan2(sy, sx) / 4
    if abs(tilt * 180 / .pi) < snapDegrees * 1.6 { tilt = 0 }
    let middle = (c[0] + c[1] + c[2] + c[3]) / 4
    var hw = 0.0, hh = 0.0
    for corner in c {
      let dx = Double(corner.x - middle.x), dy = Double(corner.y - middle.y)
      hw += abs(dx * cos(tilt) + dy * sin(tilt)) / 4
      hh += abs(-dx * sin(tilt) + dy * cos(tilt)) / 4
    }
    if abs(hw - hh) < max(hw, hh) * 0.08 { hw = (hw + hh) / 2; hh = hw }
    return [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1), (-1, -1)].map { u, v in
      let x = u * hw, y = v * hh
      return Point(middle.x + Float(x * cos(tilt) - y * sin(tilt)), middle.y + Float(x * sin(tilt) + y * cos(tilt)))
    }
  }

  private static func openShape(_ p: [Point], _ length: Float) -> Shape {
    if let arrow = arrow(p) { return arrow }
    let corners = mergeCorners(Polyline.simplify(p, length * 0.04), length * 0.06)
    let outline = Outline(p, corners, closed: false)
    let bend = fitBend(p)
    if (3...8).contains(outline.count) && outline.error < length * 0.014 && outline.straight {
      return Shape(kind: .polyline, points: Polyline.densify(corners))
    }
    if Polyline.error(p, bend) < length * 0.014 { return Shape(kind: .arc, points: bend) }
    return Shape(kind: .curve, points: Polyline.densify(Polyline.smooth(Polyline.resample(p, 64))))
  }

  /// A line or bend whose last part turns back on both sides of the tip.
  private static func arrow(_ p: [Point]) -> Shape? {
    let n = p.count
    func fromStart(_ i: Int) -> Float { Polyline.distance(p[0], p[i]) }
    let far = (1..<n).map(fromStart).max() ?? 0
    // The head passes the tip twice; the shaft ends at the first visit.
    guard var tip = (1..<n).first(where: { fromStart($0) > far * 0.9 }) else { return nil }
    for i in tip..<n { if fromStart(i) > fromStart(tip) { tip = i } else if fromStart(i) < fromStart(tip) - far * 0.03 { break } }
    let reach = fromStart(tip)
    if n - tip < 4 { return nil }
    let shaft = Polyline.resample(Array(p[0...tip]), 48)
    if Polyline.length(shaft) > reach * 1.35 { return nil }
    let straight = Polyline.maxDeviation(shaft, 0, 47) < reach * 0.08
    let body = straight ? line(p[0], p[tip]).points : fitBend(shaft)
    if !straight && Polyline.error(shaft, body) > reach * 0.03 { return nil }
    let m = body.count
    let end = body[m - 1]
    // Direction at the tip, measured over the last stretch so a hook does not decide it.
    let back = body[max(min(m * 3 / 4, m - 2), 0)]
    let heading = atan2(Double(end.y - back.y), Double(end.x - back.x))
    var left = 0.0, right = 0.0, leftSize = 0.0, rightSize = 0.0
    for i in tip..<n {
      let dx = Double(p[i].x) - Double(end.x), dy = Double(p[i].y) - Double(end.y)
      let size = hypot(dx, dy)
      if size > Double(reach) * 0.65 { return nil }
      let behind = -(dx * cos(heading) + dy * sin(heading)), side = -dx * sin(heading) + dy * cos(heading)
      if behind < -Double(reach) * 0.12 { return nil }
      if side > 0 && size > leftSize { leftSize = size; left = atan2(side, behind) }
      if side < 0 && size > rightSize { rightSize = size; right = atan2(-side, behind) }
    }
    let size = (leftSize + rightSize) / 2
    if min(leftSize, rightSize) < size * 0.4 || size < Double(reach) * 0.06 || min(left, right) < 0.15 { return nil }
    let spread = min(max((left + right) / 2, 0.4), 0.8)
    func barb(_ way: Double) -> Point {
      let a = heading + way * spread
      return Point(end.x - Float(size * cos(a)), end.y - Float(size * sin(a)))
    }
    return Shape(kind: .arrow, points: body + Polyline.densify([end, barb(1), end, barb(-1)]))
  }

  /// Least squares cubic Bezier between the two ends: clean arcs and gentle S bends.
  private static func fitBend(_ p: [Point]) -> [Point] {
    let e = Polyline.resample(p, 64), n = e.count
    let first = e[0], last = e[n - 1]
    var aa: Float = 0, ab: Float = 0, bb: Float = 0
    var ra = Point.zero, rb = Point.zero
    for i in 1..<n - 1 {
      let t = Float(i) / Float(n - 1), u = 1 - t
      let a = 3 * u * u * t, b = 3 * u * t * t
      let r = e[i] - first * (u * u * u) - last * (t * t * t)
      aa += a * a; ab += a * b; bb += b * b
      ra += r * a; rb += r * b
    }
    let det = aa * bb - ab * ab
    let one = (ra * bb - rb * ab) / det, two = (rb * aa - ra * ab) / det
    return Polyline.densify((0...64).map { i in
      let t = Float(i) / 64, u = 1 - t
      let start = first * (u * u * u) + one * (3 * u * u * t)
      return start + two * (3 * u * t * t) + last * (t * t * t)
    })
  }

  /// Sharpest inward and outward bends of an evenly spaced ring, in radians. The few samples where
  /// the pen started and stopped do not count: closed drawings rarely close neatly.
  private static func bends(_ e: [Point]) -> (dent: Double, point: Double) {
    var area: Float = 0
    for i in 0..<ring { area += e[i].x * e[i + 1].y - e[i + 1].x * e[i].y }
    let turns = (9...ring - 9).map { i -> Double in
      let u = e[i] - e[i - 5], v = e[i + 5] - e[i]
      return atan2(Double(u.x * v.y - u.y * v.x), Double(u.x * v.x + u.y * v.y)) * (area > 0 ? 1 : -1)
    }
    return (-(turns.min() ?? 0), turns.max() ?? 0)
  }

  /// Where an evenly spaced ring turns by more than `sharp` radians.
  private static func cusps(_ e: [Point], _ sharp: Double) -> [Int] {
    let turns = (0..<ring).map { .pi - Polyline.angle(e[($0 + ring - 5) % ring], e[$0], e[($0 + 5) % ring]) }
    return (0..<ring).filter { i in
      turns[i] > sharp && (1...5).allSatisfy { turns[i] >= turns[(i + $0) % ring] && turns[i] > turns[(i - $0 + ring) % ring] }
    }
  }

  /// Calms a closed drawing without rounding off its sharp `corners`.
  private static func smoothRing(_ e: [Point], _ corners: [Int]) -> [Point] {
    // With no corner to start from, run past the seam so it is smoothed like the rest.
    let lap = 24
    guard let first = corners.first else {
      let s = Polyline.smooth((0..<ring + 2 * lap + 1).map { e[($0 - lap + ring) % ring] })
      let loop = Array(s[lap..<lap + ring])
      return Polyline.densify(loop + [loop[0]])
    }
    let ends = corners.dropFirst() + [first + ring]
    return Polyline.densify(zip(corners, ends).flatMap { from, to in Polyline.smooth((from...to).map { e[$0 % ring] }) })
  }

  private struct Ellipse {
    let cx: Double, cy: Double, a: Double, b: Double, tilt: Double

    var points: [Point] {
      let n = min(max(Int((a + b) * .pi / 2), 32), 160)
      return (0...n).map { i in
        let t = 2 * Double.pi * Double(i % n) / Double(n)
        let x = a * cos(t), y = b * sin(t)
        return Point(Float(cx + x * cos(tilt) - y * sin(tilt)), Float(cy + x * sin(tilt) + y * cos(tilt)))
      }
    }
  }

  /// Axes from the spread of evenly spaced samples; a hoop's variance along an axis is radius²/2.
  private static func fitEllipse(_ p: [Point]) -> Ellipse {
    let e = Polyline.resample(p, 96), n = Double(e.count)
    let cx = e.reduce(0) { $0 + Double($1.x) } / n, cy = e.reduce(0) { $0 + Double($1.y) } / n
    let around = e.map { (x: Double($0.x) - cx, y: Double($0.y) - cy) }
    let xx = around.reduce(0) { $0 + $1.x * $1.x }, yy = around.reduce(0) { $0 + $1.y * $1.y }
    let xy = around.reduce(0) { $0 + $1.x * $1.y }
    var tilt = 0.5 * atan2(2 * xy, xx - yy)
    // Extents along the axes are steadier than variance for flat ellipses.
    func extents(_ angle: Double) -> (u: ClosedRange<Double>, v: ClosedRange<Double>) {
      let us = around.map { $0.x * cos(angle) + $0.y * sin(angle) }, vs = around.map { -$0.x * sin(angle) + $0.y * cos(angle) }
      return ((us.min() ?? 0)...(us.max() ?? 0), (vs.min() ?? 0)...(vs.max() ?? 0))
    }
    func half(_ r: ClosedRange<Double>) -> Double { (r.upperBound - r.lowerBound) / 2 }
    func middle(_ r: ClosedRange<Double>) -> Double { (r.upperBound + r.lowerBound) / 2 }
    var x = extents(tilt)
    var a = half(x.u), b = half(x.v)
    let quarter = (tilt / (.pi / 2) + 0.5).rounded(.down) * (.pi / 2)
    if abs(a - b) < max(a, b) * 0.14 {
      a = (a + b) / 2
      b = a
    } else if abs(tilt - quarter) < 12 * .pi / 180 {
      tilt = quarter
      x = extents(tilt)
      a = half(x.u)
      b = half(x.v)
    }
    let mu = middle(x.u), mv = middle(x.v)
    return Ellipse(cx: cx + mu * cos(tilt) - mv * sin(tilt), cy: cy + mu * sin(tilt) + mv * cos(tilt), a: a, b: b, tilt: tilt)
  }

  /// Corners of a closed ring, starting from the point farthest from its start so the seam is not a corner.
  private static func closedCorners(_ loop: [Point], _ tolerance: Float) -> [Point] {
    let n = loop.count - 1
    var far = 0, best: Float = 0
    for i in 0..<n {
      let d = Polyline.distance(loop[0], loop[i])
      if d > best { best = d; far = i }
    }
    return Array(Polyline.simplify((0...n).map { loop[($0 + far) % n] }, tolerance).dropLast())
  }

  private static func mergeCorners(_ c: [Point], _ minGap: Float) -> [Point] {
    var out: [Point] = []
    for p in c { if let last = out.last, Polyline.distance(last, p) < minGap { out[out.count - 1] = (last + p) / 2 } else { out.append(p) } }
    if out.count > 3, Polyline.distance(out[0], out[out.count - 1]) < minGap {
      out[0] = (out[0] + out[out.count - 1]) / 2
      out.removeLast()
    }
    // Nearly straight "corners" are wobble, not corners.
    var i = 1
    while out.count > 3 && i < out.count - 1 {
      if Polyline.angle(out[i - 1], out[i], out[i + 1]) > .pi * 0.89 { out.remove(at: i) } else { i += 1 }
    }
    return out
  }
}
