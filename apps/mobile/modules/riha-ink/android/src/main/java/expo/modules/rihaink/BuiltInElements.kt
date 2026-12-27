package expo.modules.rihaink

import android.graphics.Color
import android.graphics.Matrix
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** A small starter set of stickers, drawn from the same strokes as handwriting. */
object BuiltInElements {
  private val INK = Color.rgb(47, 52, 64)

  val all: Map<String, List<Item>> by lazy {
    linkedMapOf(
      "note-butter" to listOf(card(0xFFFFE9A6.toInt())),
      "note-blush" to listOf(card(0xFFFFD3CB.toInt())),
      "note-mint" to listOf(card(0xFFCDEBD9.toInt())),
      "note-sky" to listOf(card(0xFFCFE3F7.toInt())),
      "arrow" to listOf(line(INK, 2.4f, 0f, 30f, 110f, 30f), line(INK, 2.4f, 92f, 14f, 110f, 30f, 92f, 46f)),
      "check" to listOf(line(0xFF3C9A6B.toInt(), 6f, 0f, 26f, 18f, 44f, 54f, 0f)),
      "cross" to listOf(line(0xFFD9573F.toInt(), 6f, 0f, 0f, 42f, 42f), line(0xFFD9573F.toInt(), 6f, 42f, 0f, 0f, 42f)),
      "star" to listOf(star()),
      "heart" to listOf(heart()),
      "tab-coral" to listOf(tab(0xFFE98A76.toInt())),
      "tab-teal" to listOf(tab(0xFF6DB7AE.toInt())),
      "todo" to (0..2).map { todoRow(it * 24f) }.flatten(),
    )
  }

  private fun stroke(color: Int, width: Float, fill: Int, xy: FloatArray) =
    Stroke(Pen.BALL, color, FloatArray(xy.size / 2 * STRIDE) {
      when (it % STRIDE) { 0 -> xy[it / STRIDE * 2]; 1 -> xy[it / STRIDE * 2 + 1]; 2 -> width; else -> 0f }
    }, shape = true, fill = fill)

  private fun line(color: Int, width: Float, vararg xy: Float) = stroke(color, width, 0, xy)

  private fun card(color: Int) = stroke(color, 2f, color, floatArrayOf(0f, 0f, 150f, 0f, 150f, 128f, 128f, 150f, 0f, 150f, 0f, 0f))

  private fun tab(color: Int) = stroke(color, 1f, color, floatArrayOf(0f, 0f, 74f, 0f, 86f, 13f, 74f, 26f, 0f, 26f, 0f, 0f))

  private fun star(): Stroke {
    val xy = FloatArray(22) {
      val k = it / 2 % 10
      val r = if (k % 2 == 0) 30f else 14f
      val a = -PI / 2 + k * PI / 5
      (if (it % 2 == 0) 30 + r * cos(a) else 30 + r * sin(a)).toFloat()
    }
    return stroke(0xFFE5A823.toInt(), 2f, 0xFFFFD15C.toInt(), xy)
  }

  private fun heart(): Stroke {
    val n = 48
    val xy = FloatArray((n + 1) * 2) {
      val t = 2 * PI * (it / 2 % n) / n
      val s = sin(t)
      (if (it % 2 == 0) 30 + 28 * s * s * s else 28 - (22 * cos(t) - 8.5 * cos(2 * t) - 3.5 * cos(3 * t) - 1.5 * cos(4 * t))).toFloat()
    }
    return stroke(0xFFD0526A.toInt(), 2f, 0xFFF08A9B.toInt(), xy)
  }

  private fun todoRow(y: Float): List<Item> = listOf(
    line(INK, 1.4f, 0f, y, 14f, y, 14f, y + 14f, 0f, y + 14f, 0f, y),
    line(Color.rgb(170, 176, 188), 1f, 24f, y + 14f, 170f, y + 14f),
  )

  fun fresh(id: String): List<Item> = all[id].orEmpty().map { it.transformed(Matrix()) }
}
