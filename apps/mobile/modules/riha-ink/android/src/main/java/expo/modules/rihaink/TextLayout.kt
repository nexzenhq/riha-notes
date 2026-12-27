package expo.modules.rihaink

import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import kotlin.math.ceil

object TextLayout {
  /** Gap between typed text and the edge of its background, in points. */
  const val PADDING = 4f

  /** Order matches the font list in the text toolbar. */
  private val FAMILIES = arrayOf("sans-serif", "serif", "monospace", "casual", "cursive", "sans-serif-condensed")

  fun typeface(style: TextStyle): Typeface {
    val weight = (if (style.bold) Typeface.BOLD else 0) or (if (style.italic) Typeface.ITALIC else 0)
    return Typeface.create(FAMILIES.getOrElse(style.font) { FAMILIES[0] }, weight)
  }

  fun build(text: String, style: TextStyle, width: Float): StaticLayout {
    val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG or TextPaint.SUBPIXEL_TEXT_FLAG or TextPaint.LINEAR_TEXT_FLAG)
    paint.textSize = style.size
    paint.color = style.color
    paint.typeface = typeface(style)
    return StaticLayout.Builder.obtain(text, 0, text.length, paint, ceil(width).toInt().coerceAtLeast(1))
      .setAlignment(
        when (style.align) {
          1 -> Layout.Alignment.ALIGN_CENTER
          2 -> Layout.Alignment.ALIGN_OPPOSITE
          else -> Layout.Alignment.ALIGN_NORMAL
        },
      )
      .setIncludePad(false)
      .build()
  }
}
