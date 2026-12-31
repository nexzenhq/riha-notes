package expo.modules.rihaink

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.RectF
import android.os.Handler
import android.os.Looper
import java.util.IdentityHashMap
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.ceil

/**
 * Pixels for one [region] of a page: optional PDF or picture background plus a transparent bitmap
 * for everything on top. A page bitmap takes about 25 MB, so [ink] only exists once there is some.
 */
class Layer(val spec: PageSpec, val region: RectF, val scale: Float, val background: Bitmap?, var ink: Bitmap?, var items: List<Item>) {
  /** Newest items, not in [ink] yet. Draw them on top. */
  var loose: List<Item> = emptyList()
}

/**
 * Keeps ready-made pixels for pages so scrolling and zooming only move bitmaps around.
 * Full renders happen on a background thread; edits patch the existing pixels in place.
 * Changed pixels must be sent to the GPU again, a whole page at a time, so fresh strokes stay
 * loose until the pen rests. Otherwise every lift would cost the next stroke a frame or two.
 * All public methods run on the UI thread.
 */
class Layers(private val currentItems: (String) -> List<Item>, private val isBusy: () -> Boolean, private val onReady: () -> Unit) {
  /** Whole page at screen width, always available. */
  val base = HashMap<String, Layer>()
  /** The visible part at the exact zoom, so ink is sharp when zoomed in. */
  val detail = HashMap<String, Layer>()
  var zoomWindow: Layer? = null

  private enum class Slot { BASE, DETAIL, ZOOM }
  private val pending = HashMap<Pair<Slot, String>, Any>()
  private val main = Handler(Looper.getMainLooper())
  private val worker = Executors.newFixedThreadPool(2)
  private val renderer = PageRenderer()

  private val settle = object : Runnable {
    override fun run() {
      if (isBusy()) { main.postDelayed(this, REST_MS); return }
      for (layer in base.values + detail.values + listOfNotNull(zoomWindow)) {
        if (layer.loose.isNotEmpty()) patch(layer, layer.items + layer.loose, merge = true)
      }
      onReady()
    }
  }

  fun requestBase(spec: PageSpec, scale: Float) {
    val have = base[spec.id]
    if (have != null && have.spec == spec && abs(have.scale - scale) < 0.001f) return
    request(Slot.BASE, spec, RectF(0f, 0f, spec.width, spec.height), scale)
  }

  fun requestDetail(spec: PageSpec, region: RectF, scale: Float) = request(Slot.DETAIL, spec, region, scale)
  fun requestZoom(spec: PageSpec, region: RectF, scale: Float) = request(Slot.ZOOM, spec, region, scale)

  private fun request(slot: Slot, spec: PageSpec, region: RectF, scale: Float) {
    val key = slot to if (slot == Slot.ZOOM) "" else spec.id
    val wanted = listOf(spec, spec.paper, spec.color, region, scale)
    if (pending[key] == wanted) return
    pending[key] = wanted
    val items = currentItems(spec.id)
    worker.execute {
      val layer = runCatching { render(spec, region, scale, items) }
      main.post {
        // A newer request replaced this one while it was rendering.
        if (pending[key] !== wanted) return@post
        pending.remove(key)
        val ready = layer.getOrNull() ?: return@post
        patch(ready, currentItems(spec.id))
        when (slot) {
          Slot.BASE -> base[spec.id] = ready
          Slot.DETAIL -> detail[spec.id] = ready
          Slot.ZOOM -> zoomWindow = ready
        }
        onReady()
      }
    }
  }

  private fun render(spec: PageSpec, region: RectF, scale: Float, items: List<Item>): Layer {
    val w = ceil(region.width() * scale).toInt().coerceAtLeast(1)
    val h = ceil(region.height() * scale).toInt().coerceAtLeast(1)
    val background = if (spec.file == null) null else Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { b ->
      if (spec.filePage >= 0) {
        b.eraseColor(Color.WHITE)
        Pdfs.render(spec, region, b)
      } else Pictures.get(spec.file)?.let {
        val c = Canvas(b)
        c.scale(scale, scale); c.translate(-region.left, -region.top)
        c.drawBitmap(it, null, RectF(0f, 0f, spec.width, spec.height), Paint(Paint.FILTER_BITMAP_FLAG))
      }
    }?.let { drawn ->
      // It never changes, so it can live on the GPU alone instead of in both memories.
      drawn.copy(Bitmap.Config.HARDWARE, false)?.also { drawn.recycle() } ?: drawn
    }
    val ink = if (items.isEmpty()) null else emptyInk(region, scale).also { PageRenderer().drawItems(canvas(it, region, scale), items, region) }
    return Layer(spec, region, scale, background, ink, items)
  }

  private fun emptyInk(region: RectF, scale: Float) = Bitmap.createBitmap(
    ceil(region.width() * scale).toInt().coerceAtLeast(1), ceil(region.height() * scale).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888,
  )

  private fun canvas(bitmap: Bitmap, region: RectF, scale: Float) = Canvas(bitmap).apply {
    scale(scale, scale)
    translate(-region.left, -region.top)
  }

  /** Call after a page's items changed. */
  fun update(pageId: String) {
    val items = currentItems(pageId)
    base[pageId]?.let { patch(it, items) }
    detail[pageId]?.let { patch(it, items) }
    zoomWindow?.takeIf { it.spec.id == pageId }?.let { patch(it, items) }
  }

  private fun patch(layer: Layer, items: List<Item>, merge: Boolean = false) {
    val old = layer.items
    layer.loose = emptyList()
    if (old === items) return
    val appended = items.size >= old.size && old.indices.all { old[it] === items[it] }
    if (appended && items.drop(old.size).all { PageRenderer.rank(it) == 2 }) {
      val fresh = items.subList(old.size, items.size).toList()
      if (!merge && fresh.sumOf { if (it is Stroke) it.paths.size else 1 } <= MAX_LOOSE) {
        layer.loose = fresh
        main.removeCallbacks(settle)
        main.postDelayed(settle, REST_MS)
        return
      }
      layer.items = items
      if (fresh.isEmpty()) return
      val c = inkCanvas(layer)
      for (item in fresh) renderer.draw(c, item)
      return
    }
    layer.items = items
    if (items.isEmpty()) { layer.ink = null; return }
    val c = inkCanvas(layer)

    val before = IdentityHashMap<Item, Boolean>(old.size)
    old.forEach { before[it] = true }
    val dirty = RectF()
    fun mark(item: Item) { if (dirty.isEmpty) dirty.set(item.bounds) else dirty.union(item.bounds) }
    for (item in items) if (before.remove(item) == null) mark(item)
    before.keys.forEach(::mark)
    if (dirty.isEmpty) return
    // Whole pixels, or the clip edge would leave faint seams.
    val s = layer.scale; val r = layer.region
    dirty.set(
      kotlin.math.floor((dirty.left - r.left) * s - 1) / s + r.left, kotlin.math.floor((dirty.top - r.top) * s - 1) / s + r.top,
      ceil((dirty.right - r.left) * s + 1) / s + r.left, ceil((dirty.bottom - r.top) * s + 1) / s + r.top,
    )
    c.clipRect(dirty)
    c.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
    renderer.drawItems(c, items, dirty)
  }

  private fun inkCanvas(layer: Layer) =
    canvas(layer.ink ?: emptyInk(layer.region, layer.scale).also { layer.ink = it }, layer.region, layer.scale)

  /** Pages in [near] keep their whole-page pixels, only those [shown] also their sharp ones. */
  fun keepOnly(near: Set<String>, shown: Set<String>) {
    base.keys.retainAll(near)
    detail.keys.retainAll(shown)
    pending.keys.removeAll { (slot, id) -> slot == Slot.DETAIL && id !in shown || slot == Slot.BASE && id !in near }
  }

  fun release() {
    main.removeCallbacks(settle)
    pending.clear(); base.clear(); detail.clear(); zoomWindow = null
    worker.shutdown()
  }

  private companion object {
    const val REST_MS = 700L
    /** Paths, which all have to be drawn again every frame. */
    const val MAX_LOOSE = 40
  }
}
