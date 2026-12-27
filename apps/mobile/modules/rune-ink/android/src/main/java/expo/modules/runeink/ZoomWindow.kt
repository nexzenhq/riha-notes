package expo.modules.runeink

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import kotlin.math.min

/**
 * The magnified writing strip at the bottom of the screen. [box] is the part of the page it
 * shows. Writing past the shaded right edge slides the box along, then down to the next line.
 */
class ZoomWindow {
  var page = 0
  val box = RectF()
  val panel = RectF()

  val scale get() = panel.width() / box.width()
  val viewport get() = Viewport(page, scale, panel.left - box.left * scale, panel.top - box.top * scale)

  fun place(spec: PageSpec, index: Int, centerY: Float, viewWidth: Float, viewHeight: Float, density: Float) {
    page = index
    layout(viewWidth, viewHeight, density)
    val w = spec.width * 0.36f
    val h = w * panel.height() / panel.width()
    val top = (centerY - h / 2).coerceIn(0f, spec.height - h)
    box.set(spec.width * 0.06f, top, spec.width * 0.06f + w, top + h)
  }

  fun layout(viewWidth: Float, viewHeight: Float, density: Float) {
    val h = min(viewHeight * 0.4f, 280 * density)
    panel.set(0f, viewHeight - h, viewWidth, viewHeight)
    if (!box.isEmpty) box.bottom = box.top + box.width() * h / viewWidth
  }

  /** Writing that ends right of this line moves the box on. */
  val advanceX get() = box.left + box.width() * ADVANCE

  fun move(spec: PageSpec, dx: Float, dy: Float) {
    box.offset(dx, dy)
    keepInside(spec)
  }

  fun resize(spec: PageSpec, width: Float) {
    val w = width.coerceIn(spec.width * 0.12f, spec.width * 0.9f)
    val ratio = panel.height() / panel.width()
    box.right = box.left + w; box.bottom = box.top + w * ratio
    keepInside(spec)
  }

  fun forward(spec: PageSpec) {
    if (box.right >= spec.width - 1f) newLine(spec) else move(spec, box.width() * STEP, 0f)
  }

  fun back(spec: PageSpec) = move(spec, -box.width() * STEP, 0f)

  fun newLine(spec: PageSpec) {
    box.offsetTo(spec.width * 0.06f, box.top + lineStep(spec))
    keepInside(spec)
  }

  /** One ruled line on lined paper, otherwise most of the box height. */
  private fun lineStep(spec: PageSpec): Float {
    val rule = when (spec.paper) {
      "ruled", "ruled-margin", "cornell", "two-column" -> 7 * PT_PER_MM
      "ruled-wide", "checklist" -> 9 * PT_PER_MM
      else -> return box.height() * 0.7f
    }
    return rule * maxOf(1, Math.round(box.height() * 0.6f / rule))
  }

  private fun keepInside(spec: PageSpec) {
    val x = box.left.coerceIn(0f, (spec.width - box.width()).coerceAtLeast(0f))
    val y = box.top.coerceIn(0f, (spec.height - box.height()).coerceAtLeast(0f))
    box.offsetTo(x, y)
  }

  /** The movable frame on the page. Canvas is in page points. */
  fun drawBox(c: Canvas, dp: Float, accent: Int) {
    val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accent; alpha = 26 }
    c.drawRect(box, p)
    p.alpha = 255; p.style = Paint.Style.STROKE; p.strokeWidth = 1.5f * dp
    c.drawRect(box, p)
    p.style = Paint.Style.FILL
    c.drawCircle(box.right, box.bottom, 7 * dp, p)
  }

  companion object {
    private const val ADVANCE = 0.72f
    private const val STEP = 0.6f
  }
}
