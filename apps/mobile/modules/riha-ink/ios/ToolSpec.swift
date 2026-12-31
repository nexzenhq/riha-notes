import ExpoModulesCore

/// The active tool and its settings, sent from JS whenever the toolbar changes.
/// Mirrors ToolSpec.kt.
struct ToolSpec: Record {
  /// pen, highlighter, eraser, shape, lasso, picture, text, laser or hand.
  @Field var type = "hand"
  /// fountain, ball, brush or pencil.
  @Field var pen = "ball"
  /// Signed ARGB.
  @Field var color = -0x1000000
  /// Points.
  @Field var width: Double = 1.4
  @Field var stabilization: Double = 0.3
  @Field var pressure: Double = 0.5
  @Field var tip: Double = 0.4
  /// Hold still at the end of a stroke to turn it into a clean shape.
  @Field var holdForShape = true
  @Field var straight = false
  /// precision, standard or stroke.
  @Field var eraser = "standard"
  /// Eraser diameter on screen, in view points.
  @Field var eraserSize: Double = 24
  @Field var highlighterOnly = false
  @Field var fillShapes = false
  /// Joins straight lines to stroke ends nearby.
  @Field var snapEnds = false
  @Field var lassoInk = true
  @Field var lassoPictures = true
  @Field var lassoText = true
  @Field var laserTrail = true
  @Field var font = 0
  @Field var fontSize: Double = 16
  @Field var bold = false
  @Field var italic = false
  @Field var align = 0
  @Field var textBackground = 0

  var textStyle: TextStyle {
    TextStyle(
      color: Int32(truncatingIfNeeded: color), size: Float(fontSize), font: Int32(font), bold: bold, italic: italic,
      align: Int32(align), background: Int32(truncatingIfNeeded: textBackground)
    )
  }

  var penSpec: PenSpec {
    let kind: Pen = switch (type, pen) {
    case ("highlighter", _): .highlighter
    case ("shape", _), (_, "ball"): .ball
    case (_, "brush"): .brush
    case (_, "pencil"): .pencil
    default: .fountain
    }
    return PenSpec(
      pen: kind, color: Int32(truncatingIfNeeded: color), width: Float(width), stabilization: Float(stabilization),
      pressureSensitivity: Float(pressure), tipSharpness: Float(tip)
    )
  }
}

/// Where the top left corner of the view is on a page, in points.
struct Position: Record {
  @Field var x: Double = 0
  @Field var y: Double = 0
  @Field var zoom: Double = 1
}

/// `PageSpec` as JS sends it.
struct PageRecord: Record {
  @Field var id = ""
  @Field var width: Double = 595
  @Field var height: Double = 842
  @Field var paper = "blank"
  @Field var color = -1
  @Field var file: String?
  @Field var filePage = -1

  var spec: PageSpec {
    PageSpec(
      id: id, width: width, height: height, paper: paper, color: Int32(truncatingIfNeeded: color), file: file, filePage: filePage
    )
  }
}
