import CoreGraphics
import Foundation

enum Exporter {
  /// Writes pages to one PDF. Ink and text stay vector, and imported PDF pages keep their original
  /// content (selectable text, small size) with the ink laid on top.
  static func pdf(_ pages: [PageSpec], to target: URL) throws {
    guard let c = CGContext(target as CFURL, mediaBox: nil, nil) else { throw AssetError(message: "The PDF could not be saved") }
    for spec in pages {
      var box = spec.bounds
      c.beginPage(mediaBox: &box)
      c.translateBy(x: 0, y: spec.height)
      c.scaleBy(x: 1, y: -1)
      PageRenderer.drawBackground(c, spec, scale: 2.5)
      PageRenderer.draw(c, PageStore.shared.load(spec.id), clip: spec.bounds, grain: false)
      c.endPage()
    }
    c.closePDF()
  }

  /// A picture of part of a page, or of loose items when there is no `paper`.
  static func picture(_ items: [Item], on paper: PageSpec?, region: CGRect, scale: CGFloat) throws -> CGImage {
    guard let c = Raster.context(width: Int((region.width * scale).rounded(.up)), height: Int((region.height * scale).rounded(.up))) else {
      throw AssetError(message: "The picture could not be drawn")
    }
    c.translateBy(x: 0, y: CGFloat(c.height))
    c.scaleBy(x: scale, y: -scale)
    c.translateBy(x: -region.minX, y: -region.minY)
    if let paper { PageRenderer.drawBackground(c, paper, scale: scale) }
    PageRenderer.draw(c, items, clip: region)
    guard let image = c.makeImage() else { throw AssetError(message: "The picture could not be drawn") }
    return image
  }

  /// The whole page, `width` pixels wide.
  static func page(_ spec: PageSpec, width: Int) throws -> CGImage {
    try picture(PageStore.shared.load(spec.id), on: spec, region: spec.bounds, scale: CGFloat(max(width, 1)) / spec.width)
  }
}
