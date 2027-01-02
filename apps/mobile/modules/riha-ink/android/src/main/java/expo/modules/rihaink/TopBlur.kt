package expo.modules.rihaink

import android.graphics.BlendMode
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.RenderEffect
import android.graphics.RenderNode
import android.graphics.Shader
import android.graphics.drawable.Drawable
import android.os.Build
import androidx.annotation.RequiresApi
import kotlin.math.ceil

/** How strongly the app blurs what is behind its bars and menus, in dp. The same number as a blur in CSS and Figma. */
private const val BLUR = 7.7f

@RequiresApi(Build.VERSION_CODES.S)
internal fun blurEffect(density: Float): RenderEffect {
  // Android turns a radius into a sigma of 0.57735 * radius + 0.5.
  val radius = (BLUR * density - 0.5f) / 0.57735f
  return RenderEffect.createBlurEffect(radius, radius, Shader.TileMode.CLAMP)
}

/**
 * Blurs the top of the canvas, less and less on the way down. The canvas draws it itself, as only then does it keep up with
 * scrolling. The page is recorded once and the graphics chip replays it, so a stroke does not wait for it.
 */
@RequiresApi(Build.VERSION_CODES.S)
internal class TopBlur(height: Float, density: Float) {
  private val page = RenderNode("page")
  private val strip = ceil(height).toInt()
  private val blurred = RenderNode("top").apply {
    val fade = LinearGradient(0f, 0f, 0f, height, intArrayOf(Color.BLACK, Color.BLACK, Color.TRANSPARENT), null, Shader.TileMode.CLAMP)
    setRenderEffect(RenderEffect.createBlendModeEffect(blurEffect(density), RenderEffect.createShaderEffect(fade), BlendMode.DST_IN))
  }

  /** `behind` is what the page lies on. Without it the sides of the page would glow instead of blur. */
  fun draw(canvas: Canvas, width: Int, height: Int, behind: Drawable?, content: (Canvas) -> Unit) {
    page.setPosition(0, 0, width, height)
    content(page.beginRecording())
    page.endRecording()
    canvas.drawRenderNode(page)
    blurred.setPosition(0, 0, width, strip)
    blurred.beginRecording().apply { behind?.draw(this); drawRenderNode(page) }
    blurred.endRecording()
    canvas.drawRenderNode(blurred)
  }
}
