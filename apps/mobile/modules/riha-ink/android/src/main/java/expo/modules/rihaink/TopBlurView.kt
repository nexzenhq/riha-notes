package expo.modules.rihaink

import android.content.Context
import android.graphics.BlendMode
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.RenderEffect
import android.graphics.RenderNode
import android.graphics.Shader
import android.os.Build
import android.view.View
import androidx.annotation.RequiresApi
import expo.modules.kotlin.AppContext
import expo.modules.kotlin.views.ExpoView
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
 * Blurs the top of what is inside it, less and less on the way down, and keeps up while that scrolls. Nothing is drawn
 * again for it: the children are recorded once and the graphics chip replays them, so a stroke does not wait.
 * Before Android 12 there is no blur.
 */
class TopBlurView(context: Context, appContext: AppContext) : ExpoView(context, appContext) {
  private val page = RenderNode("page")
  private val blurred = RenderNode("top")

  /** Both in dp. `height` is 0 for none, and `fade` is how much of its bottom goes from blurred to sharp. */
  class Props { var height = 0f; var fade = 0f }
  val next = Props()
  private var blurHeight = 0f
  private var fade = 0f

  fun applyProps() {
    if (next.height == blurHeight && next.fade == fade) return
    blurHeight = next.height; fade = next.fade
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && blurHeight > 0) {
      val dp = resources.displayMetrics.density
      val mask = LinearGradient(0f, (blurHeight - fade) * dp, 0f, blurHeight * dp, Color.BLACK, Color.TRANSPARENT, Shader.TileMode.CLAMP)
      blurred.setRenderEffect(RenderEffect.createBlendModeEffect(blurEffect(dp), RenderEffect.createShaderEffect(mask), BlendMode.DST_IN))
    }
    invalidate()
  }

  private val blurs get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && blurHeight > 0

  // React Native places the children. The layout that Expo's views are based on would shrink them to nothing.
  override fun onMeasure(widthSpec: Int, heightSpec: Int) =
    setMeasuredDimension(MeasureSpec.getSize(widthSpec), MeasureSpec.getSize(heightSpec))
  override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) = Unit

  /** Something inside changed or scrolled. Android would redraw only that, and the blur would show the past. */
  override fun onDescendantInvalidated(child: View, target: View) {
    super.onDescendantInvalidated(child, target)
    if (blurs) invalidate()
  }

  override fun dispatchDraw(canvas: Canvas) {
    if (!blurs || !canvas.isHardwareAccelerated) return super.dispatchDraw(canvas)
    page.setPosition(0, 0, width, height)
    super.dispatchDraw(page.beginRecording())
    page.endRecording()
    canvas.drawRenderNode(page)
    blurred.setPosition(0, 0, width, ceil(blurHeight * resources.displayMetrics.density).toInt())
    // Without the background, the edges of what is inside would glow instead of blur.
    blurred.beginRecording().apply { background?.draw(this); drawRenderNode(page) }
    blurred.endRecording()
    canvas.drawRenderNode(blurred)
  }
}
