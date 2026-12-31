import UIKit

/// How every frame on the page looks: selections, the text field and the zoom window. In view points.
enum FrameLook {
  static let line: CGFloat = 1.5
  static let dash: [CGFloat] = [6, 5]
  static let tint: CGFloat = 0.07
  /// Radius of a corner knob.
  static let knob: CGFloat = 7
  /// How close a touch has to be to a knob.
  static let grab: CGFloat = 22
  /// How far the knob that rotates sits above the frame.
  static let turn: CGFloat = 30

  static func dot(_ p: CGPoint, dp: CGFloat) -> CGRect {
    CGRect(x: p.x, y: p.y, width: 0, height: 0).insetBy(dx: -knob * dp, dy: -knob * dp)
  }
}

/// Items picked with the lasso or by tapping a picture.
final class Selection {
  enum Handle: Equatable { case move, scale(corner: Int), rotate }

  let page: Int
  var items: [Item]
  /// What the lasso drew, in page points.
  private var outline: CGPath?
  var resizing: Bool
  /// The (possibly rotated) box as four corners clockwise from the top left, in page points.
  private(set) var frame: [CGPoint]
  /// Set while dragging; committed into the items when the finger lifts.
  var live = CGAffineTransform.identity

  let layer = CALayer()
  private let line = CAShapeLayer(), knobs = CAShapeLayer(), turner = CAShapeLayer()

  init(page: Int, items: [Item], outline: CGPath? = nil, resizing: Bool) {
    self.page = page
    self.items = items
    self.outline = outline
    self.resizing = resizing
    let b = items.unionBounds()
    frame = [CGPoint(x: b.minX, y: b.minY), CGPoint(x: b.maxX, y: b.minY), CGPoint(x: b.maxX, y: b.maxY), CGPoint(x: b.minX, y: b.maxY)]
    knobs.fillColor = CGColor(gray: 1, alpha: 1)
    for part in [line, knobs, turner] { layer.addSublayer(part) }
  }

  var liveFrame: [CGPoint] { frame.map { $0.applying(live) } }
  var center: CGPoint { CGPoint(x: (frame[0].x + frame[2].x) / 2, y: (frame[0].y + frame[2].y) / 2) }

  /// `distance` points above the top edge.
  private func rotateHandle(_ f: [CGPoint], _ distance: CGFloat) -> CGPoint {
    let dx = f[0].x - f[3].x, dy = f[0].y - f[3].y, len = max(hypot(dx, dy), 0.01)
    return CGPoint(x: (f[0].x + f[1].x) / 2 + dx / len * distance, y: (f[0].y + f[1].y) / 2 + dy / len * distance)
  }

  /// `dp` is one view point in page points.
  func grab(_ p: CGPoint, dp: CGFloat) -> Handle? {
    func near(_ q: CGPoint) -> Bool { hypot(q.x - p.x, q.y - p.y) < FrameLook.grab * dp }
    if resizing {
      if near(rotateHandle(frame, FrameLook.turn * dp)) { return .rotate }
      if let corner = frame.firstIndex(where: near) { return .scale(corner: corner) }
    }
    let across = CGPoint(x: frame[1].x - frame[0].x, y: frame[1].y - frame[0].y)
    let down = CGPoint(x: frame[3].x - frame[0].x, y: frame[3].y - frame[0].y)
    let unit = p.applying(CGAffineTransform(a: across.x, b: across.y, c: down.x, d: down.y, tx: frame[0].x, ty: frame[0].y).inverted())
    let mx = 14 * dp / max(hypot(across.x, across.y), 1), my = 14 * dp / max(hypot(down.x, down.y), 1)
    return unit.x > -mx && unit.x < 1 + mx && unit.y > -my && unit.y < 1 + my ? .move : nil
  }

  func commitLive() {
    items = items.map { $0.transformed(live) }
    outline = outline?.copy(using: &live)
    frame = liveFrame
    live = .identity
  }

  static func dash(_ line: CAShapeLayer, dp: CGFloat, accent: CGColor) {
    line.strokeColor = accent
    line.lineWidth = FrameLook.line * dp
    line.lineDashPattern = FrameLook.dash.map { NSNumber(value: Double($0 * dp)) }
  }

  func show(dp: CGFloat, accent: CGColor) {
    Selection.dash(line, dp: dp, accent: accent)
    knobs.isHidden = !resizing
    turner.isHidden = !resizing
    if let outline, !resizing {
      line.fillColor = accent.copy(alpha: FrameLook.tint)
      line.path = outline.copy(using: &live)
      return
    }
    let f = liveFrame, edge = CGMutablePath(), corners = CGMutablePath(), turn = rotateHandle(f, FrameLook.turn * dp)
    edge.addLines(between: f)
    edge.closeSubpath()
    if resizing { edge.addLines(between: [CGPoint(x: (f[0].x + f[1].x) / 2, y: (f[0].y + f[1].y) / 2), turn]) }
    f.forEach { corners.addEllipse(in: FrameLook.dot($0, dp: dp)) }
    line.path = edge
    line.fillColor = nil
    line.lineDashPattern = nil
    knobs.path = corners
    knobs.strokeColor = accent
    knobs.lineWidth = FrameLook.line * dp
    turner.path = CGPath(ellipseIn: FrameLook.dot(turn, dp: dp), transform: nil)
    turner.fillColor = accent
  }
}
