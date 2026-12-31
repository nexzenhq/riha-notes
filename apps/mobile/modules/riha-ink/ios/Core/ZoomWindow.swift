import CoreGraphics

/// The magnified writing strip at the bottom of the screen. `box` is the part of the page it
/// shows. Writing past the shaded right edge slides the box along, then down to the next line.
/// A port of ZoomWindow.kt; keep them alike.
struct ZoomWindow {
  private static let advance: CGFloat = 0.72
  private static let step: CGFloat = 0.6

  var page: Int
  private(set) var box = CGRect.zero
  private(set) var panel = CGRect.zero

  /// `centerY` is the page height to start at.
  init(_ spec: PageSpec, page: Int, centerY: CGFloat, view: CGSize) {
    self.page = page
    layout(view)
    let w = spec.width * 0.36, h = w * panel.height / panel.width
    box = CGRect(x: spec.width * 0.06, y: min(max(centerY - h / 2, 0), spec.height - h), width: w, height: h)
  }

  var scale: CGFloat { panel.width / box.width }
  var viewport: Viewport { Viewport(page: page, scale: scale, left: panel.minX - box.minX * scale, top: panel.minY - box.minY * scale) }
  /// Writing that ends right of this line moves the box on.
  var advanceX: CGFloat { box.minX + box.width * ZoomWindow.advance }

  /// JS puts its buttons right above, so `stripHeight` in ZoomWindowBar.tsx must agree.
  mutating func layout(_ view: CGSize) {
    let h = min(view.height * 0.4, 280)
    panel = CGRect(x: 0, y: view.height - h, width: view.width, height: h)
    box.size.height = box.width * h / view.width
  }

  mutating func move(_ spec: PageSpec, by d: CGPoint) {
    box.origin.x += d.x
    box.origin.y += d.y
    keepInside(spec)
  }

  mutating func resize(_ spec: PageSpec, width: CGFloat) {
    box.size.width = min(max(width, spec.width * 0.12), spec.width * 0.9)
    box.size.height = box.width * panel.height / panel.width
    keepInside(spec)
  }

  mutating func forward(_ spec: PageSpec) {
    if box.maxX >= spec.width - 1 { newLine(spec) } else { move(spec, by: CGPoint(x: box.width * ZoomWindow.step, y: 0)) }
  }

  mutating func back(_ spec: PageSpec) { move(spec, by: CGPoint(x: -box.width * ZoomWindow.step, y: 0)) }

  mutating func newLine(_ spec: PageSpec) {
    box.origin = CGPoint(x: spec.width * 0.06, y: box.minY + lineStep(spec))
    keepInside(spec)
  }

  /// One ruled line on lined paper, otherwise most of the box height.
  private func lineStep(_ spec: PageSpec) -> CGFloat {
    let rule: CGFloat
    switch spec.paper {
    case "ruled", "ruled-margin", "cornell", "two-column": rule = 7 * ptPerMm
    case "ruled-wide", "checklist": rule = 9 * ptPerMm
    default: return box.height * 0.7
    }
    return rule * max(1, (box.height * 0.6 / rule).rounded())
  }

  private mutating func keepInside(_ spec: PageSpec) {
    box.origin.x = min(max(box.minX, 0), max(spec.width - box.width, 0))
    box.origin.y = min(max(box.minY, 0), max(spec.height - box.height, 0))
  }
}
