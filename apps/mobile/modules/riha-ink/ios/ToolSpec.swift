import ExpoModulesCore

/// The active tool and its settings, sent from JS whenever the toolbar changes.
/// Mirrors ToolSpec.kt, without the settings of tools the iPad does not have yet.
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
  @Field var straight = false
  /// precision, standard or stroke.
  @Field var eraser = "standard"
  /// Eraser diameter on screen, in view points.
  @Field var eraserSize: Double = 24
  @Field var highlighterOnly = false
  @Field var lassoInk = true
  @Field var laserTrail = true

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

  var spec: PageSpec {
    PageSpec(id: id, width: width, height: height, paper: paper, color: Int32(truncatingIfNeeded: color))
  }
}
