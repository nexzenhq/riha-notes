package expo.modules.rihaink

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.hypot
import kotlin.math.max

/** One pointer gesture made with the active tool. Coordinates are page points. */
abstract class Action(protected val editor: InkEditorView, val viewport: Viewport) {
  protected val spec: PageSpec get() = editor.layoutInfo.pages[viewport.page]
  /** One screen dp in page points. */
  protected val dp get() = editor.dp / viewport.scale

  abstract fun move(x: Float, y: Float, pressure: Float, time: Long)
  open fun end() = Unit
  open fun cancel() = Unit
  /** Draws in page points, clipped to the page. */
  open fun draw(c: Canvas) = Unit
}

/** Pen, highlighter and shape tool. */
class InkAction(editor: InkEditorView, viewport: Viewport, private val tool: ToolSpec, hasPressure: Boolean) : Action(editor, viewport) {
  private val pen = tool.penSpec
  private val builder = StrokeBuilder(pen, hasPressure)
  private val renderer = PageRenderer()
  private val livePath = InkPath(hasCore = false)
  /** Finished passes of a pencil, and the point where the next one begins. */
  private val passes = ArrayList<InkPath>()
  private var passStart = 0
  /** See [Stroke.nib]. */
  private val nib = if (pen.pen == Pen.PENCIL) pen.width else 0f
  private val isShapeTool = tool.type == "shape"
  private val straight = pen.pen == Pen.HIGHLIGHTER && tool.straight
  private var snapped: Shape? = null
  private var holdX = 0f
  private var holdY = 0f
  private var startX = 0f
  private var startY = 0f
  private var endX = 0f
  private var endY = 0f

  private val onHold = Runnable {
    val shape = recognize()
    // Letters are small bends and loops too, so those are only tidied when long.
    val length = StrokeBuilder.length(builder.points(false), builder.size)
    if (shape != null && shape.kind != Shape.Kind.CURVE && ((shape.kind != Shape.Kind.ARC && shape.kind != Shape.Kind.FREEFORM) || length > 90 * dp && !isColouringIn())) {
      snapped = shape
      editor.tick()
      editor.invalidate()
    }
  }

  private fun isColouringIn() =
    nib > 0f && StrokeGeometry.turnarounds(builder.points(false), builder.size, nib).size >= OUTLINE_PASSES

  private fun recognize(): Shape? {
    val shape = ShapeRecognizer.recognize(builder.rawPoints())
    if (shape?.kind != Shape.Kind.LINE) return shape
    nearbyEnd(startX, startY)?.let { startX = it.first; startY = it.second }
    return line(endX, endY)
  }

  private fun line(x: Float, y: Float) = ShapeRecognizer.line(startX, startY, x, y, nearbyEnd(x, y))

  /** The closest stroke end within reach. Drawn shapes can be joined anywhere along their outline. */
  private fun nearbyEnd(x: Float, y: Float): Pair<Float, Float>? {
    if (!tool.snapEnds) return null
    var reach = 12 * dp
    var best: Pair<Float, Float>? = null
    for (item in PageStore.load(spec.id)) {
      if (item !is Stroke || item.pen == Pen.HIGHLIGHTER) continue
      val b = item.bounds
      if (x < b.left - reach || x > b.right + reach || y < b.top - reach || y > b.bottom + reach) continue
      for (i in 0 until item.count step if (item.shape) 1 else max(1, item.count - 1)) {
        val px = item.pts[i * STRIDE]; val py = item.pts[i * STRIDE + 1]
        val d = hypot(px - x, py - y)
        if (d < reach) { reach = d; best = px to py }
      }
    }
    return best
  }

  override fun move(x: Float, y: Float, pressure: Float, time: Long) {
    if (builder.size == 0) { startX = x; startY = y; restartHold(x, y) }
    endX = x; endY = y
    val shape = snapped
    if (shape != null) {
      // After a line snaps, its end keeps following the pen.
      if (shape.kind == Shape.Kind.LINE) snapped = line(x, y)
      return
    }
    builder.add(x, y, pressure, time, 0.35f / viewport.scale)
    if (hypot(x - holdX, y - holdY) > 5 * dp) restartHold(x, y)
  }

  private fun restartHold(x: Float, y: Float) {
    holdX = x; holdY = y
    editor.removeCallbacks(onHold)
    if (tool.holdForShape && !isShapeTool && !straight) editor.postDelayed(onHold, HOLD_MS)
  }

  private fun shapeStroke(shape: Shape): Stroke {
    val n = shape.points.size / 2
    val pts = FloatArray(n * STRIDE) {
      when (it % STRIDE) { 0 -> shape.points[it / STRIDE * 2]; 1 -> shape.points[it / STRIDE * 2 + 1]; 2 -> pen.width; else -> 0f }
    }
    val fill = if (isShapeTool && tool.fillShapes && shape.closed) Color.argb(64, Color.red(pen.color), Color.green(pen.color), Color.blue(pen.color)) else 0
    val kind = if (pen.pen == Pen.HIGHLIGHTER || pen.pen == Pen.PENCIL) pen.pen else Pen.BALL
    return Stroke(kind, pen.color, pts, shape = true, fill = fill, nib = nib)
  }

  override fun end() {
    editor.removeCallbacks(onHold)
    if (builder.size == 0) return
    val shape = snapped ?: when {
      isShapeTool -> recognize()
      straight && hypot(endX - startX, endY - startY) > 2f -> ShapeRecognizer.line(startX, startY, endX, endY)
      else -> null
    }
    val stroke = if (shape != null) shapeStroke(shape) else Stroke(pen.pen, pen.color, builder.points(finished = true), nib = nib)
    editor.edit(spec.id, PageStore.load(spec.id) + stroke)
    editor.strokeAdded(viewport, stroke)
  }

  override fun cancel() { editor.removeCallbacks(onHold) }

  /** Short, quick marks so far. If a second finger lands now, the user meant to pan or pinch. */
  fun isTentative(ageMs: Long) = ageMs < 180 && StrokeBuilder.length(builder.points(false), builder.size) < 24 * dp

  override fun draw(c: Canvas) {
    if (builder.size == 0) return
    val shape = snapped ?: if (straight) ShapeRecognizer.line(startX, startY, endX, endY).takeIf { it.points.size >= 4 } else null
    if (shape != null) {
      renderer.draw(c, shapeStroke(shape))
      return
    }
    val tip = editor.predictedTip(viewport, builder.lastX, builder.lastY)
    val pts = builder.points(false, tip?.first, tip?.second)
    val n = pts.size / STRIDE
    val constant = pen.pen == Pen.BALL || pen.pen == Pen.HIGHLIGHTER
    val paths = if (nib > 0f) pencil(pts, n) else listOf(livePath.also { StrokeGeometry.path(pts, n, constant, false, it) })
    renderer.drawInk(c, pen.pen, paths, pen.color, constant, pen.width)
  }

  /** All passes so far. Those that cannot change any more are only worked out once. */
  private fun pencil(pts: FloatArray, n: Int): List<InkPath> {
    // Only turns that settled points are enough to see are final.
    val done = StrokeGeometry.turnarounds(pts, builder.settled(pts), nib, passStart).size
    val ends = listOf(passStart) + StrokeGeometry.turnarounds(pts, n, nib, passStart) + (n - 1)
    val open = ArrayList<InkPath>()
    ends.zipWithNext().forEachIndexed { i, (from, to) ->
      val pass = StrokeGeometry.pass(pts, n, nib, from, to)
      if (i < done) { passes.add(pass); passStart = to } else open.add(pass)
    }
    return passes + open
  }

  private companion object {
    const val HOLD_MS = 480L
    /** With more passes than this it is colouring in, not the outline of something. */
    const val OUTLINE_PASSES = 8
  }
}

class EraseAction(editor: InkEditorView, viewport: Viewport, private val tool: ToolSpec) : Action(editor, viewport) {
  private val before = PageStore.load(spec.id)
  private val radius = tool.eraserSize / 2 * dp
  private var x = Float.NaN
  private var y = 0f

  override fun move(x: Float, y: Float, pressure: Float, time: Long) {
    val fromX = if (this.x.isNaN()) x else this.x
    val fromY = if (this.x.isNaN()) y else this.y
    this.x = x; this.y = y
    // Fast swipes skip far between samples; fill in so nothing is missed.
    val steps = max(1, ceil(hypot(x - fromX, y - fromY) / (radius * 0.6f)).toInt())
    var items = PageStore.load(spec.id)
    for (i in 1..steps) {
      val t = i.toFloat() / steps
      items = eraseAt(items, fromX + (x - fromX) * t, fromY + (y - fromY) * t)
    }
    editor.replace(spec.id, items)
  }

  private fun eraseAt(items: List<Item>, cx: Float, cy: Float): List<Item> {
    var out: ArrayList<Item>? = null
    for ((i, item) in items.withIndex()) {
      val left = erase(item, cx, cy)
      if (left == null) { out?.add(item); continue }
      if (out == null) out = ArrayList(items.subList(0, i))
      out.addAll(left)
    }
    return out ?: items
  }

  /** Null when the item is untouched, otherwise what remains of it. */
  private fun erase(item: Item, cx: Float, cy: Float): List<Item>? {
    if (item !is Stroke || (tool.highlighterOnly && item.pen != Pen.HIGHLIGHTER)) return null
    val b = item.bounds
    if (cx + radius < b.left || cx - radius > b.right || cy + radius < b.top || cy - radius > b.bottom) return null
    if (tool.eraser == "stroke") return if (Eraser.touches(item.pts, cx, cy, radius)) emptyList() else null
    val minFragment = if (tool.eraser == "precision") 0.4f else radius * 1.2f
    return Eraser.cut(item.pts, cx, cy, radius, minFragment)?.map { Stroke(item.pen, item.color, it, item.shape, nib = item.nib) }
  }

  override fun end() {
    val after = PageStore.load(spec.id)
    if (after !== before) editor.record(Edit(spec.id, before, after))
    editor.eraserFinished()
  }

  override fun cancel() = editor.replace(spec.id, before)

  override fun draw(c: Canvas) {
    if (x.isNaN()) return
    val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x33888888 }
    c.drawCircle(x, y, radius, p)
    p.style = Paint.Style.STROKE; p.strokeWidth = dp; p.color = 0x99666666.toInt()
    c.drawCircle(x, y, radius, p)
  }
}

class LassoAction(editor: InkEditorView, viewport: Viewport, private val tool: ToolSpec) : Action(editor, viewport) {
  private val xs = ArrayList<Float>()
  private val ys = ArrayList<Float>()
  private val path = Path()

  override fun move(x: Float, y: Float, pressure: Float, time: Long) {
    if (xs.isEmpty()) path.moveTo(x, y)
    else if (hypot(x - xs.last(), y - ys.last()) < dp) return
    else path.quadTo(xs.last(), ys.last(), (x + xs.last()) / 2, (y + ys.last()) / 2)
    xs.add(x); ys.add(y)
  }

  override fun end() {
    val box = RectF(xs.min(), ys.min(), xs.max(), ys.max())
    if (max(box.width(), box.height()) < 10 * dp) return editor.emptyTap(viewport, xs[0], ys[0])
    val picked = PageStore.load(spec.id).filter { isInside(it, box) }
    if (picked.isEmpty()) return
    path.close()
    editor.select(Selection(viewport.page, picked, Path(path), picked.unionBounds(), resizing = false))
  }

  private fun isInside(item: Item, box: RectF): Boolean {
    if (!RectF.intersects(box, item.bounds)) return false
    return when (item) {
      is Stroke -> tool.lassoInk && (0 until item.count).count { hit(item.pts[it * STRIDE], item.pts[it * STRIDE + 1]) } * 2 >= item.count
      is Picture -> tool.lassoPictures && hit(item.bounds.centerX(), item.bounds.centerY())
      is TextBox -> tool.lassoText && hit(item.bounds.centerX(), item.bounds.centerY())
    }
  }

  /** Even-odd test against the lasso outline. */
  private fun hit(px: Float, py: Float): Boolean {
    var inside = false
    var j = xs.size - 1
    for (i in xs.indices) {
      if ((ys[i] > py) != (ys[j] > py) && px < (xs[j] - xs[i]) * (py - ys[i]) / (ys[j] - ys[i]) + xs[i]) inside = !inside
      j = i
    }
    return inside
  }

  override fun draw(c: Canvas) {
    c.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply {
      style = Paint.Style.STROKE; strokeWidth = 1.5f * dp; color = editor.accent
      pathEffect = android.graphics.DashPathEffect(floatArrayOf(6 * dp, 5 * dp), 0f)
    })
  }
}

/** Drags, scales or rotates the current selection. */
class TransformAction(editor: InkEditorView, viewport: Viewport, private val selection: Selection, private val grab: Selection.Grab) :
  Action(editor, viewport) {
  private var startX = Float.NaN
  private var startY = 0f
  private var moved = false

  override fun move(x: Float, y: Float, pressure: Float, time: Long) {
    if (startX.isNaN()) { startX = x; startY = y; return }
    if (!moved) {
      if (hypot(x - startX, y - startY) < 4 * dp) return
      moved = true
      editor.transformStarted(selection)
    }
    val m = selection.live
    val (cx, cy) = selection.center()
    when (grab.handle) {
      Selection.Handle.MOVE -> m.setTranslate(x - startX, y - startY)
      Selection.Handle.ROTATE -> {
        val turn = Math.toDegrees((atan2(y - cy, x - cx) - atan2(startY - cy, startX - cx)).toDouble()).toFloat()
        // Settle on right angles, which is what people usually aim for.
        val f = selection.frame
        val tilt = Math.toDegrees(atan2(f[3] - f[1], f[2] - f[0]).toDouble()).toFloat()
        val total = tilt + turn
        val nearest = Math.round(total / 90f) * 90f
        m.setRotate(if (kotlin.math.abs(total - nearest) < 4f) nearest - tilt else turn, cx, cy)
      }
      Selection.Handle.SCALE -> {
        val o = (grab.corner + 2) % 4
        val ox = selection.frame[o * 2]; val oy = selection.frame[o * 2 + 1]
        val dx = selection.frame[grab.corner * 2] - ox; val dy = selection.frame[grab.corner * 2 + 1] - oy
        val s = (((x - ox) * dx + (y - oy) * dy) / (dx * dx + dy * dy).coerceAtLeast(0.01f)).coerceIn(0.08f, 20f)
        m.setScale(s, s, ox, oy)
      }
    }
  }

  override fun end() = if (moved) editor.transformFinished(selection) else editor.selectionTapped(selection)
  override fun cancel() { selection.live.reset(); if (moved) editor.transformFinished(selection) }
}

/** Pictures are picked with a tap; text boxes open for typing, or move when dragged. */
class TapAction(editor: InkEditorView, viewport: Viewport, private val tool: ToolSpec) : Action(editor, viewport) {
  private var startX = Float.NaN
  private var startY = 0f
  private var drag: TransformAction? = null

  private fun hit(x: Float, y: Float): Item? = PageStore.load(spec.id).lastOrNull {
    (if (tool.type == "text") it is TextBox else it is Picture) &&
      RectF(it.bounds).apply { inset(-8 * dp, -8 * dp) }.contains(x, y)
  }

  override fun move(x: Float, y: Float, pressure: Float, time: Long) {
    drag?.let { return it.move(x, y, pressure, time) }
    if (startX.isNaN()) { startX = x; startY = y; return }
    if (hypot(x - startX, y - startY) < 8 * dp) return
    val item = hit(startX, startY) ?: return
    val selection = Selection(viewport.page, listOf(item), null, item.bounds, resizing = item is Picture)
    editor.select(selection)
    drag = TransformAction(editor, viewport, selection, Selection.Grab(Selection.Handle.MOVE)).also {
      it.move(startX, startY, pressure, time); it.move(x, y, pressure, time)
    }
  }

  override fun end() {
    drag?.let {
      it.end()
      if (tool.type == "text") editor.clearSelection()
      return
    }
    val item = hit(startX, startY)
    when {
      tool.type == "text" -> editor.editText(viewport.page, item as TextBox?, startX, startY)
      item != null -> editor.select(Selection(viewport.page, listOf(item), null, item.bounds, resizing = true))
      else -> editor.emptyTap(viewport, startX, startY)
    }
  }

  override fun cancel() { drag?.cancel() }
}

/** A fading red dot or trail for pointing at things. Never saved. */
class LaserAction(editor: InkEditorView, viewport: Viewport, private val tool: ToolSpec) : Action(editor, viewport) {
  private val pts = ArrayList<Float>()
  private var endedAt = 0L
  val done get() = endedAt != 0L && android.os.SystemClock.uptimeMillis() - endedAt > FADE_MS

  override fun move(x: Float, y: Float, pressure: Float, time: Long) {
    if (!tool.laserTrail) pts.clear()
    pts.add(x); pts.add(y)
  }

  override fun end() { endedAt = android.os.SystemClock.uptimeMillis(); editor.fadeLaser(this) }

  override fun draw(c: Canvas) {
    if (pts.isEmpty()) return
    val left = if (endedAt == 0L) 1f else 1f - (android.os.SystemClock.uptimeMillis() - endedAt) / FADE_MS.toFloat()
    val alpha = (255 * left.coerceIn(0f, 1f)).toInt()
    val color = tool.color or -0x1000000
    val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND; this.color = color }
    val n = pts.size
    if (n > 2) {
      val path = Path().apply { moveTo(pts[0], pts[1]); for (i in 2 until n step 2) lineTo(pts[i], pts[i + 1]) }
      p.style = Paint.Style.STROKE
      p.alpha = alpha / 4; p.strokeWidth = 11 * dp; c.drawPath(path, p)
      p.alpha = alpha; p.strokeWidth = 4 * dp; c.drawPath(path, p)
      p.color = Color.WHITE; p.alpha = alpha; p.strokeWidth = 1.4f * dp; c.drawPath(path, p)
    }
    p.style = Paint.Style.FILL; p.color = color
    p.alpha = alpha / 4; c.drawCircle(pts[n - 2], pts[n - 1], 13 * dp, p)
    p.alpha = alpha; c.drawCircle(pts[n - 2], pts[n - 1], 6 * dp, p)
  }

  private companion object { const val FADE_MS = 700L }
}

/** Moves or resizes the zoom window's frame on the page. */
class ZoomBoxAction(editor: InkEditorView, viewport: Viewport, private val window: ZoomWindow, private val resizing: Boolean) :
  Action(editor, viewport) {
  private var x = Float.NaN
  private var y = 0f

  override fun move(x: Float, y: Float, pressure: Float, time: Long) {
    if (!this.x.isNaN()) {
      if (resizing) window.resize(spec, x - window.box.left) else window.move(spec, x - this.x, y - this.y)
    }
    this.x = x; this.y = y
    editor.zoomWindowMoved()
  }
}
