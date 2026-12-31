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
  /// PDF or picture in the assets folder shown under the ink.
  var file: String?
  /// Page inside the PDF, or -1 when `file` is a picture.
  var filePage = -1

  var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }
}

/// Everything on a page. Items are immutable: every edit makes new items and a new list,
/// which is what lets undo keep plain before/after lists and rendering run on other threads.
class Item {
  /// Page points.
  let bounds: CGRect
  fileprivate init(bounds: CGRect) { self.bounds = bounds }
  func transformed(_ m: CGAffineTransform) -> Item { fatalError("Every kind of item has its own") }
}

/// A picture placed on the page. `matrix` maps the unit square onto the page.
final class Picture: Item {
  let file: String
  let aspect: Float
  let matrix: CGAffineTransform

  init(file: String, aspect: Float, matrix: CGAffineTransform) {
    self.file = file
    self.aspect = aspect
    self.matrix = matrix
    super.init(bounds: CGRect(x: 0, y: 0, width: 1, height: 1).applying(matrix))
  }

  override func transformed(_ m: CGAffineTransform) -> Picture {
    Picture(file: file, aspect: aspect, matrix: matrix.concatenating(m))
  }
}

struct TextStyle: Equatable {
  var color: Int32
  var size: Float
  /// Place in the text toolbar's font list.
  var font: Int32 = 0
  var bold = false
  var italic = false
  /// 0 start, 1 centre, 2 end.
  var align: Int32 = 0
  /// Box background colour, 0 for none.
  var background: Int32 = 0
}

/// Typed text. `matrix` places the box's own coordinates (origin top left, `width` wide) on the page.
final class TextBox: Item {
  let text: String
  let style: TextStyle
  let width: Float
  let matrix: CGAffineTransform
  /// Of the text, without the padding around it.
  let height: CGFloat

  init(text: String, style: TextStyle, width: Float, matrix: CGAffineTransform) {
    self.text = text
    self.style = style
    self.width = width
    self.matrix = matrix
    height = TextLayout.height(text, style, width: CGFloat(width))
    super.init(bounds: TextBox.box(CGFloat(width), height).applying(matrix))
  }

  /// The text with the padding around it, in the box's own coordinates.
  var box: CGRect { TextBox.box(CGFloat(width), height) }

  private static func box(_ width: CGFloat, _ height: CGFloat) -> CGRect {
    CGRect(x: 0, y: 0, width: width, height: height).insetBy(dx: -TextLayout.padding, dy: -TextLayout.padding)
  }

  override func transformed(_ m: CGAffineTransform) -> TextBox {
    TextBox(text: text, style: style, width: width, matrix: matrix.concatenating(m))
  }

  func recolored(_ color: Int32) -> TextBox {
    var style = style
    style.color = color
    return TextBox(text: text, style: style, width: width, matrix: matrix)
  }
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

  /// `paths` is for ink still being drawn, where `pts` are only part of a stroke.
  init(pen: Pen, color: Int32, pts: [Float], shape: Bool = false, fill: Int32 = 0, nib: Float = 0, paths: [InkPath]? = nil) {
    self.pen = pen
    self.color = color
    self.pts = pts
    self.shape = shape
    self.fill = fill
    self.nib = nib
    builtPaths = paths
    super.init(bounds: Stroke.measure(pts))
  }

  var count: Int { pts.count / inkStride }
  var constantWidth: Bool { shape || pen == .ball || pen == .highlighter }

  private static let pathLock = NSLock()
  private var builtPaths: [InkPath]?
  /// See `StrokeGeometry.paths`. Built once per stroke, on whichever thread draws it first.
  var paths: [InkPath] {
    Stroke.pathLock.lock()
    defer { Stroke.pathLock.unlock() }
    if let builtPaths { return builtPaths }
    let paths = StrokeGeometry.paths(pts, constantWidth: constantWidth, polyline: shape, nib: nib)
    builtPaths = paths
    return paths
  }

  override func transformed(_ m: CGAffineTransform) -> Stroke {
    let scale = Float(m.meanScale)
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

extension CGAffineTransform {
  var meanScale: CGFloat { sqrt(abs(a * d - b * c)) }
}

extension Array where Element: Item {
  func unionBounds() -> CGRect { reduce(.null) { $0.union($1.bounds) } }
}
