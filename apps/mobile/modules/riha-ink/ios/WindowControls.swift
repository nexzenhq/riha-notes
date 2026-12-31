import UIKit

/// Measures how much of a header's left side is under the close, minimise and resize buttons that iPadOS draws
/// over a resized window. JS leaves that much room, see `WindowControlsSpace.tsx`.
@available(iOS 26.0, *)
final class WindowControls: UIView {
  private var changed: (CGFloat) -> Void = { _ in }
  private var width: CGFloat = 0

  static func watch(_ changed: @escaping (CGFloat) -> Void) {
    let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first { $0.rootViewController != nil } }
    for window in windows {
      window.subviews.forEach { ($0 as? WindowControls)?.removeFromSuperview() }
      WindowControls().attach(to: window, changed)
    }
  }

  /// Covers the window except for the buttons' side, so it is laid out again whenever either of them changes.
  private func attach(to window: UIWindow, _ changed: @escaping (CGFloat) -> Void) {
    self.changed = changed
    isHidden = true
    isUserInteractionEnabled = false
    translatesAutoresizingMaskIntoConstraints = false
    window.insertSubview(self, at: 0)
    NSLayoutConstraint.activate([
      leftAnchor.constraint(equalTo: window.layoutGuide(for: .safeArea(cornerAdaptation: .horizontal)).leftAnchor),
      rightAnchor.constraint(equalTo: window.rightAnchor),
      topAnchor.constraint(equalTo: window.topAnchor),
      bottomAnchor.constraint(equalTo: window.bottomAnchor),
    ])
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let window else { return }
    // A window that fills the screen hides the buttons, but UIKit still reports room for them.
    let full = window.bounds.size == window.screen.bounds.size
    let next = full ? 0 : max(0, frame.minX - window.safeAreaInsets.left)
    if next == width { return }
    width = next
    changed(next)
  }
}
