package expo.modules.rihaink

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/** Draws paper templates and notebook covers as vectors, so they stay sharp at any zoom. */
object Paper {
  private const val MM = PT_PER_MM

  /** From this many pixels per point on, a pattern looks the same at every scale. */
  const val FULL_SCALE = 1.5f

  /** [scale] is pixels per point: small previews get thicker lines so the pattern stays visible. */
  fun draw(c: Canvas, spec: PageSpec, scale: Float) {
    val w = spec.width; val h = spec.height
    val fill = Paint().apply { color = spec.color }
    c.drawRect(0f, 0f, w, h, fill)
    if (spec.paper.startsWith("cover-")) return cover(c, spec.paper.removePrefix("cover-"), spec.color, w, h)

    val dark = luminance(spec.color) < 0.4f
    val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = if (dark) 0x33FFFFFF else 0x40506A85
      strokeWidth = maxOf(0.6f, 0.9f / scale)
      style = Paint.Style.STROKE
    }
    val strong = Paint(line).apply { color = if (dark) 0x66FFFFFF else 0x80506A85.toInt(); strokeWidth = maxOf(0.9f, 1f / scale) }
    val label = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = strong.color; textSize = 9f }

    when (spec.paper) {
      "dotted" -> dots(c, w, h, 5 * MM, line)
      "squared" -> grid(c, w, h, 5 * MM, line)
      "squared-large" -> grid(c, w, h, 8 * MM, line)
      "ruled" -> rules(c, 0f, w, 28 * MM, h - 8 * MM, 7 * MM, line)
      "ruled-wide" -> rules(c, 0f, w, 28 * MM, h - 8 * MM, 9 * MM, line)
      "ruled-margin" -> {
        rules(c, 0f, w, 28 * MM, h - 8 * MM, 7 * MM, line)
        val margin = Paint(strong).apply { color = 0x80D9684F.toInt() }
        c.drawLine(28 * MM, 0f, 28 * MM, h, margin)
      }
      "cornell" -> {
        val top = 26 * MM; val foot = h - 52 * MM; val cue = w * 0.3f
        rules(c, cue, w, top + 7 * MM, foot - 1, 7 * MM, line)
        c.drawLine(0f, top, w, top, strong); c.drawLine(0f, foot, w, foot, strong); c.drawLine(cue, top, cue, foot, strong)
      }
      "checklist" -> {
        var y = 32 * MM
        while (y < h - 8 * MM) {
          c.drawLine(14 * MM, y, w - 12 * MM, y, line)
          c.drawRoundRect(14 * MM, y - 6 * MM, 18.5f * MM, y - 1.5f * MM, 2f, 2f, strong)
          y += 9 * MM
        }
      }
      "two-column" -> {
        rules(c, 10 * MM, w / 2 - 4 * MM, 28 * MM, h - 10 * MM, 7 * MM, line)
        rules(c, w / 2 + 4 * MM, w - 10 * MM, 28 * MM, h - 10 * MM, 7 * MM, line)
      }
      "weekly" -> weekly(c, w, h, line, strong, label)
      "monthly" -> monthly(c, w, h, strong, label)
      "daily" -> daily(c, w, h, line, strong, label)
      "music" -> {
        var y = 24 * MM
        while (y + 8 * MM < h - 10 * MM) {
          for (i in 0..4) c.drawLine(10 * MM, y + i * 2 * MM, w - 10 * MM, y + i * 2 * MM, strong)
          y += 21 * MM
        }
      }
    }
  }

  private fun rules(c: Canvas, x0: Float, x1: Float, from: Float, to: Float, step: Float, p: Paint) {
    var y = from
    while (y <= to) { c.drawLine(x0, y, x1, y, p); y += step }
  }

  private fun grid(c: Canvas, w: Float, h: Float, step: Float, p: Paint) {
    val ox = (w % step) / 2; val oy = (h % step) / 2
    var x = ox
    while (x <= w) { c.drawLine(x, 0f, x, h, p); x += step }
    rules(c, 0f, w, oy, h, step, p)
  }

  private fun dots(c: Canvas, w: Float, h: Float, step: Float, p: Paint) {
    val points = ArrayList<Float>()
    var y = (h % step) / 2
    while (y <= h) {
      var x = (w % step) / 2
      while (x <= w) { points.add(x); points.add(y); x += step }
      y += step
    }
    val dot = Paint(p).apply { strokeWidth = maxOf(1.5f, p.strokeWidth * 1.5f); strokeCap = Paint.Cap.ROUND; alpha = min(255, p.alpha * 2) }
    c.drawPoints(points.toFloatArray(), dot)
  }

  private fun weekly(c: Canvas, w: Float, h: Float, line: Paint, strong: Paint, label: Paint) {
    val days = arrayOf("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "Notes")
    val m = 12 * MM; val top = 26 * MM
    val cw = (w - m * 2) / 2; val ch = (h - top - m) / 4
    for (i in 0 until 8) {
      val x = m + (i % 2) * cw; val y = top + (i / 2) * ch
      c.drawRect(x, y, x + cw, y + ch, strong)
      c.drawText(days[i], x + 6, y + 13, label)
      rules(c, x + 6, x + cw - 6, y + 13 + 7 * MM, y + ch - 4, 7 * MM, line)
    }
  }

  private fun monthly(c: Canvas, w: Float, h: Float, strong: Paint, label: Paint) {
    val days = arrayOf("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
    val m = 12 * MM; val top = 34 * MM
    val cw = (w - m * 2) / 7; val ch = (h - top - m) / 6
    for (d in 0 until 7) c.drawText(days[d], m + d * cw + 4, top - 5, label)
    for (i in 0..7) c.drawLine(m + i * cw, top, m + i * cw, top + ch * 6, strong)
    for (i in 0..6) c.drawLine(m, top + i * ch, w - m, top + i * ch, strong)
  }

  private fun daily(c: Canvas, w: Float, h: Float, line: Paint, strong: Paint, label: Paint) {
    val m = 12 * MM; val top = 26 * MM; val split = w * 0.55f
    val rows = 17; val rh = (h - top - m) / rows
    for (i in 0 until rows) {
      val y = top + i * rh
      c.drawLine(m, y, split, y, line)
      c.drawText("%02d:00".format(6 + i), m, y + 12, label)
    }
    c.drawLine(m + 34, top, m + 34, h - m, strong)
    val x = split + 8 * MM; val mid = top + (h - top - m) * 0.45f
    c.drawText("To do", x, top + 10, label)
    var y = top + 10 + 8 * MM
    while (y < mid) {
      c.drawRoundRect(x, y - 4 * MM, x + 4 * MM, y, 2f, 2f, strong)
      c.drawLine(x + 6 * MM, y, w - m, y, line); y += 8 * MM
    }
    c.drawText("Notes", x, mid + 10, label)
    rules(c, x, w - m, mid + 10 + 7 * MM, h - m, 7 * MM, line)
  }

  /** Our own cover artwork: one motif drawn in tints of the chosen colour. */
  private fun cover(c: Canvas, motif: String, base: Int, w: Float, h: Float) {
    val light = mix(base, Color.WHITE, 0.22f); val lighter = mix(base, Color.WHITE, 0.45f); val deep = mix(base, Color.BLACK, 0.18f)
    val p = Paint(Paint.ANTI_ALIAS_FLAG)
    c.save(); c.clipRect(0f, 0f, w, h)
    when (motif) {
      "hills" -> for (i in 0..4) {
        p.color = mix(light, deep, i / 4f)
        val y = h * (0.45f + i * 0.12f); val a = h * 0.05f
        val path = Path().apply {
          moveTo(0f, y)
          val shift = i * 1.3f
          for (s in 1..24) { val x = w * s / 24; lineTo(x, y + a * sin(shift + s * 0.38f)) }
          lineTo(w, h); lineTo(0f, h); close()
        }
        c.drawPath(path, p)
        if (i == 0) { p.color = lighter; c.drawCircle(w * 0.7f, h * 0.27f, w * 0.12f, p) }
      }
      "petals" -> {
        for ((n, spot) in listOf(0.3f to 0.3f, 0.74f to 0.55f, 0.32f to 0.8f).withIndex()) {
          val r = w * (0.21f - n * 0.025f); val cx = w * spot.first; val cy = h * spot.second
          for (k in 0 until 6) {
            p.color = if (k % 2 == 0) light else lighter
            c.save(); c.rotate(k * 60f + n * 20f, cx, cy)
            c.drawOval(cx - r * 0.27f, cy - r, cx + r * 0.27f, cy - r * 0.12f, p); c.restore()
          }
          p.color = deep; c.drawCircle(cx, cy, r * 0.17f, p)
        }
      }
      "terrazzo" -> {
        val random = java.util.Random(7)
        repeat(90) {
          p.color = arrayOf(light, lighter, deep)[random.nextInt(3)]
          val cx = random.nextFloat() * w; val cy = random.nextFloat() * h; val r = w * (0.012f + random.nextFloat() * 0.03f)
          val sides = 4 + random.nextInt(3); val turn = random.nextFloat() * 6f
          val path = Path()
          for (k in 0 until sides) {
            val a = turn + k * 2 * PI.toFloat() / sides; val rr = r * (0.65f + random.nextFloat() * 0.5f)
            if (k == 0) path.moveTo(cx + rr * cos(a), cy + rr * sin(a)) else path.lineTo(cx + rr * cos(a), cy + rr * sin(a))
          }
          path.close(); c.drawPath(path, p)
        }
      }
      "arches" -> {
        val s = w / 4
        for (row in 0..(h / s).toInt()) for (col in 0..3) for (k in 0..2) {
          p.color = arrayOf(light, base, deep)[k]
          val r = s / 2 * (1f - k * 0.3f); val cx = col * s + s / 2; val foot = (row + 1) * s
          c.drawPath(Path().apply {
            addArc(cx - r, foot - s / 2 - r, cx + r, foot - s / 2 + r, 180f, 180f)
            lineTo(cx + r, foot); lineTo(cx - r, foot); close()
          }, p)
        }
      }
      "stitch" -> {
        p.style = Paint.Style.STROKE; p.strokeWidth = w * 0.006f; p.color = lighter; p.strokeCap = Paint.Cap.ROUND
        p.pathEffect = android.graphics.DashPathEffect(floatArrayOf(w * 0.025f, w * 0.022f), 0f)
        val m = w * 0.07f
        c.drawRoundRect(RectF(m, m, w - m, h - m), w * 0.03f, w * 0.03f, p)
        p.pathEffect = null; p.style = Paint.Style.FILL; p.color = light
        c.drawRoundRect(RectF(w * 0.25f, h * 0.2f, w * 0.75f, h * 0.32f), 6f, 6f, p)
      }
      "bands" -> for (i in 0 until 5) {
        p.color = arrayOf(deep, base, light, lighter, light)[i]
        c.drawRect(0f, h * (0.55f + i * 0.05f), w, h * (0.6f + i * 0.05f), p)
      }
    }
    // Spine shade, so it reads as a bound book.
    p.reset(); p.color = 0x1F000000; c.drawRect(0f, 0f, w * 0.045f, h, p)
    p.color = 0x14FFFFFF; c.drawRect(w * 0.045f, 0f, w * 0.052f, h, p)
    c.restore()
  }

  fun luminance(c: Int) = (0.299f * Color.red(c) + 0.587f * Color.green(c) + 0.114f * Color.blue(c)) / 255f

  private fun mix(a: Int, b: Int, t: Float) = Color.rgb(
    (Color.red(a) + (Color.red(b) - Color.red(a)) * t).toInt(),
    (Color.green(a) + (Color.green(b) - Color.green(a)) * t).toInt(),
    (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * t).toInt(),
  )
}
