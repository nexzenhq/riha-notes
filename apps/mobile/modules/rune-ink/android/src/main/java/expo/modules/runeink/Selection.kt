package expo.modules.runeink

import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import kotlin.math.hypot

/**
 * Items picked with the lasso or by tapping a picture. [frame] is the (possibly rotated) box
 * as four corners clockwise from top-left, in page points.
 */
class Selection(val page: Int, var items: List<Item>, var outline: Path?, bounds: RectF, var resizing: Boolean) {
  var frame = floatArrayOf(
    bounds.left, bounds.top, bounds.right, bounds.top, bounds.right, bounds.bottom, bounds.left, bounds.bottom,
  )
  /** Set while dragging; committed into the items when the finger lifts. */
  val live = Matrix()

  enum class Handle { MOVE, SCALE, ROTATE }
  class Grab(val handle: Handle, val corner: Int = 0)

  fun liveFrame() = frame.copyOf().also(live::mapPoints)

  fun center(): Pair<Float, Float> = Pair((frame[0] + frame[4]) / 2, (frame[1] + frame[5]) / 2)

  /** Rotate handle position, [distance] points above the top edge. */
  private fun rotateHandle(f: FloatArray, distance: Float): Pair<Float, Float> {
    val dx = f[0] - f[6]; val dy = f[1] - f[7]
    val len = hypot(dx, dy).coerceAtLeast(0.01f)
    return Pair((f[0] + f[2]) / 2 + dx / len * distance, (f[1] + f[3]) / 2 + dy / len * distance)
  }

  /** [dp] is one screen dp in page points. */
  fun grab(x: Float, y: Float, dp: Float): Grab? {
    if (resizing) {
      val (rx, ry) = rotateHandle(frame, 30 * dp)
      if (hypot(rx - x, ry - y) < 22 * dp) return Grab(Handle.ROTATE)
      for (i in 0..3) if (hypot(frame[i * 2] - x, frame[i * 2 + 1] - y) < 22 * dp) return Grab(Handle.SCALE, i)
    }
    val inverse = Matrix().also { toUnit(it) }
    val p = floatArrayOf(x, y).also(inverse::mapPoints)
    val mx = 14 * dp / hypot(frame[2] - frame[0], frame[3] - frame[1]).coerceAtLeast(1f)
    val my = 14 * dp / hypot(frame[6] - frame[0], frame[7] - frame[1]).coerceAtLeast(1f)
    return if (p[0] > -mx && p[0] < 1 + mx && p[1] > -my && p[1] < 1 + my) Grab(Handle.MOVE) else null
  }

  private fun toUnit(out: Matrix) {
    out.setPolyToPoly(frame, 0, floatArrayOf(0f, 0f, 1f, 0f, 1f, 1f), 0, 3)
  }

  fun commitLive(): List<Item> {
    val m = Matrix(live)
    items = items.map { it.transformed(m) }
    outline?.transform(m)
    m.mapPoints(frame)
    live.reset()
    return items
  }

  /** Canvas is in page points. */
  fun draw(c: Canvas, dp: Float, accent: Int) {
    val f = liveFrame()
    val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accent; style = Paint.Style.STROKE; strokeWidth = 1.5f * dp }
    val shape = outline
    if (shape != null && !resizing) {
      val moved = Path(shape).apply { transform(live) }
      line.pathEffect = DashPathEffect(floatArrayOf(6 * dp, 5 * dp), 0f)
      c.drawPath(moved, Paint(line).apply { style = Paint.Style.FILL; pathEffect = null; alpha = 18 })
      c.drawPath(moved, line)
      return
    }
    c.drawPath(Path().apply { moveTo(f[0], f[1]); lineTo(f[2], f[3]); lineTo(f[4], f[5]); lineTo(f[6], f[7]); close() }, line)
    if (!resizing) return
    val (rx, ry) = rotateHandle(f, 30 * dp)
    c.drawLine((f[0] + f[2]) / 2, (f[1] + f[3]) / 2, rx, ry, line)
    val white = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = -1 }
    val solid = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accent }
    c.drawCircle(rx, ry, 7 * dp, solid)
    for (i in 0..3) {
      c.drawCircle(f[i * 2], f[i * 2 + 1], 7 * dp, white)
      c.drawCircle(f[i * 2], f[i * 2 + 1], 7 * dp, line)
    }
  }
}
