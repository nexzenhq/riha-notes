package expo.modules.rihaink

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sign
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Closed shapes that corners alone cannot describe. Each is an outline that gets turned and
 * stretched over the drawing, so where the pen started and which way it went do not matter.
 */
object ShapeTemplates {
  /**
   * [turn] is how far, in degrees, the drawing may lean away from the outline either way.
   * [corners] counts sharp points; [straight] outlines have nothing but straight sides.
   */
  private class Template(val kind: Shape.Kind, val turn: Int, val corners: Int, val straight: Boolean, val outline: FloatArray) {
    /** Few points, same silhouette: enough for matching. */
    val light = ShapeRecognizer.simplify(outline, 0.012f)
  }

  class Match(val kind: Shape.Kind, val points: FloatArray, val error: Float)

  private const val STEP = 9

  private val all = listOf(
    Template(Shape.Kind.HEART, 27, 2, false, curve { t -> 16 * sin(t).pow(3) to -(13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)) }),
    // Hearts drawn with a shallow dip and full sides.
    Template(Shape.Kind.HEART, 27, 2, false, curve { t -> 16 * sin(t) * abs(sin(t)).pow(1.3) to -(13.5 * cos(t) - 3.6 * cos(2 * t) - 1.4 * cos(3 * t) - .5 * cos(4 * t)) }),
    Template(Shape.Kind.STAR, 36, 10, true, spokes(5, 0.42)),
    Template(Shape.Kind.STAR, 27, 8, true, spokes(4, 0.4)),
    Template(Shape.Kind.STAR, 27, 12, true, spokes(6, 0.56)),
    // The five-line star drawn without lifting the pen.
    Template(Shape.Kind.STAR, 36, 5, true, edges(*FloatArray(12) { val a = -PI / 2 + it / 2 * 4 * PI / 5; (if (it % 2 == 0) cos(a) else sin(a)).toFloat() })),
    Template(Shape.Kind.SPARKLE, 45, 4, false, curve { t -> sign(cos(t)) * abs(cos(t)).pow(3) to sign(sin(t)) * abs(sin(t)).pow(3) }),
    Template(Shape.Kind.MOON, 180, 2, false, moon(0.45)),
    Template(Shape.Kind.MOON, 180, 2, false, moon(0.75)),
    Template(Shape.Kind.DROP, 180, 1, false, curve { t -> sin(t) * sin(t / 2).pow(1.6) * 0.75 to -cos(t) }),
    Template(Shape.Kind.SEMICIRCLE, 180, 2, false, FloatArray(130) { val a = PI + PI * (it / 2) / 63; if (it >= 128) (if (it == 128) -1f else 0f) else (if (it % 2 == 0) cos(a) else sin(a)).toFloat() }),
    Template(Shape.Kind.INFINITY, 90, 1, false, curve { t -> cos(t) to sin(t) * cos(t) * 0.8 }),
    Template(Shape.Kind.CROSS, 45, 12, true, edges(-1f, -3f, 1f, -3f, 1f, -1f, 3f, -1f, 3f, 1f, 1f, 1f, 1f, 3f, -1f, 3f, -1f, 1f, -3f, 1f, -3f, -1f, -1f, -1f, -1f, -3f)),
    Template(Shape.Kind.BLOCK_ARROW, 180, 7, true, edges(-3f, -.9f, .6f, -.9f, .6f, -2f, 3f, 0f, .6f, 2f, .6f, .9f, -3f, .9f, -3f, -.9f)),
  )

  /**
   * The outline closest to the drawing [p], laid over it. Its error is a mean distance in the
   * drawing's units. Give [corners] for a drawing with straight sides, [cusps] for a curvy one.
   */
  fun best(p: FloatArray, corners: Int? = null, cusps: Int = 0): Match? {
    var best: Match? = null
    for (template in all) {
      if (template.straight != (corners != null)) continue
      if (corners != null && abs(corners - template.corners) > (if (template.corners > 7) 1 else 0)) continue
      if (corners == null && cusps > template.corners + 1) continue
      var near: Pair<Int, Float>? = null
      fun attempt(turn: Int) {
        val error = error(p, fit(template.light, p, turn))
        if (near == null || error < near!!.second) near = turn to error
      }
      for (turn in -template.turn..template.turn step STEP) attempt(turn)
      val coarse = near!!.first
      for (off in intArrayOf(-6, -3, 3, 6)) attempt(coarse + off)
      val (turn, error) = near!!
      if (best == null || error * favour(template.kind) < best!!.error * favour(best!!.kind)) {
        val level = Math.round(turn / 90f) * 90
        best = Match(template.kind, fit(template.outline, p, if (abs(turn - level) <= 9) level else turn), error)
      }
    }
    return best
  }

  /** A shallow heart resembles an upside-down drop, but is far likelier to be meant. */
  private fun favour(kind: Shape.Kind) = if (kind == Shape.Kind.HEART) 0.75f else 1f

  /** Both ways round, so an outline cannot win by covering only part of the drawing. */
  private fun error(p: FloatArray, outline: FloatArray) =
    (ShapeRecognizer.polygonError(p, outline, 32) + ShapeRecognizer.polygonError(outline, p, 32)) / 2

  /** Turns [outline] by [turn] degrees and stretches it to fill the same box as [p]. */
  private fun fit(outline: FloatArray, p: FloatArray, turn: Int): FloatArray {
    val a = Math.toRadians(turn.toDouble()); val c = cos(a).toFloat(); val s = sin(a).toFloat()
    val from = box(outline, 1f, 0f); val to = box(p, c, s)
    var sx = (to[2] - to[0]) / (from[2] - from[0]); var sy = (to[3] - to[1]) / (from[3] - from[1])
    // Nearly even proportions were meant to be even.
    if (abs(sx - sy) < maxOf(sx, sy) * 0.12f) { sx = (sx + sy) / 2; sy = sx }
    val mx = (to[0] + to[2]) / 2; val my = (to[1] + to[3]) / 2
    val ox = (from[0] + from[2]) / 2; val oy = (from[1] + from[3]) / 2
    return FloatArray(outline.size) {
      val u = (outline[it / 2 * 2] - ox) * sx + mx; val v = (outline[it / 2 * 2 + 1] - oy) * sy + my
      if (it % 2 == 0) u * c - v * s else u * s + v * c
    }
  }

  /** Left, top, right, bottom of [p] seen along axes turned by cos [c], sin [s]. */
  private fun box(p: FloatArray, c: Float, s: Float): FloatArray {
    val b = floatArrayOf(Float.MAX_VALUE, Float.MAX_VALUE, -Float.MAX_VALUE, -Float.MAX_VALUE)
    for (i in 0 until p.size / 2) {
      val u = p[i * 2] * c + p[i * 2 + 1] * s; val v = -p[i * 2] * s + p[i * 2 + 1] * c
      b[0] = minOf(b[0], u); b[1] = minOf(b[1], v); b[2] = maxOf(b[2], u); b[3] = maxOf(b[3], v)
    }
    return b
  }

  private fun curve(at: (Double) -> Pair<Double, Double>): FloatArray {
    val n = 240
    val out = FloatArray((n + 1) * 2)
    for (i in 0..n) { val (x, y) = at(2 * PI * (i % n) / n); out[i * 2] = x.toFloat(); out[i * 2 + 1] = y.toFloat() }
    return normalized(out)
  }

  private fun edges(vararg xy: Float) = normalized(xy)

  /** Points of a star, alternating between the rim and [inner]. */
  private fun spokes(count: Int, inner: Double) = edges(*FloatArray((count * 2 + 1) * 2) {
    val i = it / 2; val a = -PI / 2 + i * PI / count; val r = if (i % 2 == 0) 1.0 else inner
    (r * if (it % 2 == 0) cos(a) else sin(a)).toFloat()
  })

  /** A crescent opening to the right. [bite] is how deep the inner curve cuts, 0 to 1. */
  private fun moon(bite: Double): FloatArray {
    val n = 120
    return normalized(FloatArray((2 * n + 1) * 2) {
      val i = it / 2
      val a = PI / 2 + PI * minOf(i, 2 * n - i) / n
      val depth = if (i <= n) 1.0 else 1 - bite
      (if (it % 2 == 0) cos(a) * depth else sin(a)).toFloat()
    })
  }

  /** Same size for every outline, so one simplify tolerance suits all. */
  private fun normalized(p: FloatArray): FloatArray {
    val b = box(p, 1f, 0f)
    val k = 2 / sqrt((b[2] - b[0]) * (b[3] - b[1]))
    return FloatArray(p.size) { p[it] * k }
  }
}
