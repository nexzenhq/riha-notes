import Foundation

/// Pure eraser geometry. A port of Eraser.kt; keep them alike.
enum Eraser {
  /// True if a disc at (cx, cy) touches the ink.
  static func touches(_ p: [Float], _ cx: Float, _ cy: Float, _ r: Float) -> Bool {
    let n = p.count / inkStride
    if n == 0 { return false }
    if n == 1 { return hypot(p[0] - cx, p[1] - cy) <= r + p[2] / 2 }
    return (1..<n).contains { i in
      let a = (i - 1) * inkStride, b = i * inkStride
      return segmentDistance(p[a], p[a + 1], p[b], p[b + 1], cx, cy) <= r + max(p[a + 2], p[b + 2]) / 2
    }
  }

  /// Cuts a disc out of a stroke and returns what is left, or nil if the disc missed.
  /// Cuts land exactly on the disc edge. Fragments shorter than `minFragment` are dropped.
  static func cut(_ p: [Float], _ cx: Float, _ cy: Float, _ r: Float, minFragment: Float) -> [[Float]]? {
    if !touches(p, cx, cy, r) { return nil }
    let n = p.count / inkStride
    if n == 1 { return [] }
    var pieces: [[Float]] = []
    var run: [Float] = []
    func push(_ i: Int) { run += p[i * inkStride..<(i + 1) * inkStride] }
    func push(_ i: Int, at t: Float) {
      for k in 0..<inkStride {
        let a = p[(i - 1) * inkStride + k]
        run.append(a + (p[i * inkStride + k] - a) * t)
      }
    }
    func flush() {
      if run.count >= 2 * inkStride && StrokeBuilder.length(run) >= minFragment { pieces.append(run) }
      run = []
    }
    func inside(_ i: Int) -> Bool {
      hypot(p[i * inkStride] - cx, p[i * inkStride + 1] - cy) < r + p[i * inkStride + 2] / 2
    }

    if !inside(0) { push(0) }
    for i in 1..<n {
      let a = (i - 1) * inkStride, b = i * inkStride
      let reach = r + (p[a + 2] + p[b + 2]) / 4
      let hits = crossings(p[a], p[a + 1], p[b], p[b + 1], cx, cy, reach)
      switch (inside(i - 1), inside(i)) {
      case (false, false):
        if let hits, hits.enter > 0, hits.leave < 1 { push(i, at: hits.enter); flush(); push(i, at: hits.leave) }
        push(i)
      case (false, true):
        if let hits { push(i, at: min(max(hits.enter, 0), 1)) }
        flush()
      case (true, false):
        if let hits { push(i, at: min(max(hits.leave, 0), 1)) }
        push(i)
      case (true, true): break
      }
    }
    flush()
    return pieces
  }

  private static func segmentDistance(
    _ ax: Float, _ ay: Float, _ bx: Float, _ by: Float, _ px: Float, _ py: Float
  ) -> Float {
    let dx = bx - ax, dy = by - ay
    let len2 = dx * dx + dy * dy
    let t = len2 < 1e-9 ? 0 : min(max(((px - ax) * dx + (py - ay) * dy) / len2, 0), 1)
    return hypot(ax + dx * t - px, ay + dy * t - py)
  }

  /// Where the line a-b enters and leaves the disc, as fractions along the segment.
  private static func crossings(
    _ ax: Float, _ ay: Float, _ bx: Float, _ by: Float, _ cx: Float, _ cy: Float, _ r: Float
  ) -> (enter: Float, leave: Float)? {
    let dx = bx - ax, dy = by - ay, fx = ax - cx, fy = ay - cy
    let a = dx * dx + dy * dy
    if a < 1e-9 { return nil }
    let b = 2 * (fx * dx + fy * dy)
    let c = fx * fx + fy * fy - r * r
    let disc = b * b - 4 * a * c
    if disc <= 0 { return nil }
    let s = sqrt(disc)
    return ((-b - s) / (2 * a), (-b + s) / (2 * a))
  }
}
