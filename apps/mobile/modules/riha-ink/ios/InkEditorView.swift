import ExpoModulesCore
import UIKit

/// The note canvas on iPad: pages, camera, touch routing and drawing. Toolbars live in JS and only
/// send settings in and get events out, so ink never crosses to JS.
///
/// A thin version of InkEditorView.kt. It draws, erases, moves and saves ink. Shapes, text,
/// pictures, elements and the zoom window are still to be ported.
final class InkEditorView: ExpoView, UIPencilInteractionDelegate {
  let onHistoryChange = EventDispatcher()
  let onPageChange = EventDispatcher()
  let onRest = EventDispatcher()
  let onPageSaved = EventDispatcher()
  let onSelectionChange = EventDispatcher()
  let onEmptyTap = EventDispatcher()
  let onPullPastEnd = EventDispatcher()
  let onToolFinished = EventDispatcher()
  let onTap = EventDispatcher()
  let onTextEditing = EventDispatcher()
  let onStylus = EventDispatcher()
  let onEraserToggle = EventDispatcher()

  private static let maxZoom: CGFloat = 6
  /// A hand that lands this soon after the pen is only resting.
  private static let palmSeconds = 0.4
  /// Radius in points. Wider than any finger.
  private static let palmRadius: CGFloat = 60
  private static let pullDistance: CGFloat = 70
  /// Sharpest whole-page picture, in pixels across. Beyond it the visible part gets its own.
  private static let maxBaseWidth: CGFloat = 2000
  private static let slop: CGFloat = 8

  private(set) var layout = PageLayout()
  var accent = CGColor.argb(-0x26A8C1)
  var fingerDraws = true
  private var tool = ToolSpec()

  private var documentId = ""
  private var history = History()
  private var initialPage = 0
  private var initialPosition: Position?
  private var placed = false
  private var page = -1
  /// Pages on screen and the ones next to them, by id.
  private var tiles: [String: PageTile] = [:]
  private var selection: Selection?
  /// Off the page while they are dragged.
  private var lifted: Set<ObjectIdentifier> = []
  /// Copied strokes, shared by all documents while the app runs.
  private static var clipboard: [Stroke] = []

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    clipsToBounds = true
    isMultipleTouchEnabled = true
    let pencil = UIPencilInteraction()
    pencil.delegate = self
    addInteraction(pencil)
    layer.addSublayer(pullBadge)
  }

  /// Double-tapping the Apple Pencil works like the eraser button on other pens.
  func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
    if action == nil { onEraserToggle() }
  }

  /// Turns off the system's three-finger undo, which would fight with ours.
  override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

  // MARK: - Props

  /// Latest props. React sets them in no fixed order, but a new document must land before its pages.
  struct Props {
    var documentId = ""
    var initialPage = 0
    var initialPosition: Position?
    var vertical = true
    var pages: [PageSpec] = []
    var tool = ToolSpec()
  }
  var nextProps = Props()

  func applyProps() {
    still {
      setDocument(nextProps.documentId)
      initialPage = nextProps.initialPage
      initialPosition = nextProps.initialPosition
      setVertical(nextProps.vertical)
      setPages(nextProps.pages)
      if nextProps.tool.type != tool.type { clearSelection() }
      tool = nextProps.tool
    }
  }

  private func setDocument(_ id: String) {
    if id == documentId { return }
    closeTransient()
    documentId = id
    history = History.of(id)
    placed = false
    page = -1
    emitHistory()
  }

  private func setPages(_ pages: [PageSpec]) {
    if pages == layout.pages { return }
    finishAction()
    clearSelection()
    let here = layout.pages.indices.contains(page) ? layout.pages[page].id : nil
    layout.pages = pages
    history.retain(Set(pages.map(\.id)))
    if placed && !pages.isEmpty {
      // Pages may have been added or moved above; stay on the same paper.
      if let now = pages.firstIndex(where: { $0.id == here }), now != page { jump(to: now) }
      layout.clamp(layout.current)
    }
    page = -1
    place()
    cameraMoved()
  }

  private func setVertical(_ vertical: Bool) {
    if vertical == layout.vertical { return }
    finishAction()
    let here = layout.current
    layout.vertical = vertical
    if placed { layout.zoom = 1; jump(to: here); cameraMoved() }
  }

  // MARK: - Lifecycle

  /// Also runs for every step of a window resize.
  override func layoutSubviews() {
    super.layoutSubviews()
    let size = bounds.size
    if size.width <= 0 || size.height <= 0 || size == layout.size { return }
    still {
      // A gesture is tied to where the page was, so keep what is drawn so far.
      finishAction()
      let keep = placed && !layout.pages.isEmpty ? layout.current : nil
      let paperTop = keep.map { layout.viewport($0).toPage(.zero).y } ?? 0
      let sameWidth = size.width == layout.size.width
      layout.pixels = window?.screen.scale ?? traitCollection.displayScale
      layout.resize(size)
      if let keep {
        // Toolbars showing or hiding only change the height; anything else re-fits the page.
        if !sameWidth { jump(to: keep); layout.y += max(0, paperTop) * layout.scale(keep) }
        layout.clamp(keep)
      }
      place()
      cameraMoved()
    }
  }

  private func place() {
    if placed || layout.size.width == 0 || layout.pages.isEmpty { return }
    placed = true
    layout.zoom = 1
    let page = min(max(initialPage, 0), layout.pages.count - 1)
    guard let at = initialPosition else { return jump(to: page) }
    layout.show(page, at: CGPoint(x: at.x, y: at.y), zoom: at.zoom)
  }

  private func jump(to index: Int) {
    layout.x = layout.minX(index)
    layout.y = layout.pageY(index)
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil { return still { cameraMoved() } }
    closeTransient()
    PageStore.shared.flush()
  }

  /// Finishes anything half-done, so nothing is lost when leaving the page.
  private func closeTransient() {
    finishAction()
    navigating = false
    down = []
    clearSelection()
    motion.stop()
  }

  /// Layers animate every change by default, which would make ink and pages lag behind the hand.
  private func still(_ change: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    change()
    CATransaction.commit()
  }

  // MARK: - Editing

  private func refresh(_ pageId: String) {
    guard let tile = tiles[pageId] else { return }
    let items = PageStore.shared.load(pageId)
    tile.show(lifted.isEmpty ? items : items.filter { !lifted.contains(ObjectIdentifier($0)) })
  }

  /// Applies a finished change and makes it undoable. `loose` shows at once, before the page is redrawn.
  func edit(_ pageId: String, _ after: [Item], loose: [Stroke] = []) {
    let before = PageStore.shared.load(pageId)
    loose.forEach { tiles[pageId]?.addLoose($0) }
    replace(pageId, after)
    record(Edit(pageId: pageId, before: before, after: after))
  }

  /// Changes a page without adding an undo step, for gestures still in progress.
  func replace(_ pageId: String, _ items: [Item]) {
    if PageStore.shared.load(pageId).isSame(as: items) { return }
    PageStore.shared.set(pageId, items) { [weak self] in
      DispatchQueue.main.async { self?.onPageSaved(["id": pageId]) }
    }
    refresh(pageId)
  }

  func record(_ edit: Edit) {
    history.record(edit)
    emitHistory()
  }

  func undo() { step { history.undo().map { ($0.pageId, $0.before) } } }
  func redo() { step { history.redo().map { ($0.pageId, $0.after) } } }

  private func step(_ next: () -> (String, [Item])?) {
    if action != nil { return }
    still {
      clearSelection()
      guard let (pageId, items) = next() else { return }
      replace(pageId, items)
      // Show what changed if it is off screen.
      if let index = layout.pages.firstIndex(where: { $0.id == pageId }), !layout.isVisible(index) { goToPage(index, animated: true) }
      emitHistory()
    }
  }

  private func emitHistory() { onHistoryChange(["canUndo": history.canUndo, "canRedo": history.canRedo]) }

  func clearPage(inkOnly: Bool) {
    if layout.pages.isEmpty { return }
    finishAction()
    clearSelection()
    let id = layout.pages[layout.current].id
    let items = PageStore.shared.load(id)
    let left = inkOnly ? items.filter { !($0 is Stroke) } : []
    if left.count != items.count { edit(id, left) }
  }

  // MARK: - Selection

  private func tile(of selection: Selection) -> PageTile? { tiles[layout.pages[selection.page].id] }

  func select(_ next: Selection) {
    clearSelection()
    selection = next
    next.show(dp: 1 / layout.scale(next.page), accent: accent)
    tile(of: next)?.overlay.addSublayer(next.layer)
    emitSelection()
  }

  private func clearSelection() {
    guard let selection else { return }
    self.selection = nil
    selection.layer.removeFromSuperlayer()
    emitSelection()
  }

  /// Takes the selected strokes off the page while they are dragged.
  func lift(_ selection: Selection) {
    lifted = Set(selection.strokes.map(ObjectIdentifier.init))
    refresh(layout.pages[selection.page].id)
    onSelectionChange(["active": false])
  }

  func drop(_ selection: Selection, by offset: CGPoint?) {
    guard let offset else { return emitSelection() }
    let id = layout.pages[selection.page].id, old = selection.strokes
    lifted = []
    selection.move(by: offset)
    swap(id, old, selection.strokes)
    selection.show(dp: 1 / layout.scale(selection.page), accent: accent)
    emitSelection()
  }

  /// Replaces strokes one for one, keeping their stacking order.
  private func swap(_ pageId: String, _ old: [Stroke], _ new: [Stroke]) {
    let changes = Dictionary(uniqueKeysWithValues: zip(old.map(ObjectIdentifier.init), new))
    edit(pageId, PageStore.shared.load(pageId).map { changes[ObjectIdentifier($0)] ?? $0 }, loose: new)
  }

  private func emitSelection() {
    guard let selection else { return onSelectionChange(["active": false]) }
    let viewport = layout.viewport(selection.page), box = selection.strokes.unionBounds()
    let origin = viewport.toView(box.origin)
    onSelectionChange([
      "active": true, "x": origin.x, "y": origin.y, "width": box.width * viewport.scale, "height": box.height * viewport.scale,
      "count": selection.strokes.count, "hasInk": true, "hasPicture": false, "resizing": false,
    ])
  }

  func emptyTap(_ p: CGPoint) {
    clearSelection()
    onEmptyTap(["x": p.x, "y": p.y, "canPaste": !InkEditorView.clipboard.isEmpty])
  }

  func selectionAction(_ name: String, color: Int?) {
    guard let selection else { return }
    let id = layout.pages[selection.page].id, strokes = selection.strokes
    var others: [Item] {
      let picked = Set(strokes.map(ObjectIdentifier.init))
      return PageStore.shared.load(id).filter { !picked.contains(ObjectIdentifier($0)) }
    }
    still {
      switch name {
      case "copy": InkEditorView.clipboard = strokes; clearSelection()
      case "cut": InkEditorView.clipboard = strokes; edit(id, others); clearSelection()
      case "delete": edit(id, others); clearSelection()
      case "duplicate": add(strokes, to: selection.page, CGAffineTransform(translationX: 14, y: 14))
      case "front": edit(id, others + strokes)
      case "back": edit(id, strokes + others)
      case "recolor":
        guard let color else { return }
        selection.strokes = strokes.map { $0.recolored(Int32(truncatingIfNeeded: color)) }
        swap(id, strokes, selection.strokes)
      default: clearSelection()
      }
    }
  }

  /// Adds moved copies and selects them.
  private func add(_ strokes: [Stroke], to page: Int, _ m: CGAffineTransform) {
    let id = layout.pages[page].id, copies = strokes.map { $0.transformed(m) }
    edit(id, PageStore.shared.load(id) + copies, loose: copies)
    let box = copies.unionBounds().insetBy(dx: -4, dy: -4)
    select(Selection(page: page, strokes: copies, outline: CGPath(rect: box, transform: nil)))
  }

  /// Pastes centred on a view position, or on the middle of the screen.
  func paste(at point: CGPoint?) {
    let strokes = InkEditorView.clipboard
    if strokes.isEmpty || layout.pages.isEmpty { return }
    still {
      clearSelection()
      let spot = point ?? CGPoint(x: bounds.midX, y: bounds.midY)
      let target = layout.page(at: spot) ?? layout.current
      let spec = layout.pages[target], box = strokes.unionBounds(), at = layout.viewport(target).toPage(spot)
      let fit = min(1, spec.width * 0.95 / box.width, spec.height * 0.95 / box.height)
      let halfWidth = box.width * fit / 2, halfHeight = box.height * fit / 2
      let x = min(max(at.x, halfWidth), spec.width - halfWidth), y = min(max(at.y, halfHeight), spec.height - halfHeight)
      add(strokes, to: target, CGAffineTransform(translationX: -box.midX, y: -box.midY)
        .concatenating(CGAffineTransform(scaleX: fit, y: fit))
        .concatenating(CGAffineTransform(translationX: x, y: y)))
    }
  }

  // MARK: - Camera

  private let motion = Motion()

  func goToPage(_ index: Int, animated: Bool) {
    guard layout.pages.indices.contains(index) else { return }
    finishAction()
    motion.stop()
    let x = layout.minX(index), y = layout.pageY(index)
    if animated && abs(index - layout.current) <= 2 { return animate(zoom: layout.zoom, x: x, y: y) }
    layout.x = x
    layout.y = y
    still { cameraMoved() }
  }

  private func animate(zoom: CGFloat, x: CGFloat, y: CGFloat) {
    let from = (zoom: layout.zoom, x: layout.x, y: layout.y)
    var passed = 0.0
    motion.run { [weak self] seconds in
      guard let self else { return false }
      passed += seconds
      let t = 1 - pow(1 - min(passed / 0.26, 1), 3.6)
      layout.zoom = from.zoom + (zoom - from.zoom) * t
      layout.x = from.x + (x - from.x) * t
      layout.y = from.y + (y - from.y) * t
      still { self.cameraMoved() }
      return t < 1
    }
  }

  /// Zooms around a point, ending in a resting position.
  private func animate(zoom: CGFloat, around focus: CGPoint) {
    var target = layout
    target.zoomAround(focus, zoom)
    target.clamp(target.current)
    animate(zoom: zoom, x: target.x, y: target.y)
  }

  private func fling(_ velocity: CGPoint, x: ClosedRange<CGFloat>, y: ClosedRange<CGFloat>) {
    var speed = CGPoint(x: -velocity.x, y: -velocity.y)
    motion.run { [weak self] seconds in
      guard let self else { return false }
      layout.x = min(max(layout.x + speed.x * seconds, x.lowerBound), x.upperBound)
      layout.y = min(max(layout.y + speed.y * seconds, y.lowerBound), y.upperBound)
      // The same friction as the system's own scrolling.
      let drag = pow(0.998, seconds * 1000)
      speed = CGPoint(x: speed.x * drag, y: speed.y * drag)
      still { self.cameraMoved() }
      let stuckX = layout.x == x.lowerBound || layout.x == x.upperBound, stuckY = layout.y == y.lowerBound || layout.y == y.upperBound
      return (!stuckX && abs(speed.x) > 12) || (!stuckY && abs(speed.y) > 12)
    }
  }

  /// Eases to a resting position after the fingers lift, or carries on with a fling.
  private func settle(_ v: CGPoint) {
    if layout.pages.isEmpty { return }
    let zoom = min(max(layout.zoom, layout.minZoom), InkEditorView.maxZoom)
    if zoom != layout.zoom { return animate(zoom: zoom, around: focus) }
    let from = layout.vertical ? 0 : min(max(anchorPage, 0), layout.pages.count - 1)
    let low = layout.minX(from), high = layout.maxX(from)
    var target = from
    if !layout.vertical {
      let push = bounds.width * 0.22
      if layout.x > high + push || (layout.x > high + 4 && v.x < -500) { target += 1 }
      if layout.x < low - push || (layout.x < low - 4 && v.x > 500) { target -= 1 }
      target = min(max(target, 0), layout.pages.count - 1)
    }
    let maxY = layout.maxY(target)
    if target != from || !(low...high).contains(layout.x) || !(0...maxY).contains(layout.y) {
      let x = target < from ? layout.maxX(target) : target > from ? layout.minX(target) : min(max(layout.x, low), high)
      return animate(zoom: zoom, x: x, y: min(max(layout.y, 0), maxY))
    }
    if hypot(v.x, v.y) < 200 { return cameraMoved() }
    fling(v, x: low...high, y: 0...maxY)
  }

  private func cameraMoved() {
    guard layout.size.width > 0, !layout.pages.isEmpty, window != nil else { return }
    let current = layout.current
    if current != page {
      page = current
      onPageChange(["index": current])
    }
    showTiles()
    drawPull()
    later(&sharpening, 0.08) { $0.sharpen() }
    if let selection {
      selection.show(dp: 1 / layout.scale(selection.page), accent: accent)
      later(&selectionSettling, 0.12) { if $0.action == nil && !$0.navigating { $0.emitSelection() } }
    }
  }

  private func showTiles() {
    let shown = layout.visible
    guard let first = shown.first, let last = shown.last else { return }
    let near = max(first - 1, 0)...min(last + 1, layout.pages.count - 1)
    let ids = Set(near.map { layout.pages[$0].id })
    for (id, tile) in tiles where !ids.contains(id) {
      tile.layer.removeFromSuperlayer()
      tiles[id] = nil
    }
    PageStore.shared.trim(keep: ids)
    for i in near {
      let spec = layout.pages[i]
      var tile = tiles[spec.id]
      if tile?.spec != spec {
        tile?.layer.removeFromSuperlayer()
        let new = PageTile(spec)
        tiles[spec.id] = new
        layer.insertSublayer(new.layer, below: pullBadge)
        if let selection, selection.page == i { new.overlay.addSublayer(selection.layer) }
        tile = new
      }
      tile?.place(layout.frame(i), scale: layout.scale(i))
      tile?.setBase(scale: baseScale(i))
      refresh(spec.id)
    }
  }

  /// Pixels per page point of the whole-page picture.
  private func baseScale(_ i: Int) -> CGFloat {
    min(layout.size.width * layout.pixels, InkEditorView.maxBaseWidth) / layout.pages[i].width
  }

  private var sharpening: DispatchWorkItem?
  private var selectionSettling: DispatchWorkItem?

  /// Runs `work` once this was not called again for `delay` seconds.
  private func later(_ item: inout DispatchWorkItem?, _ delay: TimeInterval, _ work: @escaping (InkEditorView) -> Void) {
    item?.cancel()
    let next = DispatchWorkItem { [weak self] in
      guard let self, window != nil else { return }
      still { work(self) }
    }
    item = next
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: next)
  }

  /// Draws the visible part of each page at the current zoom once the camera rests.
  private func sharpen() {
    if !layout.pages.isEmpty {
      let page = layout.current, corner = layout.viewport(page).toPage(.zero)
      onRest(["page": page, "x": corner.x, "y": corner.y, "zoom": layout.zoom])
    }
    let shown = Set(layout.visible)
    for (i, spec) in layout.pages.enumerated() {
      guard let tile = tiles[spec.id] else { continue }
      let scale = layout.scale(i) * layout.pixels
      let viewport = layout.viewport(i), corner = viewport.toPage(CGPoint(x: bounds.maxX, y: bounds.maxY))
      let origin = viewport.toPage(.zero)
      let view = CGRect(x: origin.x, y: origin.y, width: corner.x - origin.x, height: corner.y - origin.y).intersection(spec.bounds)
      if !shown.contains(i) || view.isEmpty || scale <= baseScale(i) * 1.02 { tile.setDetail(nil); continue }
      if tile.hasDetail(for: view, scale: scale) { continue }
      let region = view.insetBy(dx: -view.width * 0.2, dy: -view.height * 0.2).intersection(spec.bounds)
      tile.setDetail(PageTile.Detail(region: region, scale: scale))
    }
  }

  // MARK: - Touch

  private var action: Action?
  private var actionTouch: UITouch?
  private var actionStarted: TimeInterval = 0
  /// Fingers that pan and zoom. Palms and the drawing touch are not in here.
  private var down: [UITouch] = []
  private var navigating = false
  private var anchorPage = 0
  private var focus = CGPoint.zero
  private var span: CGFloat = 0
  private var velocity = VelocityTracker()
  private var lastPenTime: TimeInterval = 0
  private var penSeen = false
  private var fingers = 0
  private var travelled: CGFloat = 0
  private var downTime: TimeInterval = 0
  private var lastTapTime: TimeInterval = 0

  /// A mouse or trackpad draws too, but has no pressure.
  private func isPen(_ touch: UITouch) -> Bool { touch.type == .pencil || touch.type == .indirectPointer }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    still { for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) { began(touch, event) } }
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    still {
      if let actionTouch, touches.contains(actionTouch) { feed(actionTouch, event) }
      guard navigating, touches.contains(where: down.contains) else { return }
      // A palm lands small and spreads out, so it can only be told apart after a moment.
      if down.contains(where: { $0.majorRadius > InkEditorView.palmRadius }) {
        down = []
        return endNavigation(.zero)
      }
      navigate()
    }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    still { for touch in touches { ended(touch, event) } }
  }

  /// The system took the touch away, usually a palm or an edge swipe.
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    still {
      if let actionTouch, touches.contains(actionTouch) { dropAction() }
      let before = down.count
      down.removeAll(where: touches.contains)
      if navigating && down.count < before {
        if down.isEmpty { endNavigation(.zero) } else { trackFingers() }
      }
    }
  }

  private func began(_ touch: UITouch, _ event: UIEvent?) {
    if action == nil && down.isEmpty {
      motion.stop()
      travelled = 0
      downTime = touch.timestamp
      fingers = 0
    }
    if isPen(touch) {
      if !penSeen && touch.type == .pencil { penSeen = true; onStylus() }
      lastPenTime = touch.timestamp
      // The pen always wins: drop whatever a resting hand had started.
      dropAction()
      if navigating {
        down = []
        navigating = false
        layout.clamp(layout.current)
        cameraMoved()
      }
      if canDraw { return startAction(touch, event) }
      return startNavigation(touch)
    }
    if let action {
      // Keep drawing if this is a palm; switch to pan and zoom if a second finger joins right away.
      guard let first = actionTouch, !isPen(first), action.isTentative(age: touch.timestamp - actionStarted) else { return }
      dropAction()
      startNavigation(first)
      return startNavigation(touch)
    }
    if touch.timestamp - lastPenTime < InkEditorView.palmSeconds || touch.majorRadius > InkEditorView.palmRadius { return }
    if !navigating && ((canDraw && fingerDraws) || grabsSelection(touch)) { startAction(touch, event) } else { startNavigation(touch) }
  }

  /// Text and pictures are not ported yet, so with those tools every touch moves the page.
  private var canDraw: Bool { !["hand", "text", "picture"].contains(tool.type) }

  /// A selection can always be dragged with a finger.
  private func grabsSelection(_ touch: UITouch) -> Bool {
    guard let selection else { return false }
    let viewport = layout.viewport(selection.page)
    return selection.grabs(viewport.toPage(touch.location(in: self)), dp: 1 / viewport.scale)
  }

  private func startAction(_ touch: UITouch, _ event: UIEvent?) {
    guard let page = layout.page(at: touch.location(in: self)) else {
      clearSelection()
      return startNavigation(touch)
    }
    let viewport = layout.viewport(page), next: Action
    if let selection, selection.page == page, grabsSelection(touch) {
      next = MoveAction(self, viewport, selection)
    } else {
      clearSelection()
      switch tool.type {
      case "eraser": next = EraseAction(self, viewport, tool)
      case "lasso": next = LassoAction(self, viewport, tool)
      case "laser": next = LaserAction(self, viewport, tool)
      default: next = InkAction(self, viewport, tool, hasPressure: touch.type == .pencil)
      }
    }
    action = next
    actionTouch = touch
    actionStarted = touch.timestamp
    tiles[next.pageId]?.overlay.addSublayer(next.layer)
    feed(touch, event)
  }

  private func feed(_ touch: UITouch, _ event: UIEvent?) {
    guard let action else { return }
    // Fast pen samples arrive in batches; using all of them is what keeps curves round.
    let samples = event?.coalescedTouches(for: touch) ?? [touch]
    for sample in samples.isEmpty ? [touch] : samples {
      action.move(action.viewport.toPage(sample.preciseLocation(in: self)), pressure: pressure(sample), time: sample.timestamp * 1000)
    }
    if isPen(touch) { lastPenTime = touch.timestamp }
    let predicted = event?.predictedTouches(for: touch)?.last?.preciseLocation(in: self)
    action.refresh(predicted: predicted.map(action.viewport.toPage))
  }

  /// 0 to 1, with an everyday touch near the middle. Apple counts that as a force of 1 out of about 4.
  private func pressure(_ touch: UITouch) -> Float {
    touch.maximumPossibleForce > 0 ? Float(sqrt(touch.force / touch.maximumPossibleForce)) : 0.5
  }

  private func ended(_ touch: UITouch, _ event: UIEvent?) {
    if touch == actionTouch {
      feed(touch, event)
      return finishAction()
    }
    guard navigating, let index = down.firstIndex(of: touch) else { return }
    down.remove(at: index)
    if !down.isEmpty { return trackFingers() }
    if travelled < InkEditorView.slop && touch.timestamp - downTime < 0.26 {
      endNavigation(.zero)
      return tapped(touch)
    }
    endNavigation(velocity.velocity(at: touch.timestamp))
  }

  /// Ends the gesture and keeps its result.
  private func finishAction() {
    guard let action else { return }
    self.action = nil
    actionTouch = nil
    action.layer.removeFromSuperlayer()
    action.end()
  }

  private func dropAction() {
    guard let action else { return }
    self.action = nil
    actionTouch = nil
    action.layer.removeFromSuperlayer()
    action.cancel()
  }

  func fade(_ laser: CALayer, on page: Int) {
    tiles[layout.pages[page].id]?.overlay.addSublayer(laser)
    CATransaction.begin()
    CATransaction.setCompletionBlock { laser.removeFromSuperlayer() }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1
    fade.toValue = 0
    fade.duration = 0.7
    laser.opacity = 0
    laser.add(fade, forKey: "fade")
    CATransaction.commit()
  }

  private func tapped(_ touch: UITouch) {
    switch fingers {
    case 1:
      if selection != nil { return clearSelection() }
      let double = touch.timestamp - lastTapTime < 0.3
      lastTapTime = double ? 0 : touch.timestamp
      if double { animate(zoom: layout.zoom > 1.05 ? 1 : 2.2, around: touch.location(in: self)) } else if tool.type == "hand" { onTap() }
    case 2: undo()
    case 3: redo()
    default: break
    }
  }

  private func startNavigation(_ touch: UITouch) {
    down.append(touch)
    fingers = max(fingers, down.count)
    if !navigating {
      navigating = true
      anchorPage = layout.current
      velocity = VelocityTracker()
      if selection != nil { onSelectionChange(["active": false]) }
    }
    trackFingers()
  }

  /// Remembers where the fingers are, so the next move is measured from here.
  private func trackFingers() {
    let points = down.map { $0.location(in: self) }, n = CGFloat(points.count)
    if points.isEmpty { return }
    focus = CGPoint(x: points.reduce(0) { $0 + $1.x } / n, y: points.reduce(0) { $0 + $1.y } / n)
    span = points.count > 1 ? points.reduce(0) { $0 + hypot($1.x - focus.x, $1.y - focus.y) } / n : 0
  }

  private func navigate() {
    let old = focus, oldSpan = span
    trackFingers()
    let dx = focus.x - old.x, dy = focus.y - old.y
    velocity.add(CGPoint(x: dx, y: dy), at: down.map(\.timestamp).max() ?? 0)
    travelled += hypot(dx, dy) + abs(span - oldSpan)
    // Hold still until it is clearly not a tap, so two-finger undo does not nudge the page.
    if travelled < InkEditorView.slop || layout.pages.isEmpty { return }
    if down.count > 1 && oldSpan > 20 && span > 0 {
      var next = layout.zoom * span / oldSpan
      if next < layout.minZoom || next > InkEditorView.maxZoom { next = layout.zoom * (1 + (span / oldSpan - 1) * 0.3) }
      layout.zoomAround(focus, min(max(next, layout.minZoom * 0.7), InkEditorView.maxZoom * 1.2))
    }
    let last = layout.pages.count - 1, page = layout.vertical ? 0 : min(max(anchorPage, 0), last)
    let low = layout.vertical || page == 0 ? layout.minX(page) : -.infinity
    let high = layout.vertical || page == last ? layout.maxX(page) : .infinity
    let maxY = layout.maxY(page)
    layout.x -= (layout.x < low && dx > 0) || (layout.x > high && dx < 0) ? dx * 0.4 : dx
    layout.y -= (layout.y < 0 && dy > 0) || (layout.y > maxY && dy < 0) ? dy * 0.4 : dy
    // Sideways wobble while scrolling a page that already fits is just noise.
    if layout.vertical && layout.zoom <= 1.001 && down.count == 1 { layout.x = 0 }
    if !layout.vertical && maxY == 0 { layout.y = 0 }
    cameraMoved()
  }

  private func endNavigation(_ velocity: CGPoint) {
    let pulled = pull >= 1
    navigating = false
    drawPull()
    if pulled { onPullPastEnd() }
    settle(velocity)
  }

  // MARK: - Pull past the end

  private let pullBadge: CAShapeLayer = {
    let badge = CAShapeLayer(), plus = CAShapeLayer(), lines = CGMutablePath()
    badge.path = CGPath(ellipseIn: CGRect(x: -22, y: -22, width: 44, height: 44), transform: nil)
    lines.addLines(between: [CGPoint(x: -9, y: 0), CGPoint(x: 9, y: 0)])
    lines.addLines(between: [CGPoint(x: 0, y: -9), CGPoint(x: 0, y: 9)])
    plus.path = lines
    plus.strokeColor = CGColor(gray: 1, alpha: 1)
    plus.lineWidth = 2.5
    plus.lineCap = .round
    badge.addSublayer(plus)
    badge.isHidden = true
    return badge
  }()

  /// How far the user has pulled beyond the last page, 0 to 1. At 1 letting go adds a page.
  private var pull: CGFloat {
    if !navigating || layout.pages.isEmpty || tool.type == "hand" { return 0 }
    let last = layout.pages.count - 1
    let over = layout.vertical ? layout.y - layout.maxY(last) : layout.x - layout.maxX(last)
    return min(max(over / InkEditorView.pullDistance, 0), 1)
  }

  private func drawPull() {
    let pull = pull
    pullBadge.isHidden = pull <= 0.05
    if pullBadge.isHidden { return }
    let end = layout.frame(layout.pages.count - 1)
    pullBadge.position = layout.vertical
      ? CGPoint(x: bounds.midX, y: min(bounds.maxY - 34, end.maxY + 34))
      : CGPoint(x: min(bounds.maxX - 34, end.maxX + 34), y: bounds.midY)
    pullBadge.fillColor = accent
    pullBadge.opacity = Float(pull >= 1 ? 1 : 0.35 + 0.3 * pull)
    pullBadge.setAffineTransform(CGAffineTransform(scaleX: 0.6 + 0.4 * pull, y: 0.6 + 0.4 * pull))
  }
}
