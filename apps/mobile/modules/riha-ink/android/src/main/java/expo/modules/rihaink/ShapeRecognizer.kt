package expo.modules.rihaink

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sin

/** A tidied-up shape: a dense polyline as x,y pairs. */
class Shape(val kind: Kind, val points: FloatArray) {
  enum class Kind(val closed: Boolean = true) {
    LINE(false), POLYLINE(false), ARC(false), ARROW(false),
    /** An unclear open line, smoothed. */
    CURVE(false),
    TRIANGLE, RECTANGLE, POLYGON, ELLIPSE,
    HEART, STAR, SPARKLE, MOON, DROP, SEMICIRCLE, INFINITY, CROSS, BLOCK_ARROW,
    /** Any other closed drawing, such as a cloud: smoothed between its sharp corners. */
    FREEFORM,
  }
  val closed get() = kind.closed
}

/** Turns a rough drawing into the shape it was probably meant to be. Pure math, unit tested. */
object ShapeRecognizer {
  /** Lines within this many degrees of horizontal or vertical snap to it. */
  private const val SNAP_DEGREES = 5.0
  /** Samples around a closed drawing when looking at its corners. */
  private const val RING = 128

  /** [p] holds x,y pairs. Always returns something: unclear drawings come back smoothed. */
  fun recognize(p: FloatArray): Shape? {
    val n = p.size / 2
    if (n < 2) return null
    val length = pathLength(p)
    if (length < 4f) return null
    val gap = dist(p, 0, n - 1)
    if (maxDeviation(p, 0, n - 1) < length * 0.05f && gap > length * 0.85f) {
      return line(p[0], p[1], p[2 * n - 2], p[2 * n - 1])
    }
    return if (gap < length * 0.18f) closedShape(p, length) else openShape(p, length)
  }

  private fun Shape(match: ShapeTemplates.Match) = Shape(match.kind, densify(match.points))

  /** [target] is a point the end has been joined to, which wins over levelling the line. */
  fun line(x0: Float, y0: Float, x1: Float, y1: Float, target: Pair<Float, Float>? = null): Shape {
    if (target != null) return Shape(Shape.Kind.LINE, densify(floatArrayOf(x0, y0, target.first, target.second)))
    val angle = Math.toDegrees(atan2((y1 - y0).toDouble(), (x1 - x0).toDouble()))
    val nearest = Math.round(angle / 90.0) * 90.0
    var ex = x1; var ey = y1
    if (abs(angle - nearest) < SNAP_DEGREES) if (abs(nearest) % 180.0 == 0.0) ey = y0 else ex = x0
    return Shape(Shape.Kind.LINE, densify(floatArrayOf(x0, y0, ex, ey)))
  }

  private fun closedShape(p: FloatArray, length: Float): Shape {
    val ring = p + floatArrayOf(p[0], p[1])
    val even = resample(p, 64)
    val coarse = Outline(ring, mergeCorners(closedCorners(ring, length * 0.045f), length * 0.09f), closed = true)
    val fine = Outline(ring, mergeCorners(closedCorners(ring, length * 0.018f), length * 0.03f), closed = true)
    // Fewer corners are the simpler story, unless they miss a good part of the drawing.
    val samples = resample(ring, RING + 1)
    val (dent, point) = bends(samples)
    // Corners that all turn outwards cannot explain a dent.
    fun Outline.fits(most: Int, limit: Float) = !(convex && dent > 0.6) && count in 3..most && straight && error < length * limit
    val simple = coarse.takeIf { it.fits(12, 0.018f) }
    val detailed = fine.takeIf { it.fits(14, 0.01f) }
    val angular = if (simple != null && (detailed == null || simple.error < detailed.error * 1.8f)) simple else detailed
    val curvy = ShapeTemplates.best(even, cusps = cusps(samples, 1.0).size)?.takeIf { it.error < length * 0.018f }
    val spiky = ShapeTemplates.best(even, corners = (angular ?: fine).count)?.takeIf { it.error < length * (if (angular != null) 0.018f else 0.011f) }
    if (spiky != null) return Shape(if (curvy != null && curvy.error < spiky.error) curvy else spiky)
    if (angular != null) {
      // Lines that explain the drawing no better than a known outline are just cutting its curves.
      return if (curvy != null && curvy.error < angular.error * 0.8f) Shape(curvy) else polygon(angular.corners)
    }

    val soft = cusps(samples, 0.8)
    val ellipse = fitEllipse(p)
    val round = polygonError(p, ellipse.points())
    if (curvy != null && curvy.error < round * 0.8f) return Shape(curvy)
    // A dent or a real point, like those of a heart, means no circle was meant. The ends of a flat
    // ellipse are pointy by nature.
    val flat = minOf(ellipse.a, ellipse.b) < max(ellipse.a, ellipse.b) * 0.6
    if (round < length * 0.02f && soft.size < 3 && dent < 0.45 && point < (if (flat) 1.8 else 0.95)) return Shape(Shape.Kind.ELLIPSE, ellipse.points())
    return Shape(Shape.Kind.FREEFORM, smoothRing(samples, soft))
  }

  /** Straight lines through [corners], and whether the drawing [p] really consists of such lines. */
  private class Outline(p: FloatArray, val corners: FloatArray, closed: Boolean) {
    val count = corners.size / 2
    val error = if (count < 3) Float.MAX_VALUE else polygonError(p, if (closed) corners + floatArrayOf(corners[0], corners[1]) else corners)
    /** Whether every corner turns the same way. */
    val convex: Boolean
    val straight: Boolean

    init {
      val turns = if (count < 3) emptyList() else (if (closed) 0 until count else 1 until count - 1).map {
        val a = (it + count - 1) % count; val b = (it + 1) % count
        (corners[it * 2] - corners[a * 2]) * (corners[b * 2 + 1] - corners[it * 2 + 1]) -
          (corners[it * 2 + 1] - corners[a * 2 + 1]) * (corners[b * 2] - corners[it * 2]) > 0
      }
      convex = turns.distinct().size < 2
      straight = count >= 3 && check(p, closed)
    }

    private fun check(p: FloatArray, closed: Boolean): Boolean {
      val n = 256
      val e = calmed(resample(p, n + 1))
      val at = IntArray(count) { c -> (0..n).minBy { hypot(e[it * 2] - corners[c * 2], e[it * 2 + 1] - corners[c * 2 + 1]) } }
      if (!closed) { at[0] = 0; at[count - 1] = n }
      fun index(i: Int) = if (closed) (i + 2 * n) % n else i.coerceIn(0, n)
      // The way the ring was turned may run against the corner order; walk forwards either way.
      fun span(a: Int, b: Int) = if (closed) (at[b] - at[a] + n) % n else at[b] - at[a]
      var here = 0.0; var total = 0.0; var bulge = 0.0; var length = 0.0
      for (i in 0 until if (closed) count else count - 1) {
        val j = (i + 1) % count
        val steps = span(i, j)
        if (steps < 2) return false
        val side = dist(corners, i, j)
        val nx = -(corners[j * 2 + 1] - corners[i * 2 + 1]) / side; val ny = (corners[j * 2] - corners[i * 2]) / side
        var sum = 0.0
        for (k in 0..steps) { val q = index(at[i] + k); sum += (e[q * 2] - corners[i * 2]) * nx + (e[q * 2 + 1] - corners[i * 2 + 1]) * ny }
        bulge += abs(sum / (steps + 1)); length += side
      }
      for (i in if (closed) 0 until count else 1 until count - 1) {
        val before = (i + count - 1) % count; val after = (i + 1) % count
        val whole = PI - angleAt(corners, before, i, after)
        val w = (minOf(span(before, i), span(i, after)) / 5).coerceIn(2, 10)
        val local = PI - angleAt(e, index(at[i] - w), at[i] % (n + 1), index(at[i] + w))
        // One round corner is enough to call it a curve.
        if (local < whole * 0.3) return false
        here += local; total += whole
      }
      // Curves bend all along, and their stretches between corners lean to one side.
      // Between many corners that zigzag in and out, even waves and petals look nearly straight.
      return here > total * (if (count > 4 && !convex) 0.68 else 0.55) && bulge < length * (if (count > 4) 0.033 else 0.045)
    }
  }

  private fun polygon(corners: FloatArray): Shape {
    val n = corners.size / 2
    if (n == 4) rectangle(corners)?.let { return Shape(Shape.Kind.RECTANGLE, densify(it)) }
    val c = regular(corners) ?: level(corners)
    val kind = if (n == 3) Shape.Kind.TRIANGLE else Shape.Kind.POLYGON
    return Shape(kind, densify(c + floatArrayOf(c[0], c[1])))
  }

  /** Evens out pentagons, hexagons and the like, if the drawing is close to one. */
  private fun regular(c: FloatArray): FloatArray? {
    val n = c.size / 2
    if (n !in 5..8) return null
    var cx = 0.0; var cy = 0.0
    for (i in 0 until n) { cx += c[i * 2] / n; cy += c[i * 2 + 1] / n }
    val radii = DoubleArray(n) { hypot(c[it * 2] - cx, c[it * 2 + 1] - cy) }
    val radius = radii.average()
    if (radii.any { abs(it - radius) > radius * 0.15 }) return null
    val step = 2 * PI / n
    val angles = DoubleArray(n) { atan2(c[it * 2 + 1] - cy, c[it * 2] - cx) }
    val way = if (sin(angles[1] - angles[0]) > 0) 1 else -1
    // How far each corner sits from where a regular one would put it, relative to the first.
    val off = DoubleArray(n) { val d = angles[it] - angles[0] - way * it * step; atan2(sin(d), cos(d)) }
    if (off.any { abs(it - off.average()) > step * 0.2 }) return null
    var phase = angles[0] + off.average()
    // Settle with a corner or a flat side at the top.
    val half = step / 2
    val nearest = Math.round((phase + PI / 2) / half) * half - PI / 2
    if (abs(phase - nearest) < Math.toRadians(9.0)) phase = nearest
    return FloatArray(n * 2) { val a = phase + way * (it / 2) * step; (if (it % 2 == 0) cx + radius * cos(a) else cy + radius * sin(a)).toFloat() }
  }

  /** Makes nearly horizontal and vertical sides exactly that. */
  private fun level(corners: FloatArray): FloatArray {
    val c = corners.copyOf()
    val n = c.size / 2
    for (i in 0 until n) {
      val j = (i + 1) % n
      val dx = abs(c[j * 2] - c[i * 2]); val dy = abs(c[j * 2 + 1] - c[i * 2 + 1])
      val axis = if (dy < dx * 0.15f) 1 else if (dx < dy * 0.15f) 0 else continue
      val mean = (c[i * 2 + axis] + c[j * 2 + axis]) / 2
      c[i * 2 + axis] = mean; c[j * 2 + axis] = mean
    }
    return c
  }

  /** Squares up four corners if they are all roughly right angles. */
  private fun rectangle(c: FloatArray): FloatArray? {
    for (i in 0 until 4) {
      val a = angleAt(c, (i + 3) % 4, i, (i + 1) % 4)
      if (abs(a - PI / 2) > 0.3) return null
    }
    // Tilt averaged over all four sides, each folded into one quarter turn.
    var sx = 0.0; var sy = 0.0
    for (i in 0 until 4) {
      val j = (i + 1) % 4
      val dx = (c[j * 2] - c[i * 2]).toDouble(); val dy = (c[j * 2 + 1] - c[i * 2 + 1]).toDouble()
      val a = atan2(dy, dx) * 4; val w = hypot(dx, dy)
      sx += cos(a) * w; sy += sin(a) * w
    }
    var tilt = atan2(sy, sx) / 4
    if (abs(Math.toDegrees(tilt)) < SNAP_DEGREES * 1.6) tilt = 0.0
    val cx = (c[0] + c[2] + c[4] + c[6]) / 4; val cy = (c[1] + c[3] + c[5] + c[7]) / 4
    var hw = 0.0; var hh = 0.0
    for (i in 0 until 4) {
      val dx = (c[i * 2] - cx).toDouble(); val dy = (c[i * 2 + 1] - cy).toDouble()
      hw += abs(dx * cos(tilt) + dy * sin(tilt)) / 4
      hh += abs(-dx * sin(tilt) + dy * cos(tilt)) / 4
    }
    if (abs(hw - hh) < max(hw, hh) * 0.08) { hw = (hw + hh) / 2; hh = hw }
    val signs = arrayOf(-1 to -1, 1 to -1, 1 to 1, -1 to 1, -1 to -1)
    return FloatArray(10) {
      val (u, v) = signs[it / 2]
      val x = u * hw; val y = v * hh
      (if (it % 2 == 0) cx + x * cos(tilt) - y * sin(tilt) else cy + x * sin(tilt) + y * cos(tilt)).toFloat()
    }
  }

  private fun openShape(p: FloatArray, length: Float): Shape {
    arrow(p)?.let { return it }
    val corners = mergeCorners(simplify(p, length * 0.04f), length * 0.06f)
    val outline = Outline(p, corners, closed = false)
    val bend = fitBend(p)
    val bent = polygonError(p, bend)
    if (outline.count in 3..8 && outline.error < length * 0.014f && outline.straight) return Shape(Shape.Kind.POLYLINE, densify(corners))
    if (bent < length * 0.014f) return Shape(Shape.Kind.ARC, bend)
    return Shape(Shape.Kind.CURVE, smoothCurve(p))
  }

  /** A line or bend whose last part turns back on both sides of the tip. */
  private fun arrow(p: FloatArray): Shape? {
    val n = p.size / 2
    val far = (1 until n).maxOf { dist(p, 0, it) }
    // The head passes the tip twice; the shaft ends at the first visit.
    var tip = (1 until n).first { dist(p, 0, it) > far * 0.9f }
    for (i in tip until n) { if (dist(p, 0, i) > dist(p, 0, tip)) tip = i else if (dist(p, 0, i) < dist(p, 0, tip) - far * 0.03f) break }
    val reach = dist(p, 0, tip)
    if (n - tip < 4) return null
    val shaft = resample(p.copyOf((tip + 1) * 2), 48)
    if (pathLength(shaft) > reach * 1.35f) return null
    val straight = maxDeviation(shaft, 0, 47) < reach * 0.08f
    val body = if (straight) line(p[0], p[1], p[tip * 2], p[tip * 2 + 1]).points else fitBend(shaft)
    if (!straight && polygonError(shaft, body) > reach * 0.03f) return null
    val m = body.size / 2
    val tx = body[m * 2 - 2]; val ty = body[m * 2 - 1]
    // Direction at the tip, measured over the last stretch so a hook does not decide it.
    val back = (m * 3 / 4).coerceAtMost(m - 2)
    val heading = atan2((ty - body[back * 2 + 1]).toDouble(), (tx - body[back * 2]).toDouble())
    var left = 0.0; var right = 0.0; var leftSize = 0.0; var rightSize = 0.0
    for (i in tip until n) {
      val dx = p[i * 2] - tx.toDouble(); val dy = p[i * 2 + 1] - ty.toDouble()
      val size = hypot(dx, dy)
      if (size > reach * 0.65f) return null
      val behind = -(dx * cos(heading) + dy * sin(heading)); val side = -dx * sin(heading) + dy * cos(heading)
      if (behind < -reach * 0.12f) return null
      if (side > 0 && size > leftSize) { leftSize = size; left = atan2(side, behind) }
      if (side < 0 && size > rightSize) { rightSize = size; right = atan2(-side, behind) }
    }
    val size = (leftSize + rightSize) / 2
    if (minOf(leftSize, rightSize) < size * 0.4 || size < reach * 0.06 || minOf(left, right) < 0.15) return null
    val spread = ((left + right) / 2).coerceIn(0.4, 0.8)
    fun barb(way: Int) = floatArrayOf((tx - size * cos(heading + way * spread)).toFloat(), (ty - size * sin(heading + way * spread)).toFloat())
    return Shape(Shape.Kind.ARROW, body + densify(floatArrayOf(tx, ty) + barb(1) + floatArrayOf(tx, ty) + barb(-1)))
  }

  /** Least squares cubic Bezier between the two ends: clean arcs and gentle S bends. */
  private fun fitBend(p: FloatArray): FloatArray {
    val e = resample(p, 64)
    val n = e.size / 2
    val x0 = e[0]; val y0 = e[1]; val x3 = e[n * 2 - 2]; val y3 = e[n * 2 - 1]
    var aa = 0f; var ab = 0f; var bb = 0f
    var ax = 0f; var ay = 0f; var bx = 0f; var by = 0f
    for (i in 1 until n - 1) {
      val t = i / (n - 1f); val u = 1 - t
      val a = 3 * u * u * t; val b = 3 * u * t * t
      val rx = e[i * 2] - u * u * u * x0 - t * t * t * x3
      val ry = e[i * 2 + 1] - u * u * u * y0 - t * t * t * y3
      aa += a * a; ab += a * b; bb += b * b
      ax += a * rx; ay += a * ry; bx += b * rx; by += b * ry
    }
    val det = aa * bb - ab * ab
    val x1 = (ax * bb - bx * ab) / det; val y1 = (ay * bb - by * ab) / det
    val x2 = (bx * aa - ax * ab) / det; val y2 = (by * aa - ay * ab) / det
    return densify(FloatArray(130) {
      val t = (it / 2) / 64f; val u = 1 - t
      val a = 3 * u * u * t; val b = 3 * u * t * t
      if (it % 2 == 0) u * u * u * x0 + a * x1 + b * x2 + t * t * t * x3 else u * u * u * y0 + a * y1 + b * y2 + t * t * t * y3
    })
  }

  private fun smoothCurve(p: FloatArray): FloatArray {
    return densify(smoothed(resample(p, 64)))
  }

  /**
   * Sharpest inward and outward bends of an evenly spaced ring, in radians. The few samples where
   * the pen started and stopped do not count: closed drawings rarely close neatly.
   */
  private fun bends(e: FloatArray): Pair<Double, Double> {
    var area = 0f
    for (i in 0 until RING) area += e[i * 2] * e[i * 2 + 3] - e[i * 2 + 2] * e[i * 2 + 1]
    val turns = (9..RING - 9).map { i ->
      val ux = e[i * 2] - e[i * 2 - 10]; val uy = e[i * 2 + 1] - e[i * 2 - 9]
      val vx = e[i * 2 + 10] - e[i * 2]; val vy = e[i * 2 + 11] - e[i * 2 + 1]
      atan2((ux * vy - uy * vx).toDouble(), (ux * vx + uy * vy).toDouble()) * if (area > 0) 1 else -1
    }
    return -turns.min() to turns.max()
  }

  /** Where an evenly spaced ring turns by more than [sharp] radians. */
  private fun cusps(e: FloatArray, sharp: Double): List<Int> {
    val turns = DoubleArray(RING) { PI - angleAt(e, (it + RING - 5) % RING, it, (it + 5) % RING) }
    return (0 until RING).filter { i -> turns[i] > sharp && (1..5).all { turns[i] >= turns[(i + it) % RING] && turns[i] > turns[(i - it + RING) % RING] } }
  }

  /** Calms a closed drawing without rounding off its sharp [corners]. */
  private fun smoothRing(e: FloatArray, corners: List<Int>): FloatArray {
    val n = RING
    // With no corner to start from, run past the seam so it is smoothed like the rest.
    val lap = 24
    if (corners.isEmpty()) {
      val m = n + 2 * lap + 1
      val s = smoothed(FloatArray(m * 2) { e[(it / 2 - lap + n) % n * 2 + it % 2] })
      val ring = s.copyOfRange(lap * 2, (lap + n) * 2)
      return densify(ring + floatArrayOf(ring[0], ring[1]))
    }
    var out = FloatArray(0)
    for ((k, from) in corners.withIndex()) {
      val to = if (k + 1 < corners.size) corners[k + 1] else corners[0] + n
      out += smoothed(FloatArray((to - from + 1) * 2) { e[(from + it / 2) % n * 2 + it % 2] })
    }
    return densify(out)
  }

  /** Averages out jitter between neighbours, which would otherwise look like bending. */
  private fun calmed(e: FloatArray) = FloatArray(e.size) {
    if (it < 4 || it >= e.size - 4) e[it] else (e[it - 4] + e[it - 2] + e[it] + e[it + 2] + e[it + 4]) / 5
  }

  /** Gaussian smoothing of x,y pairs that leaves both ends in place. */
  private fun smoothed(p: FloatArray): FloatArray {
    val n = p.size / 2
    val s = StrokeBuilder.smooth(FloatArray(n * STRIDE) { if (it % STRIDE < 2) p[it / STRIDE * 2 + it % STRIDE] else 0f }, n, 0.5f)
    return FloatArray(n * 2) { s[it / 2 * STRIDE + it % 2] }
  }

  private class Ellipse(val cx: Double, val cy: Double, val a: Double, val b: Double, val tilt: Double) {
    fun points(): FloatArray {
      val n = (((a + b) * PI) / 2.0).toInt().coerceIn(32, 160)
      return FloatArray((n + 1) * 2) {
        val t = 2 * PI * (it / 2 % n) / n
        val x = a * cos(t); val y = b * sin(t)
        (if (it % 2 == 0) cx + x * cos(tilt) - y * sin(tilt) else cy + x * sin(tilt) + y * cos(tilt)).toFloat()
      }
    }
  }

  /** Axes from the spread of evenly spaced samples; a hoop's variance along an axis is radius²/2. */
  private fun fitEllipse(p: FloatArray): Ellipse {
    val e = resample(p, 96)
    val n = e.size / 2
    var cx = 0.0; var cy = 0.0
    for (i in 0 until n) { cx += e[i * 2]; cy += e[i * 2 + 1] }
    cx /= n; cy /= n
    var xx = 0.0; var yy = 0.0; var xy = 0.0
    for (i in 0 until n) {
      val dx = e[i * 2] - cx; val dy = e[i * 2 + 1] - cy
      xx += dx * dx; yy += dy * dy; xy += dx * dy
    }
    var tilt = 0.5 * atan2(2 * xy, xx - yy)
    // Extents along the axes are steadier than variance for flat ellipses.
    fun extents(angle: Double): DoubleArray {
      var u0 = 1e9; var u1 = -1e9; var v0 = 1e9; var v1 = -1e9
      for (i in 0 until n) {
        val dx = e[i * 2] - cx; val dy = e[i * 2 + 1] - cy
        val u = dx * cos(angle) + dy * sin(angle); val v = -dx * sin(angle) + dy * cos(angle)
        u0 = minOf(u0, u); u1 = maxOf(u1, u); v0 = minOf(v0, v); v1 = maxOf(v1, v)
      }
      return doubleArrayOf(u0, u1, v0, v1)
    }
    var x = extents(tilt)
    var a = (x[1] - x[0]) / 2; var b = (x[3] - x[2]) / 2
    val quarter = Math.round(tilt / (PI / 2)) * (PI / 2)
    if (abs(a - b) < max(a, b) * 0.14) {
      a = (a + b) / 2; b = a
    } else if (abs(tilt - quarter) < Math.toRadians(12.0)) {
      tilt = quarter
      x = extents(tilt)
      a = (x[1] - x[0]) / 2; b = (x[3] - x[2]) / 2
    }
    val mu = (x[0] + x[1]) / 2; val mv = (x[2] + x[3]) / 2
    return Ellipse(cx + mu * cos(tilt) - mv * sin(tilt), cy + mu * sin(tilt) + mv * cos(tilt), a, b, tilt)
  }

  /** Mean distance from the drawing to the outline [poly]. */
  fun polygonError(p: FloatArray, poly: FloatArray, samples: Int = 64): Float {
    val s = resample(p, samples)
    var sum = 0f
    for (i in 0 until s.size / 2) {
      var best = Float.MAX_VALUE
      for (j in 1 until poly.size / 2) {
        best = minOf(best, pointSegment(s[i * 2], s[i * 2 + 1], poly[j * 2 - 2], poly[j * 2 - 1], poly[j * 2], poly[j * 2 + 1]))
      }
      sum += best
    }
    return sum / (s.size / 2)
  }

  /** Corners of a closed ring, starting from the point farthest from its start so the seam is not a corner. */
  private fun closedCorners(ring: FloatArray, tolerance: Float): FloatArray {
    val n = ring.size / 2 - 1
    var far = 0; var best = 0f
    for (i in 0 until n) { val d = dist(ring, 0, i); if (d > best) { best = d; far = i } }
    val rotated = FloatArray((n + 1) * 2) { ring[((it / 2 + far) % n) * 2 + it % 2] }
    val s = simplify(rotated, tolerance)
    return s.copyOf(s.size - 2)
  }

  private fun mergeCorners(c: FloatArray, minGap: Float): FloatArray {
    val out = ArrayList<Float>()
    for (i in 0 until c.size / 2) {
      val x = c[i * 2]; val y = c[i * 2 + 1]
      val m = out.size
      if (m >= 2 && hypot(out[m - 2] - x, out[m - 1] - y) < minGap) {
        out[m - 2] = (out[m - 2] + x) / 2; out[m - 1] = (out[m - 1] + y) / 2
      } else { out.add(x); out.add(y) }
    }
    val m = out.size
    if (m > 6 && hypot(out[0] - out[m - 2], out[1] - out[m - 1]) < minGap) {
      out[0] = (out[0] + out[m - 2]) / 2; out[1] = (out[1] + out[m - 1]) / 2
      out.removeAt(m - 1); out.removeAt(m - 2)
    }
    // Nearly straight "corners" are wobble, not corners.
    var i = 1
    while (out.size > 6 && i < out.size / 2 - 1) {
      if (angleAt(out.toFloatArray(), i - 1, i, i + 1) > PI * 0.89) { out.removeAt(i * 2 + 1); out.removeAt(i * 2) } else i++
    }
    return out.toFloatArray()
  }

  /** Ramer-Douglas-Peucker. */
  fun simplify(p: FloatArray, tolerance: Float): FloatArray {
    val n = p.size / 2
    val keep = BooleanArray(n)
    keep[0] = true; keep[n - 1] = true
    val stack = ArrayDeque<IntArray>()
    stack.add(intArrayOf(0, n - 1))
    while (stack.isNotEmpty()) {
      val (a, b) = stack.removeLast()
      var worst = -1; var d = tolerance
      for (i in a + 1 until b) {
        val e = pointSegment(p[i * 2], p[i * 2 + 1], p[a * 2], p[a * 2 + 1], p[b * 2], p[b * 2 + 1])
        if (e > d) { d = e; worst = i }
      }
      if (worst >= 0) { keep[worst] = true; stack.add(intArrayOf(a, worst)); stack.add(intArrayOf(worst, b)) }
    }
    val out = ArrayList<Float>()
    for (i in 0 until n) if (keep[i]) { out.add(p[i * 2]); out.add(p[i * 2 + 1]) }
    return out.toFloatArray()
  }

  private fun resample(p: FloatArray, count: Int): FloatArray {
    val n = p.size / 2
    val step = pathLength(p) / (count - 1)
    val out = FloatArray(count * 2)
    out[0] = p[0]; out[1] = p[1]
    var filled = 1; var travelled = 0f
    for (i in 1 until n) {
      val d = dist(p, i - 1, i)
      while (filled < count && d > 0 && travelled + d >= step * filled) {
        val t = (step * filled - travelled) / d
        out[filled * 2] = p[i * 2 - 2] + (p[i * 2] - p[i * 2 - 2]) * t
        out[filled * 2 + 1] = p[i * 2 - 1] + (p[i * 2 + 1] - p[i * 2 - 1]) * t
        filled++
      }
      travelled += d
    }
    while (filled < count) { out[filled * 2] = p[2 * n - 2]; out[filled * 2 + 1] = p[2 * n - 1]; filled++ }
    return out
  }

  /** Adds points along long edges so the eraser can cut shapes anywhere. */
  private fun densify(c: FloatArray, step: Float = 3f): FloatArray {
    val out = ArrayList<Float>()
    out.add(c[0]); out.add(c[1])
    for (i in 1 until c.size / 2) {
      val parts = max(1, (dist(c, i - 1, i) / step).toInt())
      for (k in 1..parts) {
        val t = k.toFloat() / parts
        out.add(c[i * 2 - 2] + (c[i * 2] - c[i * 2 - 2]) * t)
        out.add(c[i * 2 - 1] + (c[i * 2 + 1] - c[i * 2 - 1]) * t)
      }
    }
    return out.toFloatArray()
  }

  private fun angleAt(c: FloatArray, a: Int, b: Int, d: Int): Double {
    val ux = (c[a * 2] - c[b * 2]).toDouble(); val uy = (c[a * 2 + 1] - c[b * 2 + 1]).toDouble()
    val vx = (c[d * 2] - c[b * 2]).toDouble(); val vy = (c[d * 2 + 1] - c[b * 2 + 1]).toDouble()
    val len = hypot(ux, uy) * hypot(vx, vy)
    return if (len < 1e-9) PI else acos(((ux * vx + uy * vy) / len).coerceIn(-1.0, 1.0))
  }

  private fun maxDeviation(p: FloatArray, a: Int, b: Int): Float {
    var d = 0f
    for (i in a + 1 until b) d = max(d, pointSegment(p[i * 2], p[i * 2 + 1], p[a * 2], p[a * 2 + 1], p[b * 2], p[b * 2 + 1]))
    return d
  }

  private fun pointSegment(px: Float, py: Float, ax: Float, ay: Float, bx: Float, by: Float): Float {
    val dx = bx - ax; val dy = by - ay
    val l = dx * dx + dy * dy
    val t = if (l < 1e-9f) 0f else (((px - ax) * dx + (py - ay) * dy) / l).coerceIn(0f, 1f)
    return hypot(ax + dx * t - px, ay + dy * t - py)
  }

  private fun dist(p: FloatArray, a: Int, b: Int) = hypot(p[a * 2] - p[b * 2], p[a * 2 + 1] - p[b * 2 + 1])

  private fun pathLength(p: FloatArray): Float {
    var d = 0f
    for (i in 1 until p.size / 2) d += dist(p, i - 1, i)
    return d
  }
}
