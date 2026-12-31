import CoreGraphics
import Foundation

/// Page coordinates are PDF points (1/72 inch), so ink, paper and exports share one unit.
let ptPerMm: CGFloat = 72 / 25.4

/// Numbers per ink point: x, y, width, milliseconds since the stroke began.
let inkStride = 4

/// Page files store the position in this list, so only ever add to the end.
enum Pen: UInt8 { case fountain, ball, brush, highlighter, pencil }

/// What JS knows about a page. Ink lives in `PageStore`.
struct PageSpec: Equatable {
  var id = ""
  var width: CGFloat = 595
  var height: CGFloat = 842
  /// Template name, or `cover-<motif>`.
  var paper = "blank"
  /// Paper colour as an ARGB int.
  var color: Int32 = -1

  var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }
}

/// Everything on a page. Items are immutable: every edit makes new items and a new list,
/// which is what lets undo keep plain before/after lists and rendering run on other threads.
class Item {}

/// A picture or typed text from Android. The iPad cannot show these yet, so they are kept byte for byte.
final class ForeignItem: Item {
  let bytes: Data
  init(bytes: Data) { self.bytes = bytes }
}

final class Stroke: Item {
  let pen: Pen
  let color: Int32
  /// Packed as `inkStride` floats per point.
  let pts: [Float]
  /// Shapes keep hard corners and constant width; handwriting is curve-smoothed.
  let shape: Bool
  /// Fill colour for closed shapes, 0 for none.
  let fill: Int32
  /// Chosen width of a pencil, 0 for other pens. Point widths are compared with it to tell how dark they are.
  let nib: Float
  let bounds: CGRect

  init(pen: Pen, color: Int32, pts: [Float], shape: Bool = false, fill: Int32 = 0, nib: Float = 0) {
    self.pen = pen
    self.color = color
    self.pts = pts
    self.shape = shape
    self.fill = fill
    self.nib = nib
    bounds = Stroke.measure(pts)
  }

  var count: Int { pts.count / inkStride }
  var constantWidth: Bool { shape || pen == .ball || pen == .highlighter }

  private static let pathLock = NSLock()
  private var builtPath: InkPath?
  /// Built once per stroke, on whichever thread draws it first.
  var path: InkPath {
    Stroke.pathLock.lock()
    defer { Stroke.pathLock.unlock() }
    if let builtPath { return builtPath }
    let path = StrokeGeometry.path(pts, constantWidth: constantWidth, polyline: shape, nib: nib)
    builtPath = path
    return path
  }

  func transformed(_ m: CGAffineTransform) -> Stroke {
    let scale = Float(sqrt(abs(m.a * m.d - m.b * m.c)))
    var out = pts
    for i in Swift.stride(from: 0, to: out.count, by: inkStride) {
      let p = CGPoint(x: CGFloat(out[i]), y: CGFloat(out[i + 1])).applying(m)
      out[i] = Float(p.x)
      out[i + 1] = Float(p.y)
      out[i + 2] *= scale
    }
    return Stroke(pen: pen, color: color, pts: out, shape: shape, fill: fill, nib: nib * scale)
  }

  func recolored(_ c: Int32) -> Stroke {
    func keepingAlpha(of old: Int32) -> Int32 { (c & 0xFFFFFF) | (old & ~0xFFFFFF) }
    return Stroke(
      pen: pen, color: pen == .highlighter ? keepingAlpha(of: color) : c, pts: pts, shape: shape,
      fill: fill == 0 ? 0 : keepingAlpha(of: fill), nib: nib
    )
  }

  private static func measure(_ pts: [Float]) -> CGRect {
    guard pts.count >= inkStride else { return .null }
    var left = pts[0], right = pts[0], top = pts[1], bottom = pts[1], width: Float = 0
    for i in Swift.stride(from: 0, to: pts.count, by: inkStride) {
      left = min(left, pts[i]); right = max(right, pts[i])
      top = min(top, pts[i + 1]); bottom = max(bottom, pts[i + 1])
      width = max(width, pts[i + 2])
    }
    let edge = CGFloat(width / 2 + 0.5)
    return CGRect(x: CGFloat(left), y: CGFloat(top), width: CGFloat(right - left), height: CGFloat(bottom - top))
      .insetBy(dx: -edge, dy: -edge)
  }
}

extension Array where Element: AnyObject {
  /// Whether both hold the very same objects in the same order.
  func isSame(as other: [Element]) -> Bool {
    count == other.count && zip(self, other).allSatisfy { $0 === $1 }
  }
}

extension Array where Element == Stroke {
  func unionBounds() -> CGRect { reduce(.null) { $0.union($1.bounds) } }
}
