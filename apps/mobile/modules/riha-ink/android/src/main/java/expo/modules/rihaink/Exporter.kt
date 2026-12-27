package expo.modules.rihaink

import android.graphics.Bitmap
import android.graphics.pdf.PdfDocument
import com.tom_roush.pdfbox.multipdf.LayerUtility
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import java.io.File

object Exporter {
  /**
   * Writes pages to one PDF. Ink stays vector. Imported PDF pages keep their original content
   * (selectable text, small size) with the ink laid on top.
   */
  fun pdf(pages: List<PageSpec>, target: File) {
    val ours = File.createTempFile("export", ".pdf", target.parentFile)
    try {
      writeOurs(pages, ours)
      if (pages.none(::isPdf)) {
        ours.copyTo(target, overwrite = true)
        return
      }
      merge(pages, ours, target)
    } finally { ours.delete() }
  }

  private fun isPdf(p: PageSpec) = p.file != null && p.filePage >= 0

  /** Every page as we draw it; pages backed by a PDF get only their ink. */
  private fun writeOurs(pages: List<PageSpec>, target: File) {
    val doc = PdfDocument()
    val renderer = PageRenderer(grain = false)
    pages.forEachIndexed { i, spec ->
      val page = doc.startPage(PdfDocument.PageInfo.Builder(Math.round(spec.width), Math.round(spec.height), i + 1).create())
      if (!isPdf(spec)) renderer.drawBackground(page.canvas, spec, 2.5f)
      renderer.drawItems(page.canvas, PageStore.load(spec.id))
      doc.finishPage(page)
    }
    target.outputStream().use(doc::writeTo)
    doc.close()
  }

  private fun merge(pages: List<PageSpec>, oursFile: File, target: File) {
    val sources = HashMap<String, PDDocument>()
    val out = PDDocument()
    val ours = PDDocument.load(oursFile)
    try {
      val layers = LayerUtility(out)
      pages.forEachIndexed { i, spec ->
        if (!isPdf(spec)) { out.importPage(ours.getPage(i)); return@forEachIndexed }
        val source = sources.getOrPut(spec.file!!) { PDDocument.load(PageStore.asset(spec.file)) }
        val original = source.getPage(spec.filePage)
        if (original.rotation % 360 != 0) { out.addPage(flattened(out, spec)); return@forEachIndexed }
        val page = out.importPage(original)
        page.resources = original.resources
        if (PageStore.load(spec.id).isEmpty()) return@forEachIndexed
        val form = layers.importPageAsForm(ours, i)
        val box = page.cropBox
        PDPageContentStream(out, page, PDPageContentStream.AppendMode.APPEND, true, true).use {
          it.transform(com.tom_roush.pdfbox.util.Matrix(box.width / spec.width, 0f, 0f, box.height / spec.height, box.lowerLeftX, box.lowerLeftY))
          it.drawForm(form)
        }
      }
      out.save(target)
    } finally {
      out.close(); ours.close(); sources.values.forEach(PDDocument::close)
    }
  }

  /** Rotated source pages are rare; a sharp picture of the page avoids getting the turn wrong. */
  private fun flattened(out: PDDocument, spec: PageSpec): PDPage {
    val page = PDPage(com.tom_roush.pdfbox.pdmodel.common.PDRectangle(spec.width, spec.height))
    val bitmap = PageRenderer().snapshot(spec, (spec.width * 2.5f).toInt())
    val image = com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory.createFromImage(out, bitmap, 0.9f)
    PDPageContentStream(out, page).use { it.drawImage(image, 0f, 0f, spec.width, spec.height) }
    return page
  }

  fun png(bitmap: Bitmap, target: File) {
    target.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
  }
}
