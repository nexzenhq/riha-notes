import Foundation

/// A small starter set of stickers, drawn from the same strokes as handwriting.
enum BuiltInElements {
  private static let ink = argb(0xFF2F3440)

  static let all: [(id: String, strokes: [Stroke])] = [
    ("note-butter", [card(0xFFFFE9A6)]),
    ("note-blush", [card(0xFFFFD3CB)]),
    ("note-mint", [card(0xFFCDEBD9)]),
    ("note-sky", [card(0xFFCFE3F7)]),
    ("arrow", [line(ink, 2.4, 0, 30, 110, 30), line(ink, 2.4, 92, 14, 110, 30, 92, 46)]),
    ("check", [line(argb(0xFF3C9A6B), 6, 0, 26, 18, 44, 54, 0)]),
    ("cross", [line(argb(0xFFD9573F), 6, 0, 0, 42, 42), line(argb(0xFFD9573F), 6, 42, 0, 0, 42)]),
    ("star", [star]),
    ("heart", [heart]),
    ("tab-coral", [tab(0xFFE98A76)]),
    ("tab-teal", [tab(0xFF6DB7AE)]),
    ("todo", (0..<3).flatMap { todoRow(Float($0) * 24) }),
  ]

  private static func argb(_ color: UInt32) -> Int32 { Int32(bitPattern: color) }

  private static func stroke(_ color: Int32, _ width: Float, fill: Int32 = 0, _ xy: [Float]) -> Stroke {
    let pts = stride(from: 0, to: xy.count, by: 2).flatMap { i -> [Float] in [xy[i], xy[i + 1], width, 0] }
    return Stroke(pen: .ball, color: color, pts: pts, shape: true, fill: fill)
  }

  private static func line(_ color: Int32, _ width: Float, _ xy: Float...) -> Stroke { stroke(color, width, xy) }

  private static func card(_ color: UInt32) -> Stroke {
    stroke(argb(color), 2, fill: argb(color), [0, 0, 150, 0, 150, 128, 128, 150, 0, 150, 0, 0])
  }

  private static func tab(_ color: UInt32) -> Stroke {
    stroke(argb(color), 1, fill: argb(color), [0, 0, 74, 0, 86, 13, 74, 26, 0, 26, 0, 0])
  }

  private static var star: Stroke {
    let xy = (0...10).flatMap { i -> [Float] in
      let r: Double = i % 2 == 0 ? 30 : 14
      let a = -Double.pi / 2 + Double(i % 10) * .pi / 5
      return [Float(30 + r * cos(a)), Float(30 + r * sin(a))]
    }
    return stroke(argb(0xFFE5A823), 2, fill: argb(0xFFFFD15C), xy)
  }

  private static var heart: Stroke {
    let n = 48
    let xy = (0...n).flatMap { i -> [Float] in
      let t = 2 * Double.pi * Double(i % n) / Double(n), s = sin(t)
      let lift = 22 * cos(t) - 8.5 * cos(2 * t) - 3.5 * cos(3 * t) - 1.5 * cos(4 * t)
      return [Float(30 + 28 * s * s * s), Float(28 - lift)]
    }
    return stroke(argb(0xFFD0526A), 2, fill: argb(0xFFF08A9B), xy)
  }

  private static func todoRow(_ y: Float) -> [Stroke] {
    [line(ink, 1.4, 0, y, 14, y, 14, y + 14, 0, y + 14, 0, y), line(argb(0xFFAAB0BC), 1, 24, y + 14, 170, y + 14)]
  }
}
