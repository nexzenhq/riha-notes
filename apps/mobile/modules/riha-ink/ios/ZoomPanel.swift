import UIKit

/// Shows a `ZoomWindow`: the strip at the bottom of the screen and its frame on the page.
final class ZoomPanel {
  var window: ZoomWindow
  /// The strip, in view points.
  let layer = CALayer()
  /// In page points, for the overlay of the page.
  let frame = CALayer()
  private(set) var tile: PageTile
  private let clip = CALayer(), shade = CALayer(), edge = CALayer()
  private let outline = CAShapeLayer(), knob = CAShapeLayer()

  init(_ window: ZoomWindow, _ spec: PageSpec) {
    self.window = window
    tile = PageTile(spec)
    clip.masksToBounds = true
    clip.backgroundColor = CGColor(gray: 1, alpha: 1)
    // A soft edge, so the strip reads as a layer above the page.
    layer.shadowOpacity = 0.2
    layer.shadowRadius = 4
    layer.shadowOffset = .zero
    clip.addSublayer(tile.layer)
    clip.addSublayer(shade)
    layer.addSublayer(clip)
    layer.addSublayer(edge)
    frame.addSublayer(outline)
    frame.addSublayer(knob)
  }

  /// `pixels` is pixels per view point.
  func show(_ spec: PageSpec, pixels: CGFloat, accent: CGColor) {
    if tile.spec != spec {
      let new = PageTile(spec)
      clip.replaceSublayer(tile.layer, with: new.layer)
      tile = new
    }
    let panel = window.panel, box = window.box, scale = window.scale
    layer.frame = panel
    layer.shadowPath = CGPath(rect: layer.bounds, transform: nil)
    clip.frame = layer.bounds
    edge.frame = CGRect(x: 0, y: -1, width: panel.width, height: 2)
    edge.backgroundColor = accent
    // Writing that ends in here moves the box on.
    let from = (window.advanceX - box.minX) * scale
    shade.frame = CGRect(x: from, y: 0, width: panel.width - from, height: panel.height)
    shade.backgroundColor = accent.copy(alpha: FrameLook.tint)

    let corner = CGPoint(x: -box.minX * scale, y: -box.minY * scale)
    tile.place(CGRect(origin: corner, size: CGSize(width: spec.width * scale, height: spec.height * scale)), scale: scale)
    // Only seen while moving. The part in the box gets its own sharp picture, with a little extra
    // around it, so nudging the box rarely needs a new one.
    tile.setBase(scale: 1)
    if !tile.hasDetail(for: box, scale: scale * pixels) {
      let region = box.insetBy(dx: -box.width * 0.3, dy: -box.height * 0.3).intersection(spec.bounds)
      tile.setDetail(PageTile.Detail(region: region, scale: scale * pixels))
    }
  }

  /// `dp` is one view point in page points.
  func showFrame(dp: CGFloat, accent: CGColor) {
    outline.path = CGPath(rect: window.box, transform: nil)
    outline.fillColor = accent.copy(alpha: FrameLook.tint)
    outline.strokeColor = accent
    outline.lineWidth = FrameLook.line * dp
    knob.path = CGPath(ellipseIn: FrameLook.dot(CGPoint(x: window.box.maxX, y: window.box.maxY), dp: dp), transform: nil)
    knob.fillColor = accent
  }
}
