import UIKit

/// One pointer gesture made with the active tool. Coordinates are page points.
class Action {
  unowned let editor: InkEditorView
  let viewport: Viewport
  let pageId: String
  /// What the gesture shows, in page points. The editor puts it on the page and takes it away again.
  let layer = CALayer()

  init(_ editor: InkEditorView, _ viewport: Viewport) {
    self.editor = editor
    self.viewport = viewport
    pageId = editor.layout.pages[viewport.page].id
  }

  /// One view point in page points.
  var dp: CGFloat { 1 / viewport.scale }

  /// `time` is in ms.
  func move(_ p: CGPoint, pressure: Float, time: Double) {}
  /// Called once after each batch of moves, with where the pen will probably be next.
  func refresh(predicted: CGPoint?) {}
  func end() {}
  func cancel() {}
  /// True while a second finger should turn this into panning.
  func isTentative(age: TimeInterval) -> Bool { age < 0.25 }
}

/// Pen and highlighter. The shape tool draws freehand until shapes are ported.
final class InkAction: Action {
  private let pen: PenSpec
  private let straight: Bool
  private var builder: StrokeBuilder
  private var start: CGPoint?
  private var last = CGPoint.zero

  init(_ editor: InkEditorView, _ viewport: Viewport, _ tool: ToolSpec, hasPressure: Bool) {
    pen = tool.penSpec
    straight = pen.pen == .highlighter && tool.straight
    builder = StrokeBuilder(pen, hasPressure: hasPressure)
    super.init(editor, viewport)
  }

  override func move(_ p: CGPoint, pressure: Float, time: Double) {
    if start == nil { start = p }
    last = p
    builder.add(x: Float(p.x), y: Float(p.y), pressure: pressure, time: time, minGap: Float(0.35 * dp))
  }

  override func refresh(predicted: CGPoint?) {
    guard let stroke = stroke(finished: false, predicted: predicted) else { return }
    PageRenderer.show(stroke, in: layer)
  }

  override func end() {
    guard let stroke = stroke(finished: true, predicted: nil) else { return }
    editor.edit(pageId, PageStore.shared.load(pageId) + [stroke], loose: [stroke])
  }

  private func stroke(finished: Bool, predicted: CGPoint?) -> Stroke? {
    guard builder.size > 0, let start else { return nil }
    if straight && hypot(last.x - start.x, last.y - start.y) > 2 {
      let end = levelled(from: start, to: last)
      let pts = [start, end].flatMap { p -> [Float] in [Float(p.x), Float(p.y), pen.width, 0] }
      return Stroke(pen: pen.pen, color: pen.color, pts: pts, shape: true)
    }
    let points = builder.points(finished: finished, tip: predicted.map(limited))
    return Stroke(pen: pen.pen, color: pen.color, pts: points, nib: pen.pen == .pencil ? pen.width : 0)
  }

  /// Nearly level or upright lines become exactly that.
  private func levelled(from a: CGPoint, to b: CGPoint) -> CGPoint {
    let reach = tan(6 * CGFloat.pi / 180), dx = abs(b.x - a.x), dy = abs(b.y - a.y)
    if dy < dx * reach { return CGPoint(x: b.x, y: a.y) }
    if dx < dy * reach { return CGPoint(x: a.x, y: b.y) }
    return b
  }

  /// Long guesses overshoot on sharp turns and look like flicker.
  private func limited(_ p: CGPoint) -> (x: Float, y: Float) {
    let from = builder.last
    let dx = Float(p.x) - from.x, dy = Float(p.y) - from.y
    let k = min(1, Float(14 * dp) / max(hypot(dx, dy), 0.01))
    return (from.x + dx * k, from.y + dy * k)
  }

  /// Short, quick marks so far. If a second finger lands now, the user meant to pan or pinch.
  override func isTentative(age: TimeInterval) -> Bool {
    age < 0.18 && StrokeBuilder.length(builder.points(finished: false)) < Float(24 * dp)
  }
}

final class EraseAction: Action {
  private let tool: ToolSpec
  private let before: [Item]
  private let radius: CGFloat
  private var last: CGPoint?
  private let cursor = CAShapeLayer()

  init(_ editor: InkEditorView, _ viewport: Viewport, _ tool: ToolSpec) {
    self.tool = tool
    radius = tool.eraserSize / 2 / viewport.scale
    before = PageStore.shared.load(editor.layout.pages[viewport.page].id)
    super.init(editor, viewport)
    cursor.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2), transform: nil)
    cursor.fillColor = .argb(0x3388_8888)
    cursor.strokeColor = CGColor(gray: 0.4, alpha: 0.6)
    cursor.lineWidth = dp
    layer.addSublayer(cursor)
  }

  override func move(_ p: CGPoint, pressure: Float, time: Double) {
    let from = last ?? p
    last = p
    cursor.position = p
    // Fast swipes skip far between samples; fill in so nothing is missed.
    let steps = max(1, Int(ceil(hypot(p.x - from.x, p.y - from.y) / (radius * 0.6))))
    var items = PageStore.shared.load(pageId)
    for i in 1...steps {
      let t = CGFloat(i) / CGFloat(steps)
      items = erase(items, CGPoint(x: from.x + (p.x - from.x) * t, y: from.y + (p.y - from.y) * t))
    }
    editor.replace(pageId, items)
  }

  private func erase(_ items: [Item], _ p: CGPoint) -> [Item] {
    items.flatMap { item in (item as? Stroke).flatMap { remains(of: $0, p) } ?? [item] }
  }

  /// Nil when the stroke is untouched.
  private func remains(of stroke: Stroke, _ p: CGPoint) -> [Item]? {
    if tool.highlighterOnly && stroke.pen != .highlighter { return nil }
    if !stroke.bounds.insetBy(dx: -radius, dy: -radius).contains(p) { return nil }
    let x = Float(p.x), y = Float(p.y), r = Float(radius)
    if tool.eraser == "stroke" { return Eraser.touches(stroke.pts, x, y, r) ? [] : nil }
    return Eraser.cut(stroke.pts, x, y, r, minFragment: tool.eraser == "precision" ? 0.4 : r * 1.2)?
      .map { Stroke(pen: stroke.pen, color: stroke.color, pts: $0, shape: stroke.shape, nib: stroke.nib) }
  }

  override func end() {
    let after = PageStore.shared.load(pageId)
    if !after.isSame(as: before) { editor.record(Edit(pageId: pageId, before: before, after: after)) }
    editor.onToolFinished()
  }

  override func cancel() { editor.replace(pageId, before) }
}

final class LassoAction: Action {
  private var points: [CGPoint] = []
  private let picksInk: Bool
  private let outline = CAShapeLayer()

  init(_ editor: InkEditorView, _ viewport: Viewport, _ tool: ToolSpec) {
    picksInk = tool.lassoInk
    super.init(editor, viewport)
    Selection.style(outline, dp: dp, accent: editor.accent)
    outline.fillColor = nil
    layer.addSublayer(outline)
  }

  private var path: CGPath {
    let path = CGMutablePath()
    path.addLines(between: points)
    return path
  }

  override func move(_ p: CGPoint, pressure: Float, time: Double) {
    if let last = points.last, hypot(p.x - last.x, p.y - last.y) < dp { return }
    points.append(p)
  }

  override func refresh(predicted: CGPoint?) { outline.path = path }

  override func end() {
    guard let first = points.first else { return }
    let closed = CGMutablePath()
    closed.addPath(path)
    closed.closeSubpath()
    let box = closed.boundingBox
    if max(box.width, box.height) < 10 * dp { return editor.emptyTap(viewport.toView(first)) }
    let picked = PageStore.shared.load(pageId).compactMap { $0 as? Stroke }.filter { stroke in
      guard picksInk, stroke.bounds.intersects(box) else { return false }
      let inside = stride(from: 0, to: stroke.pts.count, by: inkStride).filter {
        closed.contains(CGPoint(x: CGFloat(stroke.pts[$0]), y: CGFloat(stroke.pts[$0 + 1])), using: .evenOdd)
      }
      return inside.count * 2 >= stroke.count
    }
    if !picked.isEmpty { editor.select(Selection(page: viewport.page, strokes: picked, outline: closed)) }
  }
}

/// Strokes picked with the lasso. The iPad can move them; resizing and turning come with the full port.
final class Selection {
  let page: Int
  var strokes: [Stroke]
  /// Page points.
  private(set) var outline: CGPath
  let layer = CAShapeLayer()

  init(page: Int, strokes: [Stroke], outline: CGPath) {
    self.page = page
    self.strokes = strokes
    self.outline = outline
  }

  static func style(_ layer: CAShapeLayer, dp: CGFloat, accent: CGColor) {
    layer.strokeColor = accent
    layer.fillColor = accent.copy(alpha: 0.07)
    layer.lineWidth = 1.5 * dp
    layer.lineDashPattern = [6, 5].map { NSNumber(value: $0 * Double(dp)) }
  }

  func show(dp: CGFloat, accent: CGColor) {
    Selection.style(layer, dp: dp, accent: accent)
    layer.path = outline
  }

  func grabs(_ p: CGPoint, dp: CGFloat) -> Bool {
    outline.boundingBox.insetBy(dx: -14 * dp, dy: -14 * dp).contains(p)
  }

  func move(by offset: CGPoint) {
    var m = CGAffineTransform(translationX: offset.x, y: offset.y)
    strokes = strokes.map { $0.transformed(m) }
    outline = outline.copy(using: &m) ?? outline
  }
}

final class MoveAction: Action {
  private let selection: Selection
  private var start: CGPoint?
  private var offset = CGPoint.zero
  private var moved = false

  init(_ editor: InkEditorView, _ viewport: Viewport, _ selection: Selection) {
    self.selection = selection
    super.init(editor, viewport)
  }

  override func move(_ p: CGPoint, pressure: Float, time: Double) {
    guard let start else { start = p; return }
    offset = CGPoint(x: p.x - start.x, y: p.y - start.y)
    if !moved {
      if hypot(offset.x, offset.y) < 4 * dp { return }
      moved = true
      selection.strokes.map(PageRenderer.layer).forEach(layer.addSublayer)
      editor.lift(selection)
    }
    layer.position = offset
    selection.layer.position = offset
  }

  override func end() {
    selection.layer.position = .zero
    editor.drop(selection, by: moved ? offset : nil)
  }

  override func cancel() {
    offset = .zero
    end()
  }
}

/// A fading red dot or trail for pointing at things. Never saved.
final class LaserAction: Action {
  private let trail: Bool
  private let path = CGMutablePath()
  private let glow = CAShapeLayer(), line = CAShapeLayer(), dot = CAShapeLayer()

  init(_ editor: InkEditorView, _ viewport: Viewport, _ tool: ToolSpec) {
    trail = tool.laserTrail
    super.init(editor, viewport)
    let color = CGColor.argb(Int32(truncatingIfNeeded: tool.color)).copy(alpha: 1)
    for (shape, width, alpha) in [(glow, 11.0, 0.25), (line, 4.0, 1.0)] {
      shape.fillColor = nil
      shape.strokeColor = color?.copy(alpha: alpha)
      shape.lineWidth = width * dp
      shape.lineCap = .round
      shape.lineJoin = .round
      layer.addSublayer(shape)
    }
    dot.path = CGPath(ellipseIn: CGRect(x: -6 * dp, y: -6 * dp, width: 12 * dp, height: 12 * dp), transform: nil)
    dot.fillColor = color
    dot.strokeColor = color?.copy(alpha: 0.25)
    dot.lineWidth = 14 * dp
    layer.addSublayer(dot)
  }

  override func move(_ p: CGPoint, pressure: Float, time: Double) {
    if path.isEmpty { path.move(to: p) } else { path.addLine(to: p) }
    dot.position = p
  }

  override func refresh(predicted: CGPoint?) {
    if !trail { return }
    for shape in [glow, line] { shape.path = path.copy() }
  }

  override func end() { editor.fade(layer, on: viewport.page) }
}
