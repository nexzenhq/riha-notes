import ExpoModulesCore
import UIKit

/// Shows the app behind a menu or a header, out of focus.
final class BackdropBlurView: ExpoView {
  private let blur = UIVisualEffectView(effect: nil)
  private var animator: UIViewPropertyAnimator?
  private let fade = FadeView()

  /// Goes from blurred at the top to sharp at the bottom.
  var fades = false { didSet { blur.mask = fades ? fade : nil } }

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    clipsToBounds = true
    // The light and dark blurs differ in strength. Always the same one, as the menu brings its own colour.
    blur.overrideUserInterfaceStyle = .light
    addSubview(blur)
    // iOS finishes paused animations while the app is away, which would leave the blur at full strength.
    NotificationCenter.default.addObserver(self, selector: #selector(restart), name: UIApplication.willEnterForegroundNotification, object: nil)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    blur.frame = bounds
    fade.frame = bounds
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    restart()
  }

  @objc private func restart() {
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

private final class FadeView: UIView {
  override static var layerClass: AnyClass { CAGradientLayer.self }

  override init(frame: CGRect) {
    super.init(frame: frame)
    (layer as? CAGradientLayer)?.colors = [UIColor.black, .black, .clear].map(\.cgColor)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
