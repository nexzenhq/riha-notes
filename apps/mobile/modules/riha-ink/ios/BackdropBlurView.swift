import ExpoModulesCore
import UIKit

/// Shows the app behind a menu, out of focus.
final class BackdropBlurView: ExpoView {
  private let blur = UIVisualEffectView(effect: nil)
  private var animator: UIViewPropertyAnimator?

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    clipsToBounds = true
    // The light and dark blurs differ in strength. Always the same one, as the menu brings its own colour.
    blur.overrideUserInterfaceStyle = .light
    addSubview(blur)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    blur.frame = bounds
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    animator?.stopAnimation(true)
    animator = nil
    blur.effect = nil
    // While the menu is being opened iOS skips animations, and the blur would jump to full strength.
    DispatchQueue.main.async { [weak self] in self?.start() }
  }

  /// The system's blur is 30 points strong. Stopping on the way there gives the 7.7 of the design.
  private func start() {
    guard window != nil, animator == nil else { return }
    let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) { [blur] in blur.effect = UIBlurEffect(style: .regular) }
    animator.pausesOnCompletion = true
    animator.fractionComplete = 7.7 / 30
    self.animator = animator
    // The first view blurs, the others tint what is behind the menu.
    blur.subviews.dropFirst().forEach { $0.isHidden = true }
  }

  deinit { animator?.stopAnimation(true) }
}
