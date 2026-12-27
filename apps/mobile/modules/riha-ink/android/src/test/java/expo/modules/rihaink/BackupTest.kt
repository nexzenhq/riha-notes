package expo.modules.rihaink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class BackupTest {
  @get:Rule val folder = TemporaryFolder()
  private val library = """{"items":[]}"""

  @Before fun start() = PageStore.init(folder.newFolder("files"), folder.newFolder("cache"))

  private fun entry(path: String, text: String) = Backup.Entry(path, Backup.hash(text.byteInputStream()), text.length.toLong(), "id")
  private fun page(name: String) = File(PageStore.pagesDir, name)
  private fun zip(vararg files: Pair<String, String>) = ByteArrayOutputStream().also { out ->
    ZipOutputStream(out).use { zip -> files.forEach { (name, text) -> zip.putNextEntry(ZipEntry(name)); zip.write(text.toByteArray()) } }
  }.toByteArray().inputStream()
  private fun read(vararg files: Pair<String, String>) = Backup.read(zip(*files), folder.newFolder())

  @Test fun backupFileComesBackWhole() {
    page("a.ink").writeText("ink")
    val file = folder.newFile().also { Backup.write(it, library) }
    page("a.ink").delete()
    assertEquals(library, Backup.read(file.inputStream(), folder.newFolder()))
    assertEquals("ink", page("a.ink").readText())
  }

  /** The way back when the Google login no longer works. */
  @Test fun downloadedDriveFolderRestoresItsNewestSnapshot() {
    val old = Backup.Snapshot(1, """{"items":["old"]}""", listOf(entry("pages/a.ink", "old")))
    val new = Backup.Snapshot(2, """{"items":["new"]}""", listOf(entry("pages/a.ink", "new"), entry("pages/copy.ink", "new"), entry("assets/x.pdf", "pdf")))
    fun content(text: String) = "Riha Notes/files/${Backup.hash(text.byteInputStream())}" to text
    val restored = read("Riha Notes/new.json" to new.toJson(), content("new"), content("old"), "Riha Notes/old.json" to old.toJson(), content("pdf"))
    assertEquals(new.library, restored)
    assertEquals(listOf("new", "new"), listOf("a.ink", "copy.ink").map { page(it).readText() })
    assertEquals("pdf", PageStore.asset("x.pdf").readText())
  }

  @Test fun incompleteSnapshotChangesNothing() {
    page("a.ink").writeText("mine")
    val snapshot = Backup.Snapshot(1, library, listOf(entry("pages/a.ink", "theirs"), entry("pages/b.ink", "lost")))
    assertThrows(IOException::class.java) {
      read("Riha Notes/b.json" to snapshot.toJson(), "Riha Notes/files/${snapshot.entries[0].hash}" to "theirs")
    }
    assertEquals("mine", page("a.ink").readText())
  }

  @Test fun onlyChangedFilesAreMissing() {
    page("same.ink").writeText("same"); page("changed.ink").writeText("after!")
    val snapshot = Backup.Snapshot(1, library, listOf(entry("pages/same.ink", "same"), entry("pages/changed.ink", "before"), entry("pages/gone.ink", "gone")))
    assertEquals(listOf("pages/changed.ink", "pages/gone.ink"), Backup.missing(snapshot).map { it.path })
  }

  @Test fun otherZipsAreNoBackup() = assertNull(read("notes/readme.json" to "{}", "photo.jpg" to "x"))

  @Test fun newerVersionsAreFound() {
    val release = Updates.parse("""{"version":"1.1.0","size":101294853}""")
    assertEquals("https://github.com/nexzenhq/riha-notes/releases/download/v1.1.0/RihaNotes-1.1.0.apk", release.url)
    assertThrows(IOException::class.java) { Updates.parse("<html>") }
    assertTrue(Updates.isNewer("1.0.10", "1.0.9")); assertTrue(Updates.isNewer("1.2.0", "1.1.9")); assertTrue(Updates.isNewer("2.0.0", "1.9.9"))
    assertFalse(Updates.isNewer("1.1.0", "1.1.0")); assertFalse(Updates.isNewer("1.0.9", "1.1.0"))
  }
}
