import ExpoModulesCore
import UIKit

/// Shows the app behind a menu, out of focus.
final class BackdropBlurView: ExpoView {
  private let blur = UIVisualEffectView(effect: nil)
  private var animator: UIViewPropertyAnimator?

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    clipsToBounds = true
    addSubview(blur)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    blur.frame = bounds
  }

  /// The system's blur is about 30 points strong. Stopping on the way there gives the 7.7 of the design.
  override func didMoveToWindow() {
    super.didMoveToWindow()
    animator?.stopAnimation(true)
    animator = nil
    blur.effect = nil
    if window == nil { return }
    let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) { [blur] in blur.effect = UIBlurEffect(style: .regular) }
    animator.pausesOnCompletion = true
    animator.fractionComplete = 7.7 / 30
    self.animator = animator
  }
}
