package expo.modules.rihaink

import kotlin.math.max
import kotlin.math.min

/** Maps screen pixels to one page and back. Fixed for the length of a gesture. */
class Viewport(val page: Int, val scale: Float, val left: Float, val top: Float) {
  fun x(screenX: Float) = (screenX - left) / scale
  fun y(screenY: Float) = (screenY - top) / scale
}

/**
 * Where every page sits and what part is on screen. At zoom 1 a page is as wide as the view.
 * Vertical mode is one long scroll; horizontal mode gives each page its own slot.
 */
class PageLayout {
  var pages: List<PageSpec> = emptyList()
    set(value) { field = value; measure() }
  var width = 0f
  var height = 0f
  var vertical = true
  var gap = 24f
  var zoom = 1f
  var x = 0f
  var y = 0f
  /** Space the keyboard covers, so text near the bottom can still scroll into view. */
  var bottomInset = 0f
  /** Space that toolbars floating over the view cover. Pages scroll under them but rest clear of them. */
  var barTop = 0f
    private set
  var barBottom = 0f
    private set

  /** Page heights at zoom 1, summed. `offsets[i]` is where page i starts. */
  private var offsets = FloatArray(1)

  fun resize(w: Float, h: Float) { width = w; height = h; measure() }

  /** A page resting at the top moves along with the bar above it. */
  fun setBars(top: Float, bottom: Float) {
    val atTop = y <= minY
    barTop = top; barBottom = bottom
    if (atTop) y = minY
  }

  private fun measure() {
    offsets = FloatArray(pages.size + 1)
    for (i in pages.indices) offsets[i + 1] = offsets[i] + pages[i].height * base(i)
  }

  fun base(i: Int) = width / pages[i].width
  fun scale(i: Int) = base(i) * zoom
  private fun pageHeight(i: Int) = pages[i].height * scale(i)
  private val pageWidth get() = width * zoom
  private val slot get() = max(pageWidth, width) + gap
  /** Height of the view that toolbars leave free. */
  private val freeHeight get() = height - barTop - barBottom
  private val contentHeight get() = offsets.last() * zoom + gap * max(0, pages.size - 1)

  /** Small enough to see one whole page, or half size when scrolling vertically. */
  val minZoom: Float get() {
    if (pages.isEmpty() || width == 0f) return 1f
    val whole = min(1f, freeHeight / (pages.indices.maxOf { pages[it].height * base(it) }))
    return if (vertical) min(whole, 0.5f) else whole
  }

  fun left(i: Int): Float = Math.round(
    if (vertical) max(0f, (width - pageWidth) / 2) - x
    else i * slot + max(0f, (width - pageWidth) / 2) - x,
  ).toFloat()

  fun top(i: Int): Float = Math.round(
    if (vertical) offsets[i] * zoom + gap * i + max(0f, (freeHeight - contentHeight) / 2) - y
    else max(0f, (freeHeight - pageHeight(i)) / 2) - y,
  ).toFloat()

  fun viewport(i: Int) = Viewport(i, scale(i), left(i), top(i))

  fun minX(page: Int) = if (vertical) 0f else page * slot
  fun maxX(page: Int) = minX(page) + max(0f, pageWidth - width)
  val minY get() = -barTop
  fun maxY(page: Int) = max(minY, (if (vertical) contentHeight else pageHeight(page)) - height + max(bottomInset, barBottom))

  fun clamp(page: Int) {
    x = x.coerceIn(minX(page), maxX(page))
    y = y.coerceIn(minY, maxY(page))
  }

  /** Scroll offset that puts the top of page [i] at the top of the view, or just below a floating toolbar. */
  fun pageY(i: Int) = if (vertical) (offsets[i] * zoom + gap * i - barTop).coerceIn(minY, maxY(i)) else minY

  val current: Int get() {
    if (pages.isEmpty()) return 0
    if (!vertical) return ((x + width / 2) / slot).toInt().coerceIn(0, pages.size - 1)
    return nearest(width / 2, height / 2)
  }

  fun isVisible(i: Int): Boolean =
    left(i) < width && left(i) + pageWidth > 0 && top(i) < height && top(i) + pageHeight(i) > 0

  fun visible(): List<Int> = pages.indices.filter(::isVisible)

  /** Page under a screen point, or null when the point is between or outside pages. */
  fun pageAt(sx: Float, sy: Float): Int? = visible().firstOrNull {
    sx >= left(it) && sx < left(it) + pageWidth && sy >= top(it) && sy < top(it) + pageHeight(it)
  }

  private fun nearest(sx: Float, sy: Float): Int = visible().minByOrNull {
    val dx = max(0f, max(left(it) - sx, sx - left(it) - pageWidth))
    val dy = max(0f, max(top(it) - sy, sy - top(it) - pageHeight(it)))
    dx + dy
  } ?: 0

  /** Puts a spot of page [i], in points, at the top left of the screen. */
  fun show(i: Int, px: Float, py: Float, zoom: Float) {
    this.zoom = max(zoom, minZoom)
    x = minX(i)
    y = pageY(i)
    x += left(i) + px * scale(i)
    y += top(i) + py * scale(i)
    clamp(i)
  }

  /** Zooms while keeping the paper under (fx, fy) in place. */
  fun zoomAround(fx: Float, fy: Float, next: Float) {
    if (pages.isEmpty()) return
    val page = nearest(fx, fy)
    val before = viewport(page)
    val px = before.x(fx); val py = before.y(fy)
    zoom = next
    x += left(page) + px * scale(page) - fx
    y += top(page) + py * scale(page) - fy
  }
}
