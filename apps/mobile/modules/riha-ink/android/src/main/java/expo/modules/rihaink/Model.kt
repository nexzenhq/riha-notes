package expo.modules.rihaink

import android.graphics.Matrix
import android.graphics.RectF
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.max
import kotlin.math.min

/** Page coordinates are PDF points (1/72 inch), so ink, paper and exports share one unit. */
const val PT_PER_MM = 72f / 25.4f

/** Numbers per ink point: x, y, width, milliseconds since the stroke began. */
const val STRIDE = 4

/** Page files store the position in this list, so only ever add to the end. */
enum class Pen { FOUNTAIN, BALL, BRUSH, HIGHLIGHTER, PENCIL }

private val ids = AtomicLong(1)

/**
 * Everything on a page. Items are immutable: every edit makes new items and a new list,
 * which is what lets undo keep plain before/after lists and rendering run on other threads.
 */
sealed class Item {
  /** Runtime identity only, never saved. */
  val id: Long = ids.getAndIncrement()
  abstract val bounds: RectF
  abstract fun transformed(m: Matrix): Item
}

class Stroke(
  val pen: Pen,
  val color: Int,
  /** Packed as [STRIDE] floats per point. */
  val pts: FloatArray,
  /** Shapes keep hard corners and constant width; handwriting is curve-smoothed. */
  val shape: Boolean = false,
  /** Fill colour for closed shapes, 0 for none. */
  val fill: Int = 0,
  /** Chosen width of a pencil, 0 for other pens. Point widths are compared with it to tell how dark they are. */
  val nib: Float = 0f,
) : Item() {
  val count get() = pts.size / STRIDE

  override val bounds: RectF by lazy {
    val r = RectF(Float.MAX_VALUE, Float.MAX_VALUE, -Float.MAX_VALUE, -Float.MAX_VALUE)
    var w = 0f
    for (i in pts.indices step STRIDE) {
      r.left = min(r.left, pts[i]); r.right = max(r.right, pts[i])
      r.top = min(r.top, pts[i + 1]); r.bottom = max(r.bottom, pts[i + 1])
      w = max(w, pts[i + 2])
    }
    r.inset(-w / 2 - 0.5f, -w / 2 - 0.5f)
    r
  }

  /** See [StrokeGeometry.paths]. Built once per stroke; Path is safe to draw from several threads once built. */
  val paths by lazy { StrokeGeometry.paths(this) }

  val constantWidth get() = shape || pen == Pen.BALL || pen == Pen.HIGHLIGHTER

  override fun transformed(m: Matrix): Stroke {
    val scale = m.meanScale()
    val out = pts.copyOf()
    val xy = FloatArray(2)
    for (i in out.indices step STRIDE) {
      xy[0] = out[i]; xy[1] = out[i + 1]
      m.mapPoints(xy)
      out[i] = xy[0]; out[i + 1] = xy[1]
      out[i + 2] *= scale
    }
    return Stroke(pen, color, out, shape, fill, nib * scale)
  }

  fun recolored(c: Int): Stroke =
    Stroke(pen, if (pen == Pen.HIGHLIGHTER) (c and 0xFFFFFF) or (color and -0x1000000) else c, pts, shape,
      if (fill == 0) 0 else (c and 0xFFFFFF) or (fill and -0x1000000), nib)
}

/** A picture placed on the page. [matrix] maps the unit square onto the page. */
class Picture(val file: String, val aspect: Float, val matrix: Matrix) : Item() {
  override val bounds: RectF by lazy { RectF(0f, 0f, 1f, 1f).also { matrix.mapRect(it) } }
  override fun transformed(m: Matrix) = Picture(file, aspect, Matrix(matrix).apply { postConcat(m) })
}

data class TextStyle(
  val color: Int,
  val size: Float,
  val font: Int = 0,
  val bold: Boolean = false,
  val italic: Boolean = false,
  /** 0 start, 1 centre, 2 end. */
  val align: Int = 0,
  /** Box background colour, 0 for none. */
  val background: Int = 0,
)

/** Typed text. [matrix] places the box's local coordinates (origin top-left, [width] wide) on the page. */
class TextBox(val text: String, val style: TextStyle, val width: Float, val matrix: Matrix) : Item() {
  val layout by lazy { TextLayout.build(text, style, width) }
  override val bounds: RectF by lazy {
    RectF(0f, 0f, width, layout.height.toFloat()).also { it.inset(-TextLayout.PADDING, -TextLayout.PADDING); matrix.mapRect(it) }
  }
  override fun transformed(m: Matrix) = TextBox(text, style, width, Matrix(matrix).apply { postConcat(m) })
}

fun Matrix.meanScale(): Float = mapRadius(1f)

fun List<Item>.unionBounds(): RectF {
  val r = RectF()
  for (item in this) if (r.isEmpty) r.set(item.bounds) else r.union(item.bounds)
  return r
}
