package expo.modules.rihaink

import expo.modules.kotlin.records.Field
import expo.modules.kotlin.records.Record

/** The active tool and its settings, sent from JS whenever the toolbar changes. */
class ToolSpec : Record {
  /** pen, highlighter, eraser, shape, lasso, picture, text, laser or hand. */
  @Field val type: String = "hand"
  /** fountain, ball, brush or pencil. */
  @Field val pen: String = "ball"
  @Field val color: Int = -0x1000000
  /** Points. */
  @Field val width: Float = 1.4f
  @Field val stabilization: Float = 0.3f
  @Field val pressure: Float = 0.5f
  @Field val tip: Float = 0.4f
  /** Hold still at the end of a stroke to turn it into a clean shape. */
  @Field val holdForShape: Boolean = true
  @Field val straight: Boolean = false
  /** precision, standard or stroke. */
  @Field val eraser: String = "standard"
  /** Eraser diameter on screen, in dp. */
  @Field val eraserSize: Float = 24f
  @Field val highlighterOnly: Boolean = false
  @Field val fillShapes: Boolean = false
  /** Joins straight lines to stroke ends nearby. */
  @Field val snapEnds: Boolean = false
  @Field val lassoInk: Boolean = true
  @Field val lassoPictures: Boolean = true
  @Field val lassoText: Boolean = true
  @Field val laserTrail: Boolean = true
  @Field val font: Int = 0
  @Field val fontSize: Float = 16f
  @Field val bold: Boolean = false
  @Field val italic: Boolean = false
  @Field val align: Int = 0
  @Field val textBackground: Int = 0

  val penSpec get() = PenSpec(
    pen = when {
      type == "highlighter" -> Pen.HIGHLIGHTER
      type == "shape" || pen == "ball" -> Pen.BALL
      pen == "brush" -> Pen.BRUSH
      pen == "pencil" -> Pen.PENCIL
      else -> Pen.FOUNTAIN
    },
    color = color, width = width, stabilization = stabilization, pressureSensitivity = pressure, tipSharpness = tip,
  )

  val textStyle get() = TextStyle(color, fontSize, font, bold, italic, align, textBackground)
}

/** Where the top left corner of the screen is on a page, in points. */
class Position : Record {
  @Field val x: Float = 0f
  @Field val y: Float = 0f
  @Field val zoom: Float = 1f
}

class Highlight : Record {
  @Field val pageId: String = ""
  @Field val x: Float = 0f
  @Field val y: Float = 0f
  @Field val width: Float = 0f
  @Field val height: Float = 0f
}
