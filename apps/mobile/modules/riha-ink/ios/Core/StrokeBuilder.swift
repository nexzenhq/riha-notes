import Foundation

/// Pen settings as chosen in the toolbar. Ratios run 0 to 1.
struct PenSpec {
  var pen: Pen
  var color: Int32
  /// Nominal width in points.
  var width: Float
  var stabilization: Float = 0.3
  var pressureSensitivity: Float = 0.5
  /// How long and thin stroke ends get. Not used by the ball pen and highlighter.
  var tipSharpness: Float = 0.4
}

/// Collects raw touch samples and produces smoothed ink. A port of StrokeBuilder.kt; keep them alike.
///
/// Stabilisation is a symmetric Gaussian blur along the stroke whose window shrinks towards both
/// ends. So the ink always reaches the pen tip (no rubber-band lag), settles a few samples behind
/// it, and lifting the pen never makes the stroke jump.
struct StrokeBuilder {
  private let spec: PenSpec
  private let hasPressure: Bool
  private var raw: [Float] = []
  private var startTime = 0.0
  private var lastPressure: Float = 0
  /// Typical time between samples in ms, settled after the first few so finished ink never shifts.
  private var interval = StrokeBuilder.sampleMs

  init(_ spec: PenSpec, hasPressure: Bool) {
    self.spec = spec
    self.hasPressure = hasPressure
  }

  var size: Int { raw.count / inkStride }
  var last: (x: Float, y: Float) { (raw[raw.count - inkStride], raw[raw.count - inkStride + 1]) }

  /// `time` is in ms. `minGap` is in page points and should be a fraction of a screen pixel.
  mutating func add(x: Float, y: Float, pressure: Float, time: Double, minGap: Float) {
    if raw.isEmpty { startTime = time }
    let t = Float(time - startTime)
    var p = hasPressure ? min(max(pressure, 0), 1) : 0.5
    if !raw.isEmpty {
      let i = raw.count - inkStride
      let d = hypot(x - raw[i], y - raw[i + 1])
      if d < minGap { return }
      if !hasPressure {
        // No pressure sensor: fast strokes thin out, slow ones swell, like real nib ink flow.
        let speed = d / max(1, t - raw[i + 3])
        p = 0.25 + 0.5 * exp(-speed * 1.6)
      }
      p = lastPressure + (p - lastPressure) * (hasPressure ? 0.45 : 0.18)
    }
    lastPressure = p
    raw += [x, y, p, t]
    if size == StrokeBuilder.rateSamples {
      let gaps = (1..<size).map { raw[$0 * inkStride + 3] - raw[($0 - 1) * inkStride + 3] }.sorted()
      interval = min(max(gaps[gaps.count / 2], 2), 16)
    }
  }

  /// Smoothed points ready for drawing. `tip` appends a predicted end while drawing.
  func points(finished: Bool, tip: (x: Float, y: Float)? = nil) -> [Float] {
    if raw.isEmpty { return [] }
    var src = raw
    if let tip { src += [tip.x, tip.y, raw[raw.count - 2], raw[raw.count - 1]] }
    var smooth = StrokeBuilder.smooth(src, spec.stabilization, interval: interval)
    for i in stride(from: 2, to: smooth.count, by: inkStride) {
      smooth[i] = StrokeBuilder.width(for: spec, pressure: smooth[i])
    }
    if spec.pen != .ball && spec.pen != .highlighter { taper(&smooth, finished: finished) }
    return finished ? StrokeBuilder.simplify(smooth) : smooth
  }

  /// How many of the unfinished `points` will not change any more, however the stroke goes on.
  func settled(_ points: [Float]) -> Int {
    if size < StrokeBuilder.rateSamples { return 0 }
    let still = max(0, size - StrokeBuilder.window(spec.stabilization, interval).radius)
    // The taper at the start grows with the stroke until this length.
    return StrokeBuilder.length(Array(points.prefix(still * inkStride))) < max(3 * reach, 2 * spec.width) ? 0 : still
  }

  /// Length of a tapered end.
  private var reach: Float { spec.width * (spec.pen == .brush ? 5 : spec.pen == .pencil ? 2 : 3) * spec.tipSharpness }

  private func taper(_ p: inout [Float], finished: Bool) {
    let n = p.count / inkStride
    if reach <= 0 || n < 3 { return }
    let total = StrokeBuilder.length(p)
    // Dots and tiny ticks stay full weight, or commas and i-dots would vanish.
    if total < spec.width * 2 { return }
    let r = min(reach, total / 3)
    let floor = 1 - 0.85 * spec.tipSharpness
    var d: Float = 0
    for i in 0..<n {
      if i > 0 { d += StrokeBuilder.gap(p, i - 1, i) }
      let edge = min(d, finished ? total - d : r)
      if edge < r { p[i * inkStride + 2] *= floor + (1 - floor) * pow(max(edge, 0) / r, 0.7) }
    }
  }

  /// The sample spacing the stabilizer strengths are tuned for (120 Hz touch).
  private static let sampleMs: Float = 8.3
  private static let rateSamples = 6

  static func width(for spec: PenSpec, pressure: Float) -> Float {
    switch spec.pen {
    case .ball, .highlighter: return spec.width
    case .fountain: return spec.width * (1 + (pressure * 1.3 - 0.65) * spec.pressureSensitivity)
    case .brush:
      return spec.width * max(1 + (pow(pressure, 1.4) * 3.2 - 1.2) * (0.35 + 0.65 * spec.pressureSensitivity), 0.12)
    case .pencil: return spec.width * Pencil.widthRatio(pressure, spec.pressureSensitivity)
    }
  }

  private static func window(_ amount: Float, _ interval: Float) -> (sigma: Float, radius: Int) {
    let sigma = 0.8 + pow(amount, 1.5) * 9 * (sampleMs / interval)
    return (sigma, Int(ceil(sigma * 2.2)))
  }

  /// Gaussian blur of x, y and width. `amount` 0 still removes sensor jitter; 1 irons out a shaky hand.
  /// The window covers a span of time, so a 240 Hz pen and a 120 Hz finger feel the same.
  static func smooth(_ src: [Float], _ amount: Float, interval: Float = sampleMs) -> [Float] {
    let n = src.count / inkStride
    let (sigma, radius) = window(amount, interval)
    let kernel = (0...radius).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
    var out = src
    for i in 0..<n {
      let r = min(radius, i, n - 1 - i)
      if r == 0 { continue }
      var x: Float = 0, y: Float = 0, w: Float = 0, sum: Float = 0
      for k in -r...r {
        let g = kernel[abs(k)], o = (i + k) * inkStride
        x += src[o] * g; y += src[o + 1] * g; w += src[o + 2] * g; sum += g
      }
      let o = i * inkStride
      out[o] = x / sum; out[o + 1] = y / sum; out[o + 2] = w / sum
    }
    return out
  }

  private static func gap(_ p: [Float], _ a: Int, _ b: Int) -> Float {
    hypot(p[a * inkStride] - p[b * inkStride], p[a * inkStride + 1] - p[b * inkStride + 1])
  }

  static func length(_ p: [Float]) -> Float {
    var d: Float = 0
    for i in stride(from: 1, to: p.count / inkStride, by: 1) { d += gap(p, i - 1, i) }
    return d
  }

  /// Drops points that sit on the line between their neighbours, to keep files and redraws small.
  static func simplify(_ p: [Float], tolerance: Float = 0.02) -> [Float] {
    let n = p.count / inkStride
    if n < 3 { return p }
    var out = Array(p[0..<inkStride])
    var kept = 0
    for i in 1..<(n - 1) {
      let next = i + 1
      let needed = gap(p, kept, next) > 5 || (kept + 1...i).contains { offLine(p, kept, next, $0) > tolerance }
      if needed {
        out += p[i * inkStride..<(i + 1) * inkStride]
        kept = i
      }
    }
    return out + p[(n - 1) * inkStride..<n * inkStride]
  }

  /// Distance of point j from segment a-b, also counting how far its width is from the blend.
  private static func offLine(_ p: [Float], _ a: Int, _ b: Int, _ j: Int) -> Float {
    let a = a * inkStride, b = b * inkStride, j = j * inkStride
    let dx = p[b] - p[a], dy = p[b + 1] - p[a + 1]
    let px = p[j] - p[a], py = p[j + 1] - p[a + 1]
    let len2 = dx * dx + dy * dy
    let t = len2 < 1e-9 ? 0 : min(max((px * dx + py * dy) / len2, 0), 1)
    let w = p[a + 2] + (p[b + 2] - p[a + 2]) * t
    return max(hypot(px - dx * t, py - dy * t), abs(p[j + 2] - w) / 2)
  }
}
