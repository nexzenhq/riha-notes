package expo.modules.rihaink

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Matrix
import android.graphics.Shader
import java.nio.ByteBuffer
import kotlin.math.pow
import kotlin.random.Random

/**
 * Graphite is drawn in two passes through the same paper grain: the whole line lightly, then a
 * darker core. Pressing harder widens the core much more than the line. Each pass is one path, so
 * a stroke never darkens where it overlaps itself, but a second stroke on top does.
 */
object Pencil {
  /** Opacity of the light pass. Alone it is what a very soft stroke looks like. */
  const val LINE_ALPHA = 0.4f
  /** Opacity of the core pass. */
  const val CORE_ALPHA = 0.75f

  /** How much pressure widens the line at full sensitivity. The brush gains about five times as much. */
  private const val WIDTH_GAIN = 0.7f
  /** How fast darkness follows width. Higher makes light strokes fainter and firm ones darker. */
  private const val DARKNESS_GAIN = 3f

  /** Line width against the chosen width. */
  fun widthRatio(pressure: Float, sensitivity: Float) = 1f + (pressure - 0.5f) * WIDTH_GAIN * sensitivity

  /** How much of the line the core fills, 0 to 1. Pressure is not saved, so it is read back from the width. */
  fun core(widthRatio: Float) = (0.5f + (widthRatio - 1f) * DARKNESS_GAIN).coerceIn(0f, 1f).pow(0.75f)

  // region Grain

  /** Texels along one side of the square, repeating tile. */
  const val TILE = 128
  /** Size of a texel in page points, about one pixel on a tablet at normal zoom. */
  private const val TEXEL = 0.25f
  /** Opacity in the paper's hollows, where graphite barely reaches. */
  private const val HOLLOW = 0.2f

  /** Opacity of every texel: fine speckle over a tooth four times as coarse. Its edges join up. */
  fun grain(): ByteArray {
    val random = Random(7)
    val coarse = TILE / 4
    val fine = FloatArray(TILE * TILE) { random.nextFloat() }
    val tooth = FloatArray(coarse * coarse) { random.nextFloat() }
    return ByteArray(TILE * TILE) {
      val x = it % TILE; val y = it / TILE
      val right = (x + 1) % TILE; val below = (y + 1) % TILE
      val speckle = (fine[it] + fine[y * TILE + right] + fine[below * TILE + x] + fine[below * TILE + right]) / 4
      val cx = x / 4; val cy = y / 4
      val nx = (cx + 1) % coarse; val ny = (cy + 1) % coarse
      val tx = x % 4 / 4f; val ty = y % 4 / 4f
      val top = tooth[cy * coarse + cx] * (1 - tx) + tooth[cy * coarse + nx] * tx
      val bottom = tooth[ny * coarse + cx] * (1 - tx) + tooth[ny * coarse + nx] * tx
      val height = speckle * 0.72f + (top * (1 - ty) + bottom * ty) * 0.28f
      val covered = ((height - 0.27f) / 0.45f).coerceIn(0f, 1f)
      (255 * (HOLLOW + (1 - HOLLOW) * covered * covered * (3 - 2 * covered))).toInt().toByte()
    }
  }

  private val tile by lazy(::grain)

  /** Average opacity of the grain, for places that cannot draw it. */
  val flat by lazy { tile.sumOf { it.toInt() and 255 } / (255f * tile.size) }

  /**
   * One 16 KB tile for the whole app. It holds opacity only, so the paint's colour tints it. Its
   * place is fixed to the page, so ink looks the same live, cached, clipped and zoomed.
   */
  val shader by lazy {
    val bitmap = Bitmap.createBitmap(TILE, TILE, Bitmap.Config.ALPHA_8)
    bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(tile))
    BitmapShader(bitmap, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT).apply {
      setLocalMatrix(Matrix().apply { setScale(TEXEL, TEXEL) })
    }
  }
  // endregion
}
