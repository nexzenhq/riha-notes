import CoreGraphics
import Foundation

/// A stroke's outline or centre line. Handwritten pencil also has a `core`, the darker middle.
struct InkPath {
  let line = CGMutablePath()
  let core: CGMutablePath?
}

/// Turns ink points into drawable paths. A port of StrokeGeometry.kt; keep them alike.
enum StrokeGeometry {
  /// Sharper than this between two segments and the outline is split, so corners never tear.
  private static let cornerRadians: CGFloat = 0.5

  /// How far the pen may turn, all in all, before a new pass begins. Ink has to turn half way round to
  /// come back over itself, so with less than that no pass ever does.
  private static let passRadians: CGFloat = 2

  /// The paths to draw one after the other. Handwritten pencil gets one per pass, so going over the
  /// same spot again darkens it without lifting the pen. All other ink is a single path.
  static func paths(_ p: [Float], constantWidth: Bool, polyline: Bool, nib: Float) -> [InkPath] {
    if p.count < inkStride { return [] }
    if constantWidth || nib <= 0 {
      let out = InkPath(core: nil)
      if constantWidth { centerLine(p, polyline, out.line) } else { outline(p, 0, p.count / inkStride - 1, nib, out) }
      return [out]
    }
    let ends = [0] + turnarounds(p, nib) + [p.count / inkStride - 1]
    return zip(ends, ends.dropFirst()).map { pass(p, nib, from: $0, to: $1) }
  }

  /// Where new passes begin. `start` is where one did, and only points after it are looked at.
  static func turnarounds(_ p: [Float], _ nib: Float, from start: Int = 0) -> [Int] {
    var out: [Int] = []
    var anchor = start, heading: CGFloat?, turned: CGFloat = 0, least: CGFloat = 0, most: CGFloat = 0
    for i in stride(from: start + 1, to: p.count / inkStride, by: 1) {
      let a = point(p, anchor), b = point(p, i)
      // Points close together say more about a shaky hand than about where it is going.
      if hypot(b.x - a.x, b.y - a.y) < CGFloat(nib) / 4 { continue }
      let next = atan2(b.y - a.y, b.x - a.x)
      if let heading { turned += remainder(next - heading, 2 * .pi) }
      heading = next
      least = min(least, turned)
      most = max(most, turned)
      if most - least > passRadians {
        out.append(anchor)
        turned = 0; least = 0; most = 0
      }
      anchor = i
    }
    return out
  }

  /// Passes share the edge they meet at, so smooth ink shows no joint.
  static func pass(_ p: [Float], _ nib: Float, from: Int, to: Int) -> InkPath {
    let out = InkPath(core: CGMutablePath())
    outline(p, from, to, nib, out)
    return out
  }

  private static func point(_ p: [Float], _ i: Int) -> CGPoint {
    CGPoint(x: CGFloat(p[i * inkStride]), y: CGFloat(p[i * inkStride + 1]))
  }

  private static func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

  /// For constant-width ink: a line that is stroked with round caps.
  private static func centerLine(_ p: [Float], _ polyline: Bool, _ out: CGMutablePath) {
    let n = p.count / inkStride
    let first = point(p, 0), last = point(p, n - 1)
    out.move(to: first)
    if n == 1 { return out.addLine(to: CGPoint(x: first.x + 0.01, y: first.y)) }
    if polyline {
      for i in 1..<n { out.addLine(to: point(p, i)) }
      if n > 2 && abs(first.x - last.x) < 0.01 && abs(first.y - last.y) < 0.01 { out.closeSubpath() }
      return
    }
    for i in stride(from: 1, to: n - 1, by: 1) {
      out.addQuadCurve(to: middle(point(p, i), point(p, i + 1)), control: point(p, i))
    }
    out.addLine(to: last)
  }

  /// For variable-width ink: a filled ribbon. Smooth runs become one ribbon each and a disc
  /// covers every run end. All pieces wind the same way, so overlaps stay solid.
  private static func outline(_ p: [Float], _ from: Int, _ to: Int, _ nib: Float, _ out: InkPath) {
    if from == 0 { disc(p, 0, nib, out) }
    var start = from
    for i in stride(from: from + 1, through: to, by: 1) where i == to || isRunEnd(p, i) {
      var normals = normals(p, start, i)
      ribbon(p, start, normals, out.line)
      if let core = out.core {
        for k in normals.indices {
          let share = coreShare(p, start + k, nib)
          normals[k] = CGVector(dx: normals[k].dx * share, dy: normals[k].dy * share)
        }
        ribbon(p, start, normals, core)
      }
      if isRunEnd(p, i) { disc(p, i, nib, out) }
      start = i
    }
  }

  private static func isRunEnd(_ p: [Float], _ i: Int) -> Bool {
    i == 0 || i == p.count / inkStride - 1 || turn(p, i) > cornerRadians
  }

  private static func turn(_ p: [Float], _ i: Int) -> CGFloat {
    let a = point(p, i - 1), b = point(p, i), c = point(p, i + 1)
    let ax = b.x - a.x, ay = b.y - a.y, bx = c.x - b.x, by = c.y - b.y
    let len = hypot(ax, ay) * hypot(bx, by)
    if len < 1e-6 { return 0 }
    return acos(min(max((ax * bx + ay * by) / len, -1), 1))
  }

  private static func coreShare(_ p: [Float], _ i: Int, _ nib: Float) -> CGFloat {
    CGFloat(Pencil.core(p[i * inkStride + 2] / nib))
  }

  /// The way from each point to the edge of the ink. Where smooth ink goes on past an end, so does its direction.
  private static func normals(_ p: [Float], _ from: Int, _ to: Int) -> [CGVector] {
    let first = isRunEnd(p, from) ? from : from - 1, last = isRunEnd(p, to) ? to : to + 1
    return (from...to).map { i in
      let a = point(p, max(i - 1, first)), b = point(p, min(i + 1, last))
      let dx = b.x - a.x, dy = b.y - a.y
      let len = hypot(dx, dy), half = CGFloat(p[i * inkStride + 2]) / 2
      return len < 1e-6 ? CGVector(dx: 0, dy: half) : CGVector(dx: -dy / len * half, dy: dx / len * half)
    }
  }

  private static func ribbon(_ p: [Float], _ from: Int, _ normals: [CGVector], _ out: CGMutablePath) {
    let last = normals.count - 1
    func edge(_ k: Int, _ side: CGFloat) -> CGPoint {
      let c = point(p, from + k)
      return CGPoint(x: c.x + normals[k].dx * side, y: c.y + normals[k].dy * side)
    }
    out.move(to: edge(0, 1))
    for k in stride(from: 1, to: last, by: 1) {
      out.addQuadCurve(to: middle(edge(k, 1), edge(k + 1, 1)), control: edge(k, 1))
    }
    out.addLine(to: edge(last, 1))
    out.addLine(to: edge(last, -1))
    for k in stride(from: last - 1, to: 0, by: -1) {
      out.addQuadCurve(to: middle(edge(k, -1), edge(k - 1, -1)), control: edge(k, -1))
    }
    out.addLine(to: edge(0, -1))
    out.closeSubpath()
  }

  private static func disc(_ p: [Float], _ i: Int, _ nib: Float, _ out: InkPath) {
    let r = CGFloat(p[i * inkStride + 2]) / 2
    circle(point(p, i), r, out.line)
    if let core = out.core { circle(point(p, i), r * coreShare(p, i, nib), core) }
  }

  /// Winds like the ribbons do. `addEllipse` goes the other way and would punch holes in them.
  private static func circle(_ center: CGPoint, _ r: CGFloat, _ out: CGMutablePath) {
    out.move(to: CGPoint(x: center.x + r, y: center.y))
    out.addArc(center: center, radius: r, startAngle: 0, endAngle: -2 * .pi, clockwise: true)
    out.closeSubpath()
  }
}
