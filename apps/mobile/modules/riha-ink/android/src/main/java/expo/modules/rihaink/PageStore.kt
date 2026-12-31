package expo.modules.rihaink

import android.content.Context
import android.graphics.Matrix
import java.io.ByteArrayInputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Owns page contents: an in-memory copy of open pages and one small binary file per page.
 * A changed page is written within a second, however fast the strokes come. Writes go to a temp
 * file first and are then renamed, so a crash never leaves a half-written page.
 */
object PageStore {
  private const val MAGIC = 0x52554E45 // "RUNE", from the app's first name. Saved pages start with it, so it stays.
  /** Version 2 added the pencil. Pages without one are still written as 1, so older apps can open them. */
  private const val VERSION = 2
  private const val SAVE_DELAY_MS = 1000L

  private lateinit var root: File
  private val live = ConcurrentHashMap<String, List<Item>>()
  private val unsaved = ConcurrentHashMap<String, List<Item>>()
  private val scheduled = ConcurrentHashMap.newKeySet<String>()
  private val io = Executors.newSingleThreadScheduledExecutor()

  val pagesDir get() = File(root, "pages").apply { mkdirs() }
  /** Pictures and PDFs. Referenced by file name so backups stay portable. */
  val assetsDir get() = File(root, "assets").apply { mkdirs() }
  val elementsDir get() = File(root, "elements").apply { mkdirs() }
  val cacheDir get() = File(cacheRoot, "riha").apply { mkdirs() }
  private lateinit var cacheRoot: File

  fun init(context: Context) = init(File(context.filesDir, "riha"), context.cacheDir)

  fun init(files: File, cache: File) {
    root = files
    cacheRoot = cache
  }

  fun file(pageId: String) = File(pagesDir, "${safe(pageId)}.ink")

  /** Ids come from JS or a backup file; never let one point outside its folder. */
  fun safe(name: String): String {
    require(name.isNotEmpty() && name.none { it == '/' || it == '\\' } && name != "..") { "Bad file name" }
    return name
  }

  fun asset(name: String) = File(assetsDir, safe(name))

  fun load(pageId: String): List<Item> =
    live[pageId] ?: synchronized(this) { live.getOrPut(pageId) { read(file(pageId)) } }

  fun set(pageId: String, items: List<Item>, onSaved: (() -> Unit)? = null) {
    live[pageId] = items
    unsaved[pageId] = items
    if (!scheduled.add(pageId)) return
    io.schedule({
      // Cleared first: a stroke that lands during the write needs a write of its own.
      scheduled.remove(pageId)
      write(pageId)?.let { onSaved?.invoke() }
    }, SAVE_DELAY_MS, TimeUnit.MILLISECONDS)
  }

  /** Writes everything outstanding and waits for it. Call before the app may be killed. */
  fun flush() {
    io.submit { unsaved.keys.toList().forEach(::write) }.get(5, TimeUnit.SECONDS)
  }

  /** Forget pages nobody shows any more. Saved content is reloaded on demand. */
  fun trim(keep: Set<String>) {
    for (id in live.keys) if (id !in keep && !unsaved.containsKey(id)) live.remove(id)
  }

  /** Drops the pages of a document that was closed. */
  fun forget(ids: List<String>) {
    flush()
    for (id in ids) if (!unsaved.containsKey(id)) live.remove(id)
  }

  fun forgetAll() { live.clear() }

  fun copy(from: String, to: String) {
    flush()
    val source = file(from)
    if (source.exists()) source.copyTo(file(to), overwrite = true)
    live.remove(to)
  }

  fun delete(pageId: String) {
    unsaved.remove(pageId)
    live.remove(pageId)
    io.execute { file(pageId).delete() }
  }

  private fun write(pageId: String): Unit? {
    val items = unsaved[pageId] ?: return null
    write(file(pageId), items)
    // Keep the entry if a newer edit arrived meanwhile; its own save will follow.
    unsaved.remove(pageId, items)
    return Unit
  }

  fun write(target: File, items: List<Item>) {
    val temp = File(target.parentFile, "${target.name}.tmp")
    temp.outputStream().use { raw ->
      DataOutputStream(raw.buffered()).apply { encode(items, this); flush() }
      raw.fd.sync()
    }
    if (!temp.renameTo(target)) throw java.io.IOException("Could not save ${target.name}")
  }

  fun read(file: File): List<Item> {
    if (!file.exists()) return emptyList()
    return decode(DataInputStream(ByteArrayInputStream(file.readBytes())))
  }

  fun encode(items: List<Item>, out: DataOutputStream) = with(out) {
    writeInt(MAGIC); writeInt(if (items.any { it is Stroke && it.pen == Pen.PENCIL }) 2 else 1); writeInt(items.size)
    for (item in items) when (item) {
      is Stroke -> {
        writeByte(0); writeByte(item.pen.ordinal); writeInt(item.color); writeBoolean(item.shape); writeInt(item.fill)
        writeInt(item.pts.size); write(ByteBuffer.allocate(item.pts.size * 4).also { it.asFloatBuffer().put(item.pts) }.array())
        if (item.pen == Pen.PENCIL) writeFloat(item.nib)
      }
      is Picture -> { writeByte(1); writeUTF(item.file); writeFloat(item.aspect); matrix(item.matrix) }
      is TextBox -> {
        writeByte(2)
        val bytes = item.text.toByteArray()
        writeInt(bytes.size); write(bytes)
        with(item.style) {
          writeInt(color); writeFloat(size); writeInt(font); writeBoolean(bold); writeBoolean(italic); writeInt(align); writeInt(background)
        }
        writeFloat(item.width); matrix(item.matrix)
      }
    }
  }

  fun decode(input: DataInputStream): List<Item> = with(input) {
    if (readInt() != MAGIC) throw java.io.IOException("Not a page file")
    if (readInt() > VERSION) throw java.io.IOException("Page was saved by a newer version of the app")
    List(readInt()) {
      when (val kind = readByte().toInt()) {
        0 -> {
          val pen = Pen.entries[readByte().toInt()]
          val color = readInt(); val shape = readBoolean(); val fill = readInt()
          val pts = FloatArray(readInt())
          ByteBuffer.wrap(ByteArray(pts.size * 4).also(::readFully)).asFloatBuffer().get(pts)
          Stroke(pen, color, pts, shape, fill, nib = if (pen == Pen.PENCIL) readFloat() else 0f)
        }
        1 -> Picture(readUTF(), readFloat(), matrix())
        2 -> {
          val text = String(ByteArray(readInt()).also(::readFully))
          val style = TextStyle(readInt(), readFloat(), readInt(), readBoolean(), readBoolean(), readInt(), readInt())
          TextBox(text, style, readFloat(), matrix())
        }
        else -> throw java.io.IOException("Unknown item $kind")
      }
    }
  }

  private fun DataOutputStream.matrix(m: Matrix) = FloatArray(9).also(m::getValues).forEach(::writeFloat)
  private fun DataInputStream.matrix() = Matrix().apply { setValues(FloatArray(9) { readFloat() }) }
}
