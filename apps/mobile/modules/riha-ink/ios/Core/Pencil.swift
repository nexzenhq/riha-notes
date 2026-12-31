import Foundation

/// Graphite is drawn in two passes: the whole line lightly, then a darker core. Pressing harder
/// widens the core much more than the line. The paper grain Android adds comes with the full port.
enum Pencil {
  /// Opacity of the light pass. Alone it is what a very soft stroke looks like.
  static let lineAlpha = 0.4
  /// Opacity of the core pass.
  static let coreAlpha = 0.75
  /// Average opacity of Android's grain, so strokes come out as dark as there.
  static let flat = 0.6

  private static let widthGain: Float = 0.7
  private static let darknessGain: Float = 3

  /// Line width against the chosen width.
  static func widthRatio(_ pressure: Float, _ sensitivity: Float) -> Float {
    1 + (pressure - 0.5) * widthGain * sensitivity
  }

  /// How much of the line the core fills, 0 to 1. Pressure is not saved, so it is read back from the width.
  static func core(_ widthRatio: Float) -> Float {
    pow(min(max(0.5 + (widthRatio - 1) * darknessGain, 0), 1), 0.75)
  }
}
