package expo.modules.rihaink

import android.graphics.Path
import kotlin.math.abs
import kotlin.math.IEEErem
import kotlin.math.PI
import kotlin.math.acos
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/** A stroke's outline or centre line. Handwritten pencil also has a [core], the darker middle. */
class InkPath(hasCore: Boolean) {
  val line = Path()
  val core = if (hasCore) Path() else null
}

/** Turns ink points into drawable paths. The same path is used live, when saved and in PDFs. */
object StrokeGeometry {
  /** Sharper than this between two segments and the outline is split, so corners never tear. */
  private const val CORNER_RADIANS = 0.5f

  /**
   * How far the pen may turn, all in all, before a new pass begins. Ink has to turn half way round to
   * come back over itself, so with less than that no pass ever does.
   */
  private const val PASS_RADIANS = 2f

  /**
   * The paths to draw one after the other. Handwritten pencil gets one per pass, so going over the
   * same spot again darkens it without lifting the pen. All other ink is a single path.
   */
  fun paths(s: Stroke): List<InkPath> {
    if (s.count == 0) return emptyList()
    if (s.constantWidth || s.nib <= 0f) return listOf(InkPath(false).also { path(s.pts, s.count, s.constantWidth, s.shape, it) })
    val ends = listOf(0) + turnarounds(s.pts, s.count, s.nib) + (s.count - 1)
    return ends.zipWithNext { from, to -> pass(s.pts, s.count, s.nib, from, to) }
  }

  /** For ink of a single path. Replaces what is in [out], so a live stroke can keep using the same one. */
  fun path(p: FloatArray, n: Int, constantWidth: Boolean, polyline: Boolean, out: InkPath) {
    out.line.rewind()
    if (n == 0) return
    if (constantWidth) centerLine(p, n, polyline, out.line) else outline(p, n, 0, n - 1, 0f, out)
  }

  /** Where new passes begin. [start] is where one did, and only points after it are looked at. */
  fun turnarounds(p: FloatArray, n: Int, nib: Float, start: Int = 0): List<Int> {
    val out = ArrayList<Int>()
    var anchor = start
    var heading = Float.NaN
    var turned = 0f; var least = 0f; var most = 0f
    for (i in start + 1 until n) {
      val dx = p[i * STRIDE] - p[anchor * STRIDE]; val dy = p[i * STRIDE + 1] - p[anchor * STRIDE + 1]
      // Points close together say more about a shaky hand than about where it is going.
      if (hypot(dx, dy) < nib / 4) continue
      val next = atan2(dy, dx)
      if (!heading.isNaN()) turned += (next - heading).IEEErem(2 * PI.toFloat())
      heading = next
      least = min(least, turned); most = max(most, turned)
      if (most - least > PASS_RADIANS) {
        out.add(anchor)
        turned = 0f; least = 0f; most = 0f
      }
      anchor = i
    }
    return out
  }

  /** Passes share the edge they meet at, so smooth ink shows no joint. */
  fun pass(p: FloatArray, n: Int, nib: Float, from: Int, to: Int) = InkPath(true).also { outline(p, n, from, to, nib, it) }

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
  private fun outline(p: FloatArray, n: Int, from: Int, to: Int, nib: Float, out: InkPath) {
    if (from == 0) disc(p, 0, nib, out)
    // Indexed like the points, so what comes before `from` stays unused.
    val nx = FloatArray(to + 1); val ny = FloatArray(to + 1)
    var start = from
    var i = from + 1
    while (i <= to) {
      val runEnd = isRunEnd(p, n, i)
      if (i == to || runEnd) {
        normals(p, n, start, i, nx, ny)
        ribbon(p, start, i, nx, ny, out.line)
        out.core?.let {
          for (k in start..i) { val share = core(p, k, nib); nx[k] *= share; ny[k] *= share }
          ribbon(p, start, i, nx, ny, it)
        }
        if (runEnd) disc(p, i, nib, out)
        start = i
      }
      i++
    }
  }

  private fun isRunEnd(p: FloatArray, n: Int, i: Int) = i == 0 || i == n - 1 || turn(p, i) > CORNER_RADIANS

  private fun turn(p: FloatArray, i: Int): Float {
    val a = (i - 1) * STRIDE; val b = i * STRIDE; val c = (i + 1) * STRIDE
    val ax = p[b] - p[a]; val ay = p[b + 1] - p[a + 1]
    val bx = p[c] - p[b]; val by = p[c + 1] - p[b + 1]
    val len = hypot(ax, ay) * hypot(bx, by)
    if (len < 1e-6f) return 0f
    return acos(((ax * bx + ay * by) / len).coerceIn(-1f, 1f))
  }

  private fun core(p: FloatArray, i: Int, nib: Float) = Pencil.core(p[i * STRIDE + 2] / nib)

  /**
   * Fills [nx] and [ny] with the way from each point to the edge of the ink. Where smooth ink goes on
   * past an end, so does its direction.
   */
  private fun normals(p: FloatArray, n: Int, from: Int, to: Int, nx: FloatArray, ny: FloatArray) {
    val first = if (isRunEnd(p, n, from)) from else from - 1
    val last = if (isRunEnd(p, n, to)) to else to + 1
    for (i in from..to) {
      val a = max(i - 1, first) * STRIDE; val b = min(i + 1, last) * STRIDE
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
