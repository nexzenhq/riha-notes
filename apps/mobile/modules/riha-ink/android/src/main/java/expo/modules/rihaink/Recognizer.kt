package expo.modules.rihaink

import android.graphics.RectF
import android.os.Handler
import android.os.Looper
import com.google.android.gms.tasks.Task
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognition
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognitionModel
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognitionModelIdentifier
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognizer
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognizerOptions
import com.google.mlkit.vision.digitalink.recognition.Ink
import com.google.mlkit.vision.digitalink.recognition.RecognitionContext
import com.google.mlkit.vision.digitalink.recognition.WritingArea
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.text.TextPosition
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.io.StringWriter
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.max
import kotlin.math.min

/** One line of text found on a page. [alternatives] are other readings of messy handwriting. */
class FoundText(val text: String, val alternatives: List<String>, val box: RectF, val source: String) {
  fun toMap() = mapOf(
    "text" to text, "alternatives" to alternatives, "source" to source,
    "x" to box.left, "y" to box.top, "width" to box.width(), "height" to box.height(),
  )
}

/** Reads handwriting, typed text, PDFs and pictures. Everything runs on the device. */
object Recognizer {
  private const val IDLE_MS = 15_000L

  private var language: String? = null
  private var client: DigitalInkRecognizer? = null
  private var printedText: TextRecognizer? = null

  /** One reading at a time, and the models are never unloaded in the middle of one. */
  private val busy = Mutex()
  private val main = Handler(Looper.getMainLooper())
  /** The loaded models take a lot of memory, so they go once nothing was read for a while. */
  private val unload = Runnable {
    if (!busy.tryLock()) return@Runnable
    client?.close(); client = null; language = null
    printedText?.close(); printedText = null
    busy.unlock()
  }

  private suspend fun <T> reading(block: suspend () -> T): T {
    main.removeCallbacks(unload)
    try { return busy.withLock { block() } } finally { main.postDelayed(unload, IDLE_MS) }
  }

  private fun model(tag: String): DigitalInkRecognitionModel {
    val id = DigitalInkRecognitionModelIdentifier.fromLanguageTag(tag) ?: throw IllegalArgumentException("No handwriting model for $tag")
    return DigitalInkRecognitionModel.builder(id).build()
  }

  suspend fun isReady(tag: String): Boolean = RemoteModelManager.getInstance().isModelDownloaded(model(tag)).await()

  /** Needs internet once per language, about 20 MB. */
  suspend fun download(tag: String) {
    RemoteModelManager.getInstance().download(model(tag), DownloadConditions.Builder().build()).await()
  }

  private fun recognizer(tag: String): DigitalInkRecognizer {
    if (language != tag) {
      client?.close()
      client = DigitalInkRecognition.getClient(DigitalInkRecognizerOptions.builder(model(tag)).build())
      language = tag
    }
    return client!!
  }

  /** Text boxes, PDF text and text in pictures. */
  suspend fun printed(spec: PageSpec): List<FoundText> = reading {
    val items = PageStore.load(spec.id)
    val found = ArrayList<FoundText>()
    items.filterIsInstance<TextBox>().mapTo(found) { FoundText(it.text, emptyList(), it.bounds, "typed") }
    val pdfText = if (spec.file != null && spec.filePage >= 0) runCatching { pdfText(spec) }.getOrDefault(emptyList()) else emptyList()
    found += pdfText
    val hasScan = spec.file != null && pdfText.isEmpty()
    if (hasScan || items.any { it is Picture }) found += pictureText(spec, items, includeBackground = hasScan)
    found
  }

  /** Loads the model for [tag] in place of the last one, so memory use does not grow with the number of languages. */
  suspend fun handwriting(items: List<Item>, tag: String): List<FoundText> = reading { handwritingLines(items, tag) }

  private suspend fun handwritingLines(items: List<Item>, tag: String): List<FoundText> =
    lines(items.filterIsInstance<Stroke>().filter { it.pen != Pen.HIGHLIGHTER && !it.shape && it.count > 0 }).mapNotNull { line ->
      val box = line.unionBounds()
      val ink = Ink.builder()
      var clock = 0L
      for (s in line) {
        val stroke = Ink.Stroke.builder()
        for (i in 0 until s.count) {
          stroke.addPoint(Ink.Point.create(s.pts[i * STRIDE], s.pts[i * STRIDE + 1], clock + s.pts[i * STRIDE + 3].toLong()))
        }
        clock += s.pts[(s.count - 1) * STRIDE + 3].toLong() + 120
        ink.addStroke(stroke.build())
      }
      val context = RecognitionContext.builder().setPreContext("").setWritingArea(WritingArea(box.width(), box.height())).build()
      val readings = runCatching { recognizer(tag).recognize(ink.build(), context).await() }.getOrNull()?.candidates?.map { it.text }.orEmpty()
      if (readings.isEmpty()) null
      else FoundText(readings[0], readings.drop(1).take(4), box, "handwriting")
    }

  /**
   * Groups strokes into written lines. The recognizer reads one line at a time and expects
   * strokes left to right, so words added later are sorted back into place.
   */
  fun lines(strokes: List<Stroke>): List<List<Stroke>> {
    if (strokes.isEmpty()) return emptyList()
    val heights = strokes.map { it.bounds.height() }.filter { it > 2f }.sorted()
    val size = (heights.getOrNull(heights.size / 2) ?: 10f).coerceIn(5f, 60f)

    class Line(first: Stroke) { val strokes = arrayListOf(first); val box = RectF(first.bounds); }
    val lines = ArrayList<Line>()
    fun fit(line: Line, b: RectF): Float? {
      val overlap = min(line.box.bottom, b.bottom) - max(line.box.top, b.top)
      val gapX = max(0f, max(b.left - line.box.right, line.box.left - b.right))
      if (gapX > size * 9) return null
      val near = overlap > min(b.height(), line.box.height()) * 0.45f
      // Dots, accents and commas float just above or below their line.
      val mark = b.height() < size * 0.5f && overlap > -size * 0.6f && gapX < size
      return if (near || mark) gapX - overlap else null
    }
    for (s in strokes) {
      val b = s.bounds
      val home = lines.mapNotNull { l -> fit(l, b)?.let { l to it } }.minByOrNull { it.second }?.first
      if (home == null) lines.add(Line(s)) else { home.strokes.add(s); home.box.union(b) }
    }
    // Parts of one line can start out apart, like the top line of Bangla words or an accent, until
    // later strokes show they belong together.
    for (part in lines.sortedBy { it.strokes.size }) {
      val home = lines.filter { it !== part }.mapNotNull { l -> fit(l, part.box)?.let { l to it } }.minByOrNull { it.second }?.first ?: continue
      home.strokes.addAll(part.strokes); home.box.union(part.box); lines.remove(part)
    }
    val order = java.util.IdentityHashMap<Stroke, Int>().apply { strokes.forEachIndexed { i, s -> put(s, i) } }
    return lines.sortedBy { it.box.top }.map { line ->
      val words = ArrayList<Line>()
      for (s in line.strokes.sortedBy { it.bounds.left }) {
        val last = words.lastOrNull()
        if (last != null && s.bounds.left - last.box.right < size * 0.35f) { last.strokes.add(s); last.box.union(s.bounds) } else words.add(Line(s))
      }
      words.flatMap { w -> w.strokes.sortedBy { order[it] } }
    }
  }

  /** The last PDF read. Indexing goes page by page, and reopening a big file each time is slow. */
  private var openPdf: Pair<String, PDDocument>? = null

  @Synchronized
  fun closePdf() { openPdf?.second?.close(); openPdf = null }

  /** Exact text from digital PDFs, with positions. Empty for scans. */
  @Synchronized
  private fun pdfText(spec: PageSpec): List<FoundText> {
    if (openPdf?.first != spec.file) {
      closePdf()
      openPdf = spec.file!! to PDDocument.load(PageStore.asset(spec.file), com.tom_roush.pdfbox.io.MemoryUsageSetting.setupTempFileOnly())
    }
    val doc = openPdf!!.second
    val out = ArrayList<FoundText>()
    val stripper = object : PDFTextStripper() {
      override fun writeString(text: String, positions: MutableList<TextPosition>) {
        if (text.isBlank() || positions.isEmpty()) return
        val box = RectF(
          positions.minOf { it.xDirAdj }, positions.minOf { it.yDirAdj - it.heightDir * 1.3f },
          positions.maxOf { it.xDirAdj + it.widthDirAdj }, positions.maxOf { it.yDirAdj } + 2f,
        )
        val sx = spec.width / positions[0].pageWidth; val sy = spec.height / positions[0].pageHeight
        out.add(FoundText(text.trim(), emptyList(), RectF(box.left * sx, box.top * sy, box.right * sx, box.bottom * sy), "document"))
      }
    }
    stripper.sortByPosition = true
    stripper.startPage = spec.filePage + 1
    stripper.endPage = spec.filePage + 1
    stripper.writeText(doc, StringWriter())
    return out
  }

  private suspend fun pictureText(spec: PageSpec, items: List<Item>, includeBackground: Boolean): List<FoundText> {
    val scale = 1600f / spec.width
    val bitmap = android.graphics.Bitmap.createBitmap(1600, (spec.height * scale).toInt().coerceIn(1, 4000), android.graphics.Bitmap.Config.ARGB_8888)
    bitmap.eraseColor(-1)
    val c = android.graphics.Canvas(bitmap)
    c.scale(scale, scale)
    val renderer = PageRenderer()
    if (includeBackground) renderer.drawBackground(c, spec, scale)
    renderer.drawItems(c, items.filterIsInstance<Picture>())
    val client = printedText ?: TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS).also { printedText = it }
    return client.process(InputImage.fromBitmap(bitmap, 0)).await().textBlocks.flatMap { it.lines }.mapNotNull { line ->
      line.boundingBox?.let { b ->
        FoundText(line.text, emptyList(), RectF(b.left / scale, b.top / scale, b.right / scale, b.bottom / scale), "picture")
      }
    }
  }
}

/** Bridges Play Services tasks to coroutines. */
suspend fun <T> Task<T>.await(): T = suspendCancellableCoroutine { c ->
  addOnCompleteListener { t ->
    val error = t.exception
    if (error != null) c.resumeWithException(error) else if (t.isCanceled) c.cancel() else c.resume(t.result)
  }
}
