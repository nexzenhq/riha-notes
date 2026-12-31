import UIKit

/// One page on screen: a picture of the whole page, a sharper one of the visible part while zoomed
/// in, and on top the ink that is not in those pictures yet.
final class PageTile {
  /// Pictures are drawn here, one at a time, so writing never waits for them.
  private static let queue = DispatchQueue(label: "riha.render", qos: .userInitiated)

  struct Detail: Equatable {
    var region: CGRect
    var scale: CGFloat
  }

  /// Only touched on `queue`.
  private final class Rasters {
    var base: Raster?
    var detail: Raster?
  }

  let spec: PageSpec
  let layer = CALayer()
  /// Page points. Holds the active gesture and the selection.
  let overlay = CALayer()
  private let paper = CALayer()
  private let base = CALayer()
  private let detail = CALayer()
  private let loose = CALayer()
  private var looseItems: [(item: Item, layer: CALayer)] = []

  private var items: [Item] = []
  private var baseScale: CGFloat = 0
  private var wanted: Detail?
  private var viewScale: CGFloat = 1
  private var baseRegion = CGRect.zero
  private var detailRegion = CGRect.zero
  private let rasters = Rasters()
  private var rendering = false
  private var stale = false

  init(_ spec: PageSpec) {
    self.spec = spec
    layer.shadowOpacity = 0.14
    layer.shadowRadius = 3
    layer.shadowOffset = CGSize(width: 0, height: 1)
    paper.backgroundColor = .argb(spec.color)
    paper.masksToBounds = true
    detail.isHidden = true
    layer.addSublayer(paper)
    paper.addSublayer(base)
    paper.addSublayer(detail)
    paper.addSublayer(loose)
    // Outside `paper`, as the selection may stick out past the page edge.
    layer.addSublayer(overlay)
    for zero in [layer, paper, base, detail, loose, overlay] { zero.anchorPoint = .zero }
  }

  func place(_ frame: CGRect, scale: CGFloat) {
    viewScale = scale
    layer.position = frame.origin
    layer.bounds = CGRect(origin: .zero, size: frame.size)
    layer.shadowPath = CGPath(rect: layer.bounds, transform: nil)
    paper.frame = layer.bounds
    base.frame = baseRegion.applying(CGAffineTransform(scaleX: scale, y: scale))
    detail.frame = detailRegion.applying(CGAffineTransform(scaleX: scale, y: scale))
    for scaled in [loose, overlay] { scaled.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale)) }
  }

  func show(_ next: [Item]) {
    if items.isSame(as: next) && baseScale > 0 { return }
    items = next
    render()
  }

  /// `scale` is pixels per page point.
  func setBase(scale: CGFloat) {
    if abs(scale - baseScale) < 0.001 { return }
    baseScale = scale
    render()
  }

  /// The visible part, sharper than the base. Nil when the base is sharp enough.
  func setDetail(_ next: Detail?) {
    if next == wanted { return }
    wanted = next
    if next == nil {
      detail.isHidden = true
      detail.contents = nil
    }
    render()
  }

  func hasDetail(for view: CGRect, scale: CGFloat) -> Bool {
    guard let wanted else { return false }
    return abs(wanted.scale / scale - 1) < 0.001 && wanted.region.contains(view)
  }

  /// Shows a finished item at once, until the pictures have caught up. It may be in place already.
  func addLoose(_ item: Item) { addLoose(item, PageRenderer.layer(item, scale: viewScale * 2)) }

  /// The same with a ready `layer`, which may leave out what the pictures have already.
  func addLoose(_ item: Item, _ layer: CALayer) {
    loose.addSublayer(layer)
    looseItems.append((item, layer))
  }

  private func render() {
    guard baseScale > 0 else { return }
    if rendering { stale = true; return }
    rendering = true
    stale = false
    let items = items, baseScale = baseScale, wanted = wanted, spec = spec, rasters = rasters
    PageTile.queue.async { [weak self] in
      if rasters.base?.scale != baseScale { rasters.base = Raster(spec, region: spec.bounds, scale: baseScale) }
      let baseImage = rasters.base?.update(items)
      var fresh = false
      if let wanted {
        fresh = rasters.detail == nil || rasters.detail?.scale != wanted.scale || rasters.detail?.region.contains(wanted.region) == false
        if fresh { rasters.detail = Raster(spec, region: wanted.region, scale: wanted.scale) }
      } else { rasters.detail = nil }
      let detailImage = rasters.detail?.update(items)
      let regions = (base: rasters.base?.region, detail: rasters.detail?.region)
      DispatchQueue.main.async {
        self?.rendered(items, baseImage, regions.base, detailImage, regions.detail)
      }
    }
  }

  private func rendered(_ drawn: [Item], _ baseImage: CGImage?, _ baseArea: CGRect?, _ detailImage: CGImage?, _ detailArea: CGRect?) {
    rendering = false
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let toView = CGAffineTransform(scaleX: viewScale, y: viewScale)
    if let baseImage, let baseArea {
      base.contents = baseImage
      baseRegion = baseArea
      base.frame = baseArea.applying(toView)
    }
    if wanted != nil, let detailImage, let detailArea {
      detail.contents = detailImage
      detailRegion = detailArea
      detail.frame = detailArea.applying(toView)
      detail.isHidden = false
    }
    let settled = Set(drawn.map(ObjectIdentifier.init)), current = Set(items.map(ObjectIdentifier.init))
    looseItems.removeAll { item, layer in
      let id = ObjectIdentifier(item)
      // An item that was replaced meanwhile stays until its replacement is drawn too.
      if !settled.contains(id) && (current.contains(id) || stale) { return false }
      layer.removeFromSuperlayer()
      return true
    }
    CATransaction.commit()
    if stale { render() }
  }
}
