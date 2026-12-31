import UIKit

/// One pointer gesture made with the active tool. Coordinates are page points.
class Action {
  unowned let editor: InkEditorView
  let viewport: Viewport
  let pageId: String
  /// What the gesture shows, in page points. The editor puts it on the page and takes it away again.
  let layer = CALayer()
  /// The same again for the page or the zoom window, whichever the gesture is not in.
  var mirror: CALayer?
  /// Where `layer` and `mirror` are shown.
  weak var tile: PageTile?
  weak var mirrorTile: PageTile?
  /// Parts of the result that the page pictures show already, so `layer` stays light.
  var settled: [Item] { [] }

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

/// Pen, highlighter and shape tool.
final class InkAction: Action {
  private static let holdSeconds = 0.48

  private let tool: ToolSpec
  private let pen: PenSpec
  private let isShapeTool: Bool
  private let straight: Bool
  private var builder: StrokeBuilder
  private var raw: [Point] = []
  private var start = Point.zero
  private var last = Point.zero
  private var snapped: Shape?
  private var held = Point.zero
  private var hold: DispatchWorkItem?
  /// Finished passes of a pencil, and the point where the ones in `layer` begin.
  private var passes: [Stroke] = []
  private var passStart = 0
  /// Each batch costs new pictures of the page, but every pass in `layer` slows down drawing.
  private static let passBatch = 12
  /// With more passes than this it is colouring in, not the outline of something.
  private static let outlinePasses = 8

  override var settled: [Item] { passes }

  init(_ editor: InkEditorView, _ viewport: Viewport, _ tool: ToolSpec, hasPressure: Bool) {
    self.tool = tool
    pen = tool.penSpec
    isShapeTool = tool.type == "shape"
    straight = pen.pen == .highlighter && tool.straight
    builder = StrokeBuilder(pen, hasPressure: hasPressure)
    super.init(editor, viewport)
  }

  deinit { hold?.cancel() }

  override func move(_ p: CGPoint, pressure: Float, time: Double) {
    let p = Point(Float(p.x), Float(p.y))
    if raw.isEmpty { start = p; restartHold(p) }
    last = p
    if let snapped {
      // After a line snaps, its end keeps following the pen.
      if snapped.kind == .line { self.snapped = line(to: p) }
      return
    }
    builder.add(x: p.x, y: p.y, pressure: pressure, time: time, minGap: Float(0.35 * dp))
    if raw.last != Point(builder.last.x, builder.last.y) { raw.append(Point(builder.last.x, builder.last.y)) }
    if Polyline.distance(p, held) > Float(5 * dp) { restartHold(p) }
  }

  private func restartHold(_ p: Point) {
    held = p
    hold?.cancel()
    if !tool.holdForShape || isShapeTool || straight { return }
    let next = DispatchWorkItem { [weak self] in self?.snap() }
    hold = next
    DispatchQueue.main.asyncAfter(deadline: .now() + InkAction.holdSeconds, execute: next)
  }

  private func snap() {
    guard let shape = recognize(), shape.kind != .curve else { return }
    // Letters are small bends and loops too, so those are only tidied when long.
    let long = StrokeBuilder.length(builder.points(finished: false)) > Float(90 * dp)
    if (shape.kind == .arc || shape.kind == .freeform) && (!long || isColouringIn) { return }
    snapped = shape
    if !passes.isEmpty { passes = []; editor.refresh(pageId) }
    editor.tick(at: viewport.toView(CGPoint(x: CGFloat(last.x), y: CGFloat(last.y))))
    editor.still { refresh(predicted: nil) }
  }

  private var isColouringIn: Bool {
    nib > 0 && StrokeGeometry.turnarounds(builder.points(finished: false), nib).count >= InkAction.outlinePasses
  }

  private func recognize() -> Shape? {
    guard let shape = ShapeRecognizer.recognize(raw), shape.kind == .line else { return ShapeRecognizer.recognize(raw) }
    start = nearbyEnd(start) ?? start
    return line(to: last)
  }

  private func line(to p: Point) -> Shape { ShapeRecognizer.line(start, p, target: nearbyEnd(p)) }

  /// The closest stroke end within reach. Drawn shapes can be joined anywhere along their outline.
  private func nearbyEnd(_ p: Point) -> Point? {
    if !tool.snapEnds { return nil }
    var reach = Float(12 * dp), best: Point?
    for case let stroke as Stroke in PageStore.shared.load(pageId) where stroke.pen != .highlighter {
      if !stroke.bounds.insetBy(dx: -CGFloat(reach), dy: -CGFloat(reach)).contains(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))) { continue }
      for i in stride(from: 0, to: stroke.count, by: stroke.shape ? 1 : max(1, stroke.count - 1)) {
        let q = Point(stroke.pts[i * inkStride], stroke.pts[i * inkStride + 1]), d = Polyline.distance(p, q)
        if d < reach { reach = d; best = q }
      }
    }
    return best
  }

  private func stroke(_ shape: Shape) -> Stroke {
    Stroke(
      pen: pen.pen == .highlighter || pen.pen == .pencil ? pen.pen : .ball, color: pen.color,
      pts: shape.points.flatMap { [$0.x, $0.y, pen.width, 0] }, shape: true,
      fill: isShapeTool && tool.fillShapes && shape.closed ? 0x4000_0000 | (pen.color & 0xFFFFFF) : 0, nib: nib
    )
  }

  /// See `Stroke.nib`.
  private var nib: Float { pen.pen == .pencil ? pen.width : 0 }

  override func refresh(predicted: CGPoint?) {
    if raw.isEmpty { return }
    let stroke: Stroke
    if let shape = snapped ?? straightLine { stroke = self.stroke(shape) } else {
      let pts = builder.points(finished: false, tip: predicted.map(limited))
      stroke = nib > 0 ? pencil(pts) : Stroke(pen: pen.pen, color: pen.color, pts: pts)
    }
    for layer in [layer, mirror] { if let layer { PageRenderer.show(stroke, in: layer) } }
  }

  /// The passes still in the making. Hands older ones to the page once there are enough of them.
  private func pencil(_ pts: [Float]) -> Stroke {
    var ends = [passStart] + StrokeGeometry.turnarounds(pts, nib, from: passStart)
    // Only turns that settled points are enough to see are final.
    let done = StrokeGeometry.turnarounds(Array(pts.prefix(builder.settled(pts) * inkStride)), nib, from: passStart).count
    if done >= InkAction.passBatch {
      let fresh = (0..<done).map { part(pts, Array(ends[$0...$0 + 1])) }
      passes += fresh
      passStart = ends[done]
      ends.removeFirst(done)
      editor.addLoose(fresh, to: pageId)
      editor.refresh(pageId)
    }
    return part(pts, ends + [pts.count / inkStride - 1])
  }

  /// The passes between `ends`.
  private func part(_ pts: [Float], _ ends: [Int]) -> Stroke {
    Stroke(
      pen: pen.pen, color: pen.color, pts: Array(pts[ends[0] * inkStride..<(ends[ends.count - 1] + 1) * inkStride]), nib: nib,
      paths: zip(ends, ends.dropFirst()).map { StrokeGeometry.pass(pts, nib, from: $0, to: $1) }
    )
  }

  private var straightLine: Shape? {
    straight && Polyline.distance(start, last) > 2 ? ShapeRecognizer.line(start, last) : nil
  }

  override func end() {
    hold?.cancel()
    if raw.isEmpty { return }
    let shape = snapped ?? (isShapeTool ? recognize() : straightLine)
    let stroke = shape.map(stroke) ?? Stroke(pen: pen.pen, color: pen.color, pts: builder.points(finished: true), nib: nib)
    if passes.isEmpty {
      editor.edit(pageId, PageStore.shared.load(pageId) + [stroke], loose: [stroke])
    } else {
      // The page shows the rest of the stroke already, and swaps it for the whole one later.
      tile?.addLoose(stroke, layer)
      if let mirror { mirrorTile?.addLoose(stroke, mirror) }
      editor.edit(pageId, PageStore.shared.load(pageId) + [stroke])
    }
    editor.strokeAdded(viewport, stroke)
  }

  override func cancel() {
    hold?.cancel()
    if !passes.isEmpty { editor.refresh(pageId) }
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
  private let tool: ToolSpec
  private let outline = CAShapeLayer()

  init(_ editor: InkEditorView, _ viewport: Viewport, _ tool: ToolSpec) {
    self.tool = tool
    super.init(editor, viewport)
    Selection.dash(outline, dp: dp, accent: editor.accent)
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
    func hit(_ p: CGPoint) -> Bool { closed.contains(p, using: .evenOdd) }
    let picked = PageStore.shared.load(pageId).filter { item in
      guard item.bounds.intersects(box) else { return false }
      guard let stroke = item as? Stroke else {
        return (item is Picture ? tool.lassoPictures : tool.lassoText) && hit(CGPoint(x: item.bounds.midX, y: item.bounds.midY))
      }
      if !tool.lassoInk { return false }
      let inside = stride(from: 0, to: stroke.pts.count, by: inkStride).filter {
        hit(CGPoint(x: CGFloat(stroke.pts[$0]), y: CGFloat(stroke.pts[$0 + 1])))
      }
      return inside.count * 2 >= stroke.count
    }
    if !picked.isEmpty { editor.select(Selection(page: viewport.page, items: picked, outline: closed, resizing: false)) }
  }
}

/// Drags, scales or rotates the current selection.
final class TransformAction: Action {
  private let selection: Selection
  private let handle: Selection.Handle
  private var start: CGPoint?
  private var moved = false

  init(_ editor: InkEditorView, _ viewport: Viewport, _ selection: Selection, _ handle: Selection.Handle) {
    self.selection = selection
    self.handle = handle
    super.init(editor, viewport)
    layer.anchorPoint = .zero
  }

  override func move(_ p: CGPoint, pressure: Float, time: Double) {
    guard let start else { start = p; return }
    if !moved {
      if hypot(p.x - start.x, p.y - start.y) < 4 * dp { return }
      moved = true
      for item in selection.items.sorted(by: { PageRenderer.rank($0) < PageRenderer.rank($1) }) {
        layer.addSublayer(PageRenderer.layer(item, scale: viewport.scale * 2))
      }
      editor.lift(selection)
    }
    func around(_ c: CGPoint, _ m: CGAffineTransform) -> CGAffineTransform {
      CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(m).concatenating(CGAffineTransform(translationX: c.x, y: c.y))
    }
    let frame = selection.frame
    switch handle {
    case .move: selection.live = CGAffineTransform(translationX: p.x - start.x, y: p.y - start.y)
    case .rotate:
      let c = selection.center
      let turn = atan2(p.y - c.y, p.x - c.x) - atan2(start.y - c.y, start.x - c.x)
      // Settle on right angles, which is what people usually aim for.
      let tilt = atan2(frame[1].y - frame[0].y, frame[1].x - frame[0].x), quarter = CGFloat.pi / 2
      let nearest = ((tilt + turn) / quarter).rounded() * quarter
      let settled = abs(tilt + turn - nearest) < 4 * .pi / 180
      selection.live = around(c, CGAffineTransform(rotationAngle: settled ? nearest - tilt : turn))
    case .scale(let corner):
      let o = frame[(corner + 2) % 4], d = CGPoint(x: frame[corner].x - o.x, y: frame[corner].y - o.y)
      let s = min(max(((p.x - o.x) * d.x + (p.y - o.y) * d.y) / max(d.x * d.x + d.y * d.y, 0.01), 0.08), 20)
      selection.live = around(o, CGAffineTransform(scaleX: s, y: s))
    }
  }

  override func refresh(predicted: CGPoint?) {
    if !moved { return }
    layer.setAffineTransform(selection.live)
    editor.showSelection()
  }

  override func end() { editor.drop(selection, moved: moved) }

  override func cancel() {
    selection.live = .identity
    editor.drop(selection, moved: false)
  }
}

/// Pictures are picked with a tap; text boxes open for typing, or move when dragged.
final class TapAction: Action {
  private let isText: Bool
  private var start: CGPoint?
  private var drag: TransformAction?

  init(_ editor: InkEditorView, _ viewport: Viewport, _ tool: ToolSpec) {
    isText = tool.type == "text"
    super.init(editor, viewport)
  }

  private func hit(_ p: CGPoint) -> Item? {
    PageStore.shared.load(pageId).last {
      (isText ? $0 is TextBox : $0 is Picture) && $0.bounds.insetBy(dx: -8 * dp, dy: -8 * dp).contains(p)
    }
  }

  override func move(_ p: CGPoint, pressure: Float, time: Double) {
    if let drag { return drag.move(p, pressure: pressure, time: time) }
    guard let start else { start = p; return }
    if hypot(p.x - start.x, p.y - start.y) < 8 * dp { return }
    guard let item = hit(start) else { return }
    let selection = Selection(page: viewport.page, items: [item], resizing: !isText)
    editor.select(selection)
    let drag = TransformAction(editor, viewport, selection, .move)
    drag.move(start, pressure: pressure, time: time)
    drag.move(p, pressure: pressure, time: time)
    layer.addSublayer(drag.layer)
    self.drag = drag
  }

  override func refresh(predicted: CGPoint?) { drag?.refresh(predicted: predicted) }

  override func end() {
    if let drag {
      drag.end()
      if isText { editor.clearSelection() }
      return
    }
    guard let start else { return }
    let item = hit(start)
    if isText {
      editor.editText(page: viewport.page, item as? TextBox, at: start)
    } else if let item {
      editor.select(Selection(page: viewport.page, items: [item], resizing: true))
    } else { editor.emptyTap(viewport.toView(start)) }
  }

  override func cancel() { drag?.cancel() }
}

/// Moves or resizes the zoom window's frame on the page.
final class ZoomBoxAction: Action {
  private let resizing: Bool
  private var last: CGPoint?

  init(_ editor: InkEditorView, _ viewport: Viewport, resizing: Bool) {
    self.resizing = resizing
    super.init(editor, viewport)
  }

  override func move(_ p: CGPoint, pressure: Float, time: Double) {
    if let last { editor.dragZoomBox(from: last, to: p, resizing: resizing) }
    last = p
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
