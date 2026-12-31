import UIKit

/// Draws page contents. Context units are page points with y pointing down.
enum PageRenderer {
  /// Filled shapes sit at the bottom, highlighter above them, ink on top.
  static func rank(_ stroke: Stroke) -> Int { stroke.fill != 0 ? 0 : stroke.pen == .highlighter ? 1 : 2 }

  static func draw(_ c: CGContext, _ items: [Item], clip: CGRect) {
    let strokes = items.compactMap { $0 as? Stroke }.filter { $0.bounds.intersects(clip) }
    for level in 0...2 { for stroke in strokes where rank(stroke) == level { draw(c, stroke) } }
  }

  private static func draw(_ c: CGContext, _ stroke: Stroke) {
    c.setLineCap(.round)
    c.setLineJoin(.round)
    for part in parts(stroke) {
      c.addPath(part.path)
      if let width = part.width {
        c.setStrokeColor(part.color); c.setLineWidth(width); c.strokePath()
      } else {
        c.setFillColor(part.color); c.fillPath()
      }
    }
  }

  /// One path of a stroke. Without `width` it is filled.
  struct Part {
    let path: CGPath
    let color: CGColor
    var width: CGFloat?
  }

  /// Finished and live strokes both come through here, so ink never changes when the pen lifts.
  static func parts(_ stroke: Stroke) -> [Part] {
    if stroke.pts.isEmpty { return [] }
    let path = stroke.path, color = CGColor.argb(stroke.color)
    let width = stroke.constantWidth ? CGFloat(stroke.pts[2]) : nil
    var parts: [Part] = []
    if stroke.fill != 0 { parts.append(Part(path: path.line, color: .argb(stroke.fill))) }
    if stroke.pen != .pencil { return parts + [Part(path: path.line, color: color, width: width)] }
    // Shapes have an even width, so their core is the same line drawn thinner.
    return parts + [
      Part(path: path.line, color: color.faded(Pencil.flat * Pencil.lineAlpha), width: width),
      Part(path: path.core ?? path.line, color: color.faded(Pencil.flat * Pencil.coreAlpha),
           width: width.map { $0 * CGFloat(Pencil.core(1)) }),
    ]
  }

  /// The stroke as layers in page points, for ink that is still moving.
  static func layer(_ stroke: Stroke) -> CALayer {
    let layer = CALayer()
    show(stroke, in: layer)
    return layer
  }

  /// Replaces what `layer` shows, reusing its sublayers.
  static func show(_ stroke: Stroke, in layer: CALayer) {
    let parts = parts(stroke)
    var shapes = (layer.sublayers ?? []).compactMap { $0 as? CAShapeLayer }
    while shapes.count < parts.count {
      let shape = CAShapeLayer()
      shape.lineCap = .round
      shape.lineJoin = .round
      layer.addSublayer(shape)
      shapes.append(shape)
    }
    for (shape, part) in zip(shapes, parts) {
      shape.path = part.path
      shape.fillColor = part.width == nil ? part.color : nil
      shape.strokeColor = part.width == nil ? nil : part.color
      shape.lineWidth = part.width ?? 0
    }
  }
}

/// A picture of part of a page that is kept up to date cheaply: only what changed is drawn again.
/// Not thread safe; each one belongs to a single queue.
final class Raster {
  let spec: PageSpec
  /// In page points, on whole pixels.
  let region: CGRect
  /// Pixels per page point.
  let scale: CGFloat
  private let context: CGContext
  /// Nil until the first drawing.
  private var items: [Item]?

  init?(_ spec: PageSpec, region: CGRect, scale: CGFloat) {
    let pixels = region.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
    guard pixels.width >= 1, pixels.height >= 1, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
      )
    else { return nil }
    self.spec = spec
    self.scale = scale
    self.context = context
    self.region = CGRect(x: pixels.minX / scale, y: pixels.minY / scale, width: pixels.width / scale, height: pixels.height / scale)
    // Page points with y pointing down, starting at the region's corner.
    context.translateBy(x: 0, y: pixels.height)
    context.scaleBy(x: scale, y: -scale)
    context.translateBy(x: -self.region.minX, y: -self.region.minY)
  }

  /// Nil when nothing changed inside the region.
  func update(_ next: [Item]) -> CGImage? {
    let dirty = changedArea(next).intersection(region)
    items = next
    if dirty.isNull || dirty.isEmpty { return nil }
    // Whole pixels, so the edge of the redrawn part cannot show.
    let toPixels = CGAffineTransform(scaleX: scale, y: scale)
    let area = dirty.applying(toPixels).integral.applying(toPixels.inverted())
    context.saveGState()
    context.clip(to: area)
    Paper.draw(context, spec, scale: scale)
    PageRenderer.draw(context, next, clip: area)
    context.restoreGState()
    return context.makeImage()
  }

  private func changedArea(_ next: [Item]) -> CGRect {
    guard let items else { return region }
    let old = Set(items.map(ObjectIdentifier.init)), new = Set(next.map(ObjectIdentifier.init))
    let changed = items.filter { !new.contains(ObjectIdentifier($0)) } + next.filter { !old.contains(ObjectIdentifier($0)) }
    // The same items in another order may overlap differently anywhere.
    if changed.isEmpty { return items.isSame(as: next) ? .null : region }
    return changed.compactMap { $0 as? Stroke }.unionBounds()
  }
}
