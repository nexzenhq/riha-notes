package expo.modules.runeink

import java.io.File
import java.io.InputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/** One zip with the library as JSON plus every page, asset and element file. */
object Backup {
  fun write(target: File, library: String) {
    PageStore.flush()
    ZipOutputStream(target.outputStream().buffered()).use { zip ->
      zip.putNextEntry(ZipEntry("library.json")); zip.write(library.toByteArray()); zip.closeEntry()
      for (f in files()) {
        zip.putNextEntry(ZipEntry("${f.parentFile!!.name}/${f.name}")); f.inputStream().use { it.copyTo(zip) }; zip.closeEntry()
      }
    }
  }

  fun files(): List<File> = listOf(PageStore.pagesDir, PageStore.assetsDir, PageStore.elementsDir)
    .flatMap { it.listFiles().orEmpty().toList() }.filter { it.extension != "tmp" }

  /** Unpacks a backup next to what is already here and returns its library JSON, or null if it is no backup. */
  fun read(source: InputStream): String? {
    var library: String? = null
    val dirs = mapOf("pages" to PageStore.pagesDir, "assets" to PageStore.assetsDir, "elements" to PageStore.elementsDir)
    ZipInputStream(source.buffered()).use { zip ->
      while (true) {
        val entry = zip.nextEntry ?: break
        if (entry.name == "library.json") { library = zip.readBytes().decodeToString(); continue }
        val parts = entry.name.split('/')
        val dir = dirs[parts[0]] ?: continue
        if (parts.size != 2) continue
        File(dir, PageStore.safe(parts[1])).outputStream().use { zip.copyTo(it) }
      }
    }
    PageStore.forgetAll()
    return library
  }
}
