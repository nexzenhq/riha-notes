package expo.modules.rihaink

import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/** Pen settings as chosen in the toolbar. Ratios run 0 to 1. */
data class PenSpec(
  val pen: Pen,
  val color: Int,
  /** Nominal width in points. */
  val width: Float,
  val stabilization: Float = 0.3f,
  val pressureSensitivity: Float = 0.5f,
  /** How long and thin stroke ends get. Not used by the ball pen and highlighter. */
  val tipSharpness: Float = 0.4f,
)

/**
 * Collects raw touch samples and produces smoothed ink.
 *
 * Stabilisation is a symmetric Gaussian blur along the stroke whose window shrinks towards both
 * ends. So the ink always reaches the pen tip (no rubber-band lag), settles a few samples behind
 * it, and lifting the pen never makes the stroke jump.
 */
class StrokeBuilder(private val spec: PenSpec, private val hasPressure: Boolean) {
  private var raw = FloatArray(256 * STRIDE)
  var size = 0
    private set
  private var startTime = 0L
  private var lastPressure = 0f
  /** Typical time between samples in ms, settled after the first few so finished ink never shifts. */
  private var interval = SAMPLE_MS

  val lastX get() = raw[(size - 1) * STRIDE]
  val lastY get() = raw[(size - 1) * STRIDE + 1]

  /** [minGap] is in page points and should be a fraction of a screen pixel. */
  fun add(x: Float, y: Float, pressure: Float, time: Long, minGap: Float) {
    if (size == 0) startTime = time
    val t = (time - startTime).toFloat()
    var p = if (hasPressure) pressure.coerceIn(0f, 1f) else 0.5f
    if (size > 0) {
      val i = (size - 1) * STRIDE
      val d = hypot(x - raw[i], y - raw[i + 1])
      if (d < minGap) return
      if (!hasPressure) {
        // No pressure sensor: fast strokes thin out, slow ones swell, like real nib ink flow.
        val speed = d / max(1f, t - raw[i + 3])
        p = 0.25f + 0.5f * exp(-speed * 1.6f)
      }
      p = lastPressure + (p - lastPressure) * if (hasPressure) 0.45f else 0.18f
    }
    lastPressure = p
    if ((size + 1) * STRIDE > raw.size) raw = raw.copyOf(raw.size * 2)
    val o = size * STRIDE
    raw[o] = x; raw[o + 1] = y; raw[o + 2] = p; raw[o + 3] = t
    size++
    if (size == RATE_SAMPLES) {
      val gaps = FloatArray(size - 1) { raw[(it + 1) * STRIDE + 3] - raw[it * STRIDE + 3] }.apply { sort() }
      interval = gaps[gaps.size / 2].coerceIn(2f, 16f)
    }
  }

  /** Raw path as x,y pairs, for shape detection. */
  fun rawPoints(): FloatArray = FloatArray(size * 2) { raw[(it / 2) * STRIDE + it % 2] }

  /** Smoothed points ready for drawing. [extraX]/[extraY] append a predicted tip while drawing. */
  fun points(finished: Boolean, extraX: Float? = null, extraY: Float? = null): FloatArray {
    if (size == 0) return FloatArray(0)
    val n = size + if (extraX != null && extraY != null) 1 else 0
    val src = raw.copyOf(n * STRIDE)
    if (n > size) {
      val o = size * STRIDE
      src[o] = extraX!!; src[o + 1] = extraY!!; src[o + 2] = src[o - 2]; src[o + 3] = src[o - 1]
    }
    val smooth = smooth(src, n, spec.stabilization, interval)
    for (i in 0 until n) smooth[i * STRIDE + 2] = widthFor(spec, smooth[i * STRIDE + 2])
    if (spec.pen != Pen.BALL && spec.pen != Pen.HIGHLIGHTER) taper(smooth, n, finished)
    return if (finished) simplify(smooth, n) else smooth
  }

  /** How many of the unfinished [points] will not change any more, however the stroke goes on. */
  fun settled(points: FloatArray): Int {
    if (size < RATE_SAMPLES) return 0
    val still = max(0, size - radius(sigma(spec.stabilization, interval)))
    // The taper at the start grows with the stroke until this length.
    return if (length(points, still) < max(3 * reach, 2 * spec.width)) 0 else still
  }

  /** Length of a tapered end. */
  private val reach = spec.width * (when (spec.pen) { Pen.BRUSH -> 5f; Pen.PENCIL -> 2f; else -> 3f }) * spec.tipSharpness

  private fun taper(p: FloatArray, n: Int, finished: Boolean) {
    if (reach <= 0f || n < 3) return
    val total = length(p, n)
    // Dots and tiny ticks stay full weight, or commas and i-dots would vanish.
    if (total < spec.width * 2) return
    val r = min(reach, total / 3)
    val floor = 1f - 0.85f * spec.tipSharpness
    var d = 0f
    for (i in 0 until n) {
      if (i > 0) d += gap(p, i)
      val fromEnd = if (finished) total - d else r
      val edge = min(d, fromEnd)
      if (edge < r) p[i * STRIDE + 2] *= floor + (1 - floor) * (edge / r).pow(0.7f)
    }
  }

  companion object {
    /** The sample spacing the stabilizer strengths are tuned for (120 Hz touch). */
    private const val SAMPLE_MS = 8.3f
    private const val RATE_SAMPLES = 6

    fun widthFor(spec: PenSpec, pressure: Float): Float = when (spec.pen) {
      Pen.BALL, Pen.HIGHLIGHTER -> spec.width
      Pen.FOUNTAIN -> spec.width * (1f + (pressure * 1.3f - 0.65f) * spec.pressureSensitivity)
      Pen.BRUSH -> spec.width * (1f + (pressure.pow(1.4f) * 3.2f - 1.2f) * (0.35f + 0.65f * spec.pressureSensitivity)).coerceAtLeast(0.12f)
      Pen.PENCIL -> spec.width * Pencil.widthRatio(pressure, spec.pressureSensitivity)
    }

    private fun sigma(amount: Float, interval: Float) = 0.8f + amount.pow(1.5f) * 9f * (SAMPLE_MS / interval)
    private fun radius(sigma: Float) = ceil(sigma * 2.2f).toInt()

    /**
     * Gaussian blur of x, y and width. [amount] 0 still removes sensor jitter; 1 irons out a shaky hand.
     * The window covers a span of time, so a 240 Hz stylus and a 120 Hz finger feel the same.
     */
    fun smooth(src: FloatArray, n: Int, amount: Float, interval: Float = SAMPLE_MS): FloatArray {
      val sigma = sigma(amount, interval)
      val radius = radius(sigma)
      val kernel = FloatArray(radius + 1) { exp(-(it * it) / (2 * sigma * sigma)) }
      val out = src.copyOf(n * STRIDE)
      for (i in 0 until n) {
        val r = min(radius, min(i, n - 1 - i))
        if (r == 0) continue
        var x = 0f; var y = 0f; var w = 0f; var sum = 0f
        for (k in -r..r) {
          val g = kernel[if (k < 0) -k else k]
          val o = (i + k) * STRIDE
          x += src[o] * g; y += src[o + 1] * g; w += src[o + 2] * g; sum += g
        }
        val o = i * STRIDE
        out[o] = x / sum; out[o + 1] = y / sum; out[o + 2] = w / sum
      }
      return out
    }

    private fun gap(p: FloatArray, i: Int) =
      hypot(p[i * STRIDE] - p[(i - 1) * STRIDE], p[i * STRIDE + 1] - p[(i - 1) * STRIDE + 1])

    fun length(p: FloatArray, n: Int): Float {
      var d = 0f
      for (i in 1 until n) d += gap(p, i)
      return d
    }

    /** Drops points that sit on the line between their neighbours, to keep files and redraws small. */
    fun simplify(p: FloatArray, n: Int, tolerance: Float = 0.02f): FloatArray {
      if (n < 3) return p.copyOf(n * STRIDE)
      val out = FloatArray(n * STRIDE)
      p.copyInto(out, 0, 0, STRIDE)
      var count = 1
      var kept = 0
      for (i in 1 until n - 1) {
        val next = i + 1
        var needed = gapBetween(p, kept, next) > 5f
        if (!needed) for (j in kept + 1..i) if (offLine(p, kept, next, j) > tolerance) { needed = true; break }
        if (needed) {
          p.copyInto(out, count * STRIDE, i * STRIDE, (i + 1) * STRIDE)
          count++
          kept = i
        }
      }
      p.copyInto(out, count * STRIDE, (n - 1) * STRIDE, n * STRIDE)
      count++
      return out.copyOf(count * STRIDE)
    }

    private fun gapBetween(p: FloatArray, a: Int, b: Int) =
      hypot(p[a * STRIDE] - p[b * STRIDE], p[a * STRIDE + 1] - p[b * STRIDE + 1])

    /** Distance of point j from segment a-b, also counting how far its width is from the blend. */
    private fun offLine(p: FloatArray, a: Int, b: Int, j: Int): Float {
      val ax = p[a * STRIDE]; val ay = p[a * STRIDE + 1]
      val dx = p[b * STRIDE] - ax; val dy = p[b * STRIDE + 1] - ay
      val px = p[j * STRIDE] - ax; val py = p[j * STRIDE + 1] - ay
      val len2 = dx * dx + dy * dy
      val t = if (len2 < 1e-9f) 0f else ((px * dx + py * dy) / len2).coerceIn(0f, 1f)
      val w = p[a * STRIDE + 2] + (p[b * STRIDE + 2] - p[a * STRIDE + 2]) * t
      return max(hypot(px - dx * t, py - dy * t), kotlin.math.abs(p[j * STRIDE + 2] - w) / 2)
    }
  }
}
