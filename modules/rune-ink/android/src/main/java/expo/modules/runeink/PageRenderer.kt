package expo.modules.runeink

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.util.LruCache
import expo.modules.kotlin.records.Field
import expo.modules.kotlin.records.Record
import kotlin.math.max

/** What JS knows about a page. Ink lives in [PageStore]. */
class PageSpec : Record {
  @Field val id: String = ""
  @Field val width: Float = 595f
  @Field val height: Float = 842f
  /** Template name, or `cover-<motif>`. */
  @Field val paper: String = "blank"
  /** Paper colour as an ARGB int. */
  @Field val color: Int = -1
  /** PDF or picture in the assets folder shown under the ink. */
  @Field val file: String? = null
  /** Page inside the PDF, or -1 when [file] is a picture. */
  @Field val filePage: Int = -1

  override fun equals(other: Any?) = other is PageSpec && other.id == id && other.width == width && other.height == height &&
    other.paper == paper && other.color == color && other.file == file && other.filePage == filePage
  override fun hashCode() = id.hashCode()
}

/** Pictures decoded for drawing, capped so a page full of photos cannot run out of memory. */
object Pictures {
  private const val MAX_SIDE = 2400
  private val cache = object : LruCache<String, Bitmap>(96 * 1024 * 1024) {
    override fun sizeOf(key: String, value: Bitmap) = value.byteCount
  }

  fun get(name: String): Bitmap? = cache.get(name) ?: decode(name)?.also { cache.put(name, it) }

  fun clear() = cache.evictAll()

  private fun decode(name: String): Bitmap? {
    val path = PageStore.asset(name).path
    val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(path, size)
    var sample = 1
    while (max(size.outWidth, size.outHeight) / (sample * 2) >= MAX_SIDE) sample *= 2
    return BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
  }
}

/** Android's PdfRenderer allows one open page at a time, so all access is serialized here. */
object Pdfs {
  private var openName: String? = null
  private var renderer: PdfRenderer? = null

  @Synchronized
  fun <T> use(name: String, block: (PdfRenderer) -> T): T {
    if (openName != name) {
      renderer?.close()
      renderer = null; openName = null
      renderer = PdfRenderer(ParcelFileDescriptor.open(PageStore.asset(name), ParcelFileDescriptor.MODE_READ_ONLY))
      openName = name
    }
    return block(renderer!!)
  }

  @Synchronized
  fun close() { renderer?.close(); renderer = null; openName = null }

  /** Draws [region] (page points) of a PDF page into [target], filling it. */
  fun render(spec: PageSpec, region: RectF, target: Bitmap) = use(spec.file!!) { pdf ->
    if (spec.filePage !in 0 until pdf.pageCount) return@use
    pdf.openPage(spec.filePage).use { page ->
      val m = Matrix()
      m.setScale(spec.width / page.width, spec.height / page.height)
      m.postTranslate(-region.left, -region.top)
      m.postScale(target.width / region.width(), target.height / region.height())
      page.render(target, null, m, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
    }
  }
}

/** Draws page contents. Canvas units are page points; callers set the transform first. */
class PageRenderer {
  private val ink = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG).apply {
    strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
  }
  private val image = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)

  /** Pictures and filled shapes sit at the bottom, highlighter above them, ink and text on top. */
  fun drawItems(c: Canvas, items: List<Item>, clip: RectF? = null) {
    for (rank in 0..2) for (item in items) {
      if (rank(item) == rank && (clip == null || RectF.intersects(clip, item.bounds))) draw(c, item)
    }
  }

  fun draw(c: Canvas, item: Item) {
    when (item) {
      is Stroke -> {
        if (item.fill != 0) {
          ink.style = Paint.Style.FILL; ink.color = item.fill
          c.drawPath(item.path, ink)
        }
        drawInk(c, item.path, item.color, item.constantWidth, if (item.count > 0) item.pts[2] else 0f)
      }
      is Picture -> Pictures.get(item.file)?.let { bitmap ->
        c.save(); c.concat(item.matrix)
        c.drawBitmap(bitmap, null, UNIT, image)
        c.restore()
      }
      is TextBox -> {
        c.save(); c.concat(item.matrix)
        if (item.style.background != 0) {
          ink.style = Paint.Style.FILL; ink.color = item.style.background
          val pad = TextLayout.PADDING
          c.drawRoundRect(-pad, -pad, item.width + pad, item.layout.height + pad, 4f, 4f, ink)
        }
        item.layout.draw(c)
        c.restore()
      }
    }
  }

  fun drawInk(c: Canvas, path: android.graphics.Path, color: Int, constantWidth: Boolean, width: Float) {
    if (color == 0) return
    ink.color = color
    if (constantWidth) { ink.style = Paint.Style.STROKE; ink.strokeWidth = width } else ink.style = Paint.Style.FILL
    c.drawPath(path, ink)
  }

  /** Paper, PDF or picture under the ink. */
  fun drawBackground(c: Canvas, spec: PageSpec, scale: Float) {
    Paper.draw(c, spec, scale)
    if (spec.file == null) return
    val full = RectF(0f, 0f, spec.width, spec.height)
    if (spec.filePage < 0) {
      Pictures.get(spec.file)?.let { c.drawBitmap(it, null, full, image) }
      return
    }
    val bitmap = Bitmap.createBitmap(
      (spec.width * scale).toInt().coerceIn(1, 3000), (spec.height * scale).toInt().coerceIn(1, 4000), Bitmap.Config.ARGB_8888,
    )
    Pdfs.render(spec, full, bitmap)
    c.drawBitmap(bitmap, null, full, image)
  }

  /** The whole page as a picture, [width] pixels wide. */
  fun snapshot(spec: PageSpec, width: Int, withInk: Boolean = true): Bitmap {
    val scale = width / spec.width
    val bitmap = Bitmap.createBitmap(width, (spec.height * scale).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
    val c = Canvas(bitmap)
    c.scale(scale, scale)
    drawBackground(c, spec, scale)
    if (withInk) drawItems(c, PageStore.load(spec.id))
    return bitmap
  }

  companion object {
    private val UNIT = RectF(0f, 0f, 1f, 1f)

    fun rank(item: Item) = when {
      item is Picture || (item is Stroke && item.fill != 0) -> 0
      item is Stroke && item.pen == Pen.HIGHLIGHTER -> 1
      else -> 2
    }
  }
}
