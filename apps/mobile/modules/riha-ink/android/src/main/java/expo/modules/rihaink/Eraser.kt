package expo.modules.rihaink

import kotlin.math.hypot
import kotlin.math.sqrt

enum class EraserMode { PRECISION, STANDARD, STROKE }

/** Pure eraser geometry: no Android types, so it is unit tested. */
object Eraser {
  /** True if a disc at (cx, cy) touches the ink. */
  fun touches(p: FloatArray, cx: Float, cy: Float, r: Float): Boolean {
    val n = p.size / STRIDE
    if (n == 1) return hypot(p[0] - cx, p[1] - cy) <= r + p[2] / 2
    for (i in 1 until n) {
      val a = (i - 1) * STRIDE; val b = i * STRIDE
      if (segmentDistance(p[a], p[a + 1], p[b], p[b + 1], cx, cy) <= r + maxOf(p[a + 2], p[b + 2]) / 2) return true
    }
    return false
  }

  /**
   * Cuts a disc out of a stroke and returns what is left, or null if the disc missed.
   * Cuts land exactly on the disc edge. Fragments shorter than [minFragment] are dropped.
   */
  fun cut(p: FloatArray, cx: Float, cy: Float, r: Float, minFragment: Float): List<FloatArray>? {
    if (!touches(p, cx, cy, r)) return null
    val n = p.size / STRIDE
    if (n == 1) return emptyList()
    val pieces = mutableListOf<FloatArray>()
    var run = ArrayList<Float>()
    fun push(i: Int) { for (k in 0 until STRIDE) run.add(p[i * STRIDE + k]) }
    fun pushAt(i: Int, t: Float) {
      for (k in 0 until STRIDE) {
        val a = p[(i - 1) * STRIDE + k]
        run.add(a + (p[i * STRIDE + k] - a) * t)
      }
    }
    fun flush() {
      val piece = run.toFloatArray()
      if (piece.size >= 2 * STRIDE && StrokeBuilder.length(piece, piece.size / STRIDE) >= minFragment) pieces.add(piece)
      run = ArrayList()
    }
    fun inside(i: Int): Boolean =
      hypot(p[i * STRIDE] - cx, p[i * STRIDE + 1] - cy) < r + p[i * STRIDE + 2] / 2

    if (!inside(0)) push(0)
    for (i in 1 until n) {
      val a = (i - 1) * STRIDE; val b = i * STRIDE
      val reach = r + (p[a + 2] + p[b + 2]) / 4
      val hits = crossings(p[a], p[a + 1], p[b], p[b + 1], cx, cy, reach)
      val wasIn = inside(i - 1); val isIn = inside(i)
      when {
        !wasIn && !isIn -> if (hits != null && hits.first > 0f && hits.second < 1f) {
          pushAt(i, hits.first); flush(); pushAt(i, hits.second); push(i)
        } else push(i)
        !wasIn && isIn -> { hits?.let { pushAt(i, it.first.coerceIn(0f, 1f)) }; flush() }
        wasIn && !isIn -> { hits?.let { pushAt(i, it.second.coerceIn(0f, 1f)) }; push(i) }
      }
    }
    flush()
    return pieces
  }

  private fun segmentDistance(ax: Float, ay: Float, bx: Float, by: Float, px: Float, py: Float): Float {
    val dx = bx - ax; val dy = by - ay
    val len2 = dx * dx + dy * dy
    val t = if (len2 < 1e-9f) 0f else (((px - ax) * dx + (py - ay) * dy) / len2).coerceIn(0f, 1f)
    return hypot(ax + dx * t - px, ay + dy * t - py)
  }

  /** Where the line a-b enters and leaves the disc, as fractions along the segment. */
  private fun crossings(ax: Float, ay: Float, bx: Float, by: Float, cx: Float, cy: Float, r: Float): Pair<Float, Float>? {
    val dx = bx - ax; val dy = by - ay
    val fx = ax - cx; val fy = ay - cy
    val a = dx * dx + dy * dy
    if (a < 1e-9f) return null
    val b = 2 * (fx * dx + fy * dy)
    val c = fx * fx + fy * fy - r * r
    val disc = b * b - 4 * a * c
    if (disc <= 0) return null
    val s = sqrt(disc)
    return Pair((-b - s) / (2 * a), (-b + s) / (2 * a))
  }
}
