import QuartzCore

/// Draws page contents. Context units are page points with y pointing down.
enum PageRenderer {
  /// Pictures and filled shapes sit at the bottom, highlighter above them, ink and text on top.
  static func rank(_ item: Item) -> Int {
    guard let stroke = item as? Stroke else { return item is Picture ? 0 : 2 }
    return stroke.fill != 0 ? 0 : stroke.pen == .highlighter ? 1 : 2
  }

  /// Without `grain` pencil is plain see-through graphite, for PDFs, where textures are not dependable.
  static func draw(_ c: CGContext, _ items: [Item], clip: CGRect, grain: Bool = true) {
    let shown = items.filter { $0.bounds.intersects(clip) }
    for level in 0...2 { for item in shown where rank(item) == level { draw(c, item, grain: grain) } }
  }

  private static func draw(_ c: CGContext, _ item: Item, grain: Bool) {
    switch item {
    case let stroke as Stroke: draw(c, stroke, grain: grain)
    case let picture as Picture:
      guard let image = Pictures.get(picture.file) else { return }
      c.saveGState()
      c.concatenate(picture.matrix)
      upright(c, image, CGRect(x: 0, y: 0, width: 1, height: 1))
      c.restoreGState()
    case let box as TextBox:
      c.saveGState()
      c.concatenate(box.matrix)
      if box.style.background != 0 {
        c.setFillColor(.argb(box.style.background))
        c.addPath(CGPath(roundedRect: box.box, cornerWidth: TextLayout.padding, cornerHeight: TextLayout.padding, transform: nil))
        c.fillPath()
      }
      TextLayout.draw(c, box)
      c.restoreGState()
    default: break
    }
  }

  /// Images draw with y pointing up, so turn them over first.
  private static func upright(_ c: CGContext, _ image: CGImage, _ r: CGRect) {
    c.saveGState()
    c.interpolationQuality = .high
    c.translateBy(x: 0, y: r.minY + r.maxY)
    c.scaleBy(x: 1, y: -1)
    c.draw(image, in: r)
    c.restoreGState()
  }

  private static func draw(_ c: CGContext, _ stroke: Stroke, grain: Bool) {
    c.setLineCap(.round)
    c.setLineJoin(.round)
    for part in parts(stroke, grain: grain) {
      c.addPath(part.path)
      if let width = part.width { c.setLineWidth(width) }
      if part.grain, let tile = Pencil.image(stroke.color) {
        c.saveGState()
        if part.width != nil { c.replacePathWithStrokedPath() }
        c.clip()
        c.setAlpha(part.alpha)
        drawGrain(c, tile)
        c.restoreGState()
      } else if part.width != nil {
        c.setStrokeColor(part.color.faded(part.alpha)); c.strokePath()
      } else {
        c.setFillColor(part.color.faded(part.alpha)); c.fillPath()
      }
    }
  }

  /// Fills the clipped area. Not `byTiling`: it rounds tiles to whole pixels, so the grain would jump
  /// when the pen lifts.
  private static func drawGrain(_ c: CGContext, _ tile: CGImage) {
    c.setShouldAntialias(false)
    for cell in Pencil.cells(over: c.boundingBoxOfClipPath) {
      let frame = cell.frame, pixels = c.convertToDeviceSpace(frame)
      // Tiles end between pixels. Each pixel belongs to one of them, or lines would show where they meet.
      let left = pixels.minX.rounded(), top = pixels.minY.rounded()
      let own = CGRect(x: left, y: top, width: pixels.maxX.rounded() - left, height: pixels.maxY.rounded() - top)
      c.saveGState()
      // A clip takes in every pixel it touches, so it stays just clear of the neighbours.
      c.clip(to: c.convertToUserSpace(own.insetBy(dx: 0.25, dy: 0.25)))
      c.translateBy(x: frame.minX, y: frame.maxY)
      c.scaleBy(x: 1, y: -1)
      c.draw(tile, in: CGRect(origin: .zero, size: frame.size))
      c.restoreGState()
    }
  }

  /// Paper, PDF or picture under the ink. `scale` is pixels per point.
  static func drawBackground(_ c: CGContext, _ spec: PageSpec, scale: CGFloat) {
    Paper.draw(c, spec, scale: scale)
    guard let file = spec.file else { return }
    if spec.filePage >= 0 { Pdfs.draw(c, spec) } else if let image = Pictures.get(file) { upright(c, image, spec.bounds) }
  }

  /// One path of a stroke. Without `width` it is filled.
  private struct Part {
    let path: CGPath
    let color: CGColor
    var alpha = 1.0
    var width: CGFloat?
    var grain = false
  }

  /// Finished and live strokes both come through here, so ink never changes when the pen lifts.
  private static func parts(_ stroke: Stroke, grain: Bool) -> [Part] {
    guard let first = stroke.paths.first else { return [] }
    let color = CGColor.argb(stroke.color)
    let width = stroke.constantWidth ? CGFloat(stroke.pts[2]) : nil
    var parts: [Part] = []
    if stroke.fill != 0 { parts.append(Part(path: first.line, color: .argb(stroke.fill))) }
    if stroke.pen != .pencil { return parts + [Part(path: first.line, color: color, width: width)] }
    let flat = grain ? 1 : Pencil.flat
    // Shapes have an even width, so their core is the same line drawn thinner.
    return parts + stroke.paths.flatMap { path in
      [
        Part(path: path.line, color: color, alpha: flat * Pencil.lineAlpha, width: width, grain: grain),
        Part(path: path.core ?? path.line, color: color, alpha: flat * Pencil.coreAlpha,
             width: width.map { $0 * CGFloat(Pencil.core(1)) }, grain: grain),
      ]
    }
  }

  // MARK: - Layers

  /// Every pencil path is a masked layer. A coloured in area has hundreds, so past this it moves as a picture.
  private static let maxLivePaths = 24

  /// The item as a layer in page points, for things that are still moving. `scale` is pixels per
  /// point, for what has to be drawn as a picture.
  static func layer(_ item: Item, scale: CGFloat) -> CALayer {
    let layer = CALayer()
    layer.anchorPoint = .zero
    switch item {
    case let stroke as Stroke where stroke.paths.count <= maxLivePaths: show(stroke, in: layer)
    case let picture as Picture:
      layer.bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
      layer.setAffineTransform(picture.matrix)
      layer.contents = Pictures.get(picture.file)
    default:
      layer.frame = item.bounds
      layer.contents = try? Exporter.picture([item], on: nil, region: item.bounds, scale: scale)
    }
    return layer
  }

  /// Replaces what `layer` shows, reusing its sublayers.
  static func show(_ stroke: Stroke, in layer: CALayer) {
    let parts = parts(stroke, grain: true)
    var shown = (layer.sublayers ?? []).compactMap { $0 as? PartLayer }
    if zip(shown, parts).contains(where: { $0.hasGrain != $1.grain }) {
      shown.forEach { $0.removeFromSuperlayer() }
      shown = []
    }
    while shown.count > parts.count { shown.removeLast().removeFromSuperlayer() }
    for part in parts[shown.count...] {
      let next = PartLayer(grain: part.grain ? Pencil.image(stroke.color) : nil)
      layer.addSublayer(next)
      shown.append(next)
    }
    for (target, part) in zip(shown, parts) {
      target.opacity = Float(part.alpha)
      target.shape.path = part.path
      target.shape.fillColor = part.width == nil ? part.color : nil
      target.shape.strokeColor = part.width == nil ? nil : part.color
      target.shape.lineWidth = part.width ?? 0
      let edge = (part.width ?? 0) / 2
      target.cover(part.path.boundingBox.insetBy(dx: -edge, dy: -edge))
    }
  }

  /// One pass of a stroke. With grain, the shape is the window through which the tiles show.
  private final class PartLayer: CALayer {
    let shape = CAShapeLayer()
    private let grain: CGImage?
    private var tiles: Set<Pencil.Cell> = []
    var hasGrain: Bool { grain != nil }

    init(grain: CGImage?) {
      self.grain = grain
      super.init()
      shape.lineCap = .round
      shape.lineJoin = .round
      if grain == nil { addSublayer(shape) } else { mask = shape }
    }

    override init(layer: Any) {
      grain = (layer as? PartLayer)?.grain
      super.init(layer: layer)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Lays tiles where the stroke has grown to.
    func cover(_ area: CGRect) {
      guard let grain else { return }
      for cell in Pencil.cells(over: area) where tiles.insert(cell).inserted {
        let tile = CALayer()
        tile.frame = cell.frame
        tile.contents = grain
        addSublayer(tile)
      }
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
  /// A PDF or picture under the ink, kept because it is slow to draw. It never changes.
  private var background: CGImage?
  /// Nil until the first drawing.
  private var items: [Item]?

  static func context(width: Int, height: Int) -> CGContext? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    return CGContext(
      data: nil, width: max(width, 1), height: max(height, 1), bitsPerComponent: 8, bytesPerRow: 0, space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    )
  }

  init?(_ spec: PageSpec, region: CGRect, scale: CGFloat) {
    let pixels = region.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
    guard pixels.width >= 1, pixels.height >= 1, let context = Raster.context(width: Int(pixels.width), height: Int(pixels.height))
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
    if let added = addedOnTop(next) {
      items = next
      let seen = added.filter { $0.bounds.intersects(region) }
      if seen.isEmpty { return nil }
      PageRenderer.draw(context, seen, clip: region)
      return context.makeImage()
    }
    let dirty = changedArea(next).intersection(region)
    if items == nil && spec.file != nil {
      PageRenderer.drawBackground(context, spec, scale: scale)
      background = context.makeImage()
    }
    items = next
    if dirty.isNull || dirty.isEmpty { return nil }
    // Whole pixels, so the edge of the redrawn part cannot show.
    let toPixels = CGAffineTransform(scaleX: scale, y: scale)
    let area = dirty.applying(toPixels).integral.applying(toPixels.inverted())
    context.saveGState()
    context.clip(to: area)
    if let background {
      context.saveGState()
      context.concatenate(context.ctm.inverted())
      context.draw(background, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
      context.restoreGState()
    } else { PageRenderer.drawBackground(context, spec, scale: scale) }
    PageRenderer.draw(context, next, clip: area)
    context.restoreGState()
    return context.makeImage()
  }

  /// The new items if they simply go over all there is, which spares drawing what is below them again.
  private func addedOnTop(_ next: [Item]) -> [Item]? {
    guard let items, next.count > items.count, Array(next.prefix(items.count)).isSame(as: items) else { return nil }
    let added = Array(next.suffix(from: items.count))
    return added.allSatisfy { PageRenderer.rank($0) == 2 } ? added : nil
  }

  private func changedArea(_ next: [Item]) -> CGRect {
    guard let items else { return region }
    let old = Set(items.map(ObjectIdentifier.init)), new = Set(next.map(ObjectIdentifier.init))
    let changed = items.filter { !new.contains(ObjectIdentifier($0)) } + next.filter { !old.contains(ObjectIdentifier($0)) }
    // The same items in another order may overlap differently anywhere.
    if changed.isEmpty { return items.isSame(as: next) ? .null : region }
    return changed.unionBounds()
  }
}
