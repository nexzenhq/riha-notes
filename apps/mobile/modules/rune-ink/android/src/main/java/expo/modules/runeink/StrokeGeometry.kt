package expo.modules.runeink

import android.graphics.Path
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.hypot

/** A stroke's outline or centre line. Handwritten pencil also has a [core], the darker middle. */
class InkPath(hasCore: Boolean) {
  val line = Path()
  val core = if (hasCore) Path() else null
}

/** Turns ink points into drawable paths. The same path is used live, when saved and in PDFs. */
object StrokeGeometry {
  /** Sharper than this between two segments and the outline is split, so corners never tear. */
  private const val CORNER_RADIANS = 0.5f

  fun path(s: Stroke) = InkPath(s.nib > 0f && !s.constantWidth).also { path(s.pts, s.count, s.constantWidth, s.shape, s.nib, it) }

  /** Replaces what is in [out], so a live stroke can keep using the same one. [nib] is only read for the core. */
  fun path(p: FloatArray, n: Int, constantWidth: Boolean, polyline: Boolean, nib: Float, out: InkPath) {
    out.line.rewind(); out.core?.rewind()
    if (n == 0) return
    if (constantWidth) centerLine(p, n, polyline, out.line) else outline(p, n, nib, out)
  }

  /** For constant-width ink: a line that the paint strokes with round caps. */
  private fun centerLine(p: FloatArray, n: Int, polyline: Boolean, out: Path) {
    out.moveTo(p[0], p[1])
    if (n == 1) {
      out.lineTo(p[0] + 0.01f, p[1])
      return
    }
    if (polyline) {
      for (i in 1 until n) out.lineTo(p[i * STRIDE], p[i * STRIDE + 1])
      val last = (n - 1) * STRIDE
      if (n > 2 && abs(p[0] - p[last]) < 0.01f && abs(p[1] - p[last + 1]) < 0.01f) out.close()
      return
    }
    for (i in 1 until n - 1) {
      val x = p[i * STRIDE]; val y = p[i * STRIDE + 1]
      out.quadTo(x, y, (x + p[(i + 1) * STRIDE]) / 2, (y + p[(i + 1) * STRIDE + 1]) / 2)
    }
    out.lineTo(p[(n - 1) * STRIDE], p[(n - 1) * STRIDE + 1])
  }

  /**
   * For variable-width ink: a filled ribbon. Smooth runs become one ribbon each and a disc
   * covers every run end. All pieces wind counter-clockwise, so overlaps stay solid.
   */
  private fun outline(p: FloatArray, n: Int, nib: Float, out: InkPath) {
    disc(p, 0, nib, out)
    if (n == 1) return
    val nx = FloatArray(n); val ny = FloatArray(n)
    var start = 0
    var i = 1
    while (i < n) {
      val end = i == n - 1
      if (end || turn(p, i) > CORNER_RADIANS) {
        normals(p, start, i, nx, ny)
        ribbon(p, start, i, nx, ny, out.line)
        out.core?.let {
          for (k in start..i) { val share = core(p, k, nib); nx[k] *= share; ny[k] *= share }
          ribbon(p, start, i, nx, ny, it)
        }
        disc(p, i, nib, out)
        start = i
      }
      i++
    }
  }

  private fun turn(p: FloatArray, i: Int): Float {
    val a = (i - 1) * STRIDE; val b = i * STRIDE; val c = (i + 1) * STRIDE
    val ax = p[b] - p[a]; val ay = p[b + 1] - p[a + 1]
    val bx = p[c] - p[b]; val by = p[c + 1] - p[b + 1]
    val len = hypot(ax, ay) * hypot(bx, by)
    if (len < 1e-6f) return 0f
    return acos(((ax * bx + ay * by) / len).coerceIn(-1f, 1f))
  }

  private fun core(p: FloatArray, i: Int, nib: Float) = Pencil.core(p[i * STRIDE + 2] / nib)

  /** Fills [nx] and [ny] with the way from each point to the edge of the ink. */
  private fun normals(p: FloatArray, from: Int, to: Int, nx: FloatArray, ny: FloatArray) {
    for (i in from..to) {
      val a = maxOf(i - 1, from) * STRIDE; val b = minOf(i + 1, to) * STRIDE
      val dx = p[b] - p[a]; val dy = p[b + 1] - p[a + 1]
      val len = hypot(dx, dy)
      val half = p[i * STRIDE + 2] / 2
      if (len < 1e-6f) {
        nx[i] = 0f; ny[i] = half
      } else {
        nx[i] = -dy / len * half; ny[i] = dx / len * half
      }
    }
  }

  private fun ribbon(p: FloatArray, from: Int, to: Int, nx: FloatArray, ny: FloatArray, out: Path) {
    fun x(i: Int, side: Float) = p[i * STRIDE] + nx[i] * side
    fun y(i: Int, side: Float) = p[i * STRIDE + 1] + ny[i] * side
    out.moveTo(x(from, 1f), y(from, 1f))
    for (i in from + 1 until to) {
      out.quadTo(x(i, 1f), y(i, 1f), (x(i, 1f) + x(i + 1, 1f)) / 2, (y(i, 1f) + y(i + 1, 1f)) / 2)
    }
    out.lineTo(x(to, 1f), y(to, 1f))
    out.lineTo(x(to, -1f), y(to, -1f))
    for (i in to - 1 downTo from + 1) {
      out.quadTo(x(i, -1f), y(i, -1f), (x(i, -1f) + x(i - 1, -1f)) / 2, (y(i, -1f) + y(i - 1, -1f)) / 2)
    }
    out.lineTo(x(from, -1f), y(from, -1f))
    out.close()
  }

  private fun disc(p: FloatArray, i: Int, nib: Float, out: InkPath) {
    val x = p[i * STRIDE]; val y = p[i * STRIDE + 1]; val r = p[i * STRIDE + 2] / 2
    out.line.addCircle(x, y, r, Path.Direction.CCW)
    out.core?.addCircle(x, y, r * core(p, i, nib), Path.Direction.CCW)
  }
}
