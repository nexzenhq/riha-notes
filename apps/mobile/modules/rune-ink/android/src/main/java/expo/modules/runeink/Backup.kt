package expo.modules.runeink

import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * Two kinds of backup. A backup file is one zip with the library as JSON plus every page, asset and
 * element file. A [Snapshot] is what Google Drive holds: a list of files that are stored next to it
 * once each, so days share what did not change.
 */
object Backup {
  /** Folder that a snapshot's files are in, each named after its hash. */
  const val FILES = "files"

  /** One file of a snapshot. [path] is where it goes, such as `pages/<id>.ink`, and [id] where Drive has it. */
  class Entry(val path: String, val hash: String, val size: Long, val id: String)

  class Snapshot(val at: Long, val library: String, val entries: List<Entry>) {
    fun toJson(): String = JSONObject().put("version", 1).put("at", at).put("library", JSONObject(library)).put("files", JSONArray(entries.map {
      JSONObject().put("path", it.path).put("sha256", it.hash).put("size", it.size).put("id", it.id)
    })).toString()

    companion object {
      /** Null if this JSON is something else. */
      fun parse(text: String): Snapshot? = runCatching {
        val json = JSONObject(text); val files = json.getJSONArray("files")
        Snapshot(json.getLong("at"), json.getJSONObject("library").toString(), List(files.length()) {
          val f = files.getJSONObject(it)
          Entry(f.getString("path"), f.getString("sha256"), f.getLong("size"), f.getString("id"))
        })
      }.getOrNull()
    }
  }

  private fun folders() = mapOf("pages" to PageStore.pagesDir, "assets" to PageStore.assetsDir, "elements" to PageStore.elementsDir)

  fun files(): List<File> = folders().values.flatMap { it.listFiles().orEmpty().toList() }.filter { it.extension != "tmp" }

  fun path(file: File) = "${file.parentFile!!.name}/${file.name}"

  /** Where a file from a backup goes, or null if this app has no such place. */
  private fun target(path: String): File? {
    val parts = path.split('/')
    return folders()[parts[0]]?.takeIf { parts.size == 2 }?.let { File(it, PageStore.safe(parts[1])) }
  }

  fun hash(source: InputStream): String {
    val digest = MessageDigest.getInstance("SHA-256")
    source.use {
      val buffer = ByteArray(1 shl 16)
      while (true) { val n = it.read(buffer); if (n < 0) break; digest.update(buffer, 0, n) }
    }
    return digest.digest().joinToString("") { "%02x".format(it) }
  }

  fun write(target: File, library: String) {
    PageStore.flush()
    ZipOutputStream(target.outputStream().buffered()).use { zip ->
      zip.putNextEntry(ZipEntry("library.json")); zip.write(library.toByteArray()); zip.closeEntry()
      for (f in files()) {
        zip.putNextEntry(ZipEntry(path(f))); f.inputStream().use { it.copyTo(zip) }; zip.closeEntry()
      }
    }
  }

  /**
   * Unpacks a backup next to what is already here and returns its library JSON, or null if it is no
   * backup. Also takes the zip that Google Drive makes when someone downloads the whole folder, so
   * those backups open without a login. It then uses the newest snapshot. [temp] is emptied after.
   */
  fun read(source: InputStream, temp: File): String? = try {
    temp.mkdirs()
    var library: String? = null
    var newest: Snapshot? = null
    ZipInputStream(source.buffered()).use { zip ->
      while (true) {
        val entry = zip.nextEntry ?: break
        val parts = entry.name.split('/')
        when {
          entry.isDirectory -> continue
          entry.name == "library.json" -> library = zip.readBytes().decodeToString()
          // Drive may add an extension to the name.
          parts.size > 1 && parts[parts.size - 2] == FILES -> File(temp, PageStore.safe(parts.last()).substringBefore('.')).outputStream().use { zip.copyTo(it) }
          entry.name.endsWith(".json") -> Snapshot.parse(zip.readBytes().decodeToString())?.let { if (it.at > (newest?.at ?: 0)) newest = it }
          else -> target(entry.name)?.outputStream()?.use { zip.copyTo(it) }
        }
      }
    }
    PageStore.forgetAll()
    library ?: newest?.also { place(it, temp) }?.library
  } finally { temp.deleteRecursively() }

  /** Entries whose file is not already here as it was. */
  fun missing(snapshot: Snapshot) = snapshot.entries.filter { e ->
    target(e.path)?.let { !it.exists() || it.length() != e.size || hash(it.inputStream()) != e.hash } ?: false
  }

  /** Puts a snapshot's files where they belong, once [from] holds all that are missing. Changes nothing if it does not. */
  fun place(snapshot: Snapshot, from: File) {
    PageStore.flush()
    val entries = missing(snapshot)
    if (entries.any { e -> File(from, e.hash).let { !it.exists() || hash(it.inputStream()) != e.hash } }) throw IOException("This backup is incomplete")
    entries.forEach { File(from, it.hash).copyTo(target(it.path)!!, overwrite = true) }
    PageStore.forgetAll()
  }
}
