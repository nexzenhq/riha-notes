import UIKit

/// Runs a block on every frame until it returns false.
final class Motion {
  private var link: CADisplayLink?
  private var step: ((CFTimeInterval) -> Bool)?

  /// `step` gets the seconds since the last frame. Replaces what was running.
  func run(_ step: @escaping (CFTimeInterval) -> Bool) {
    stop()
    self.step = step
    let link = CADisplayLink(target: self, selector: #selector(frame))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    link.add(to: .main, forMode: .common)
    self.link = link
  }

  func stop() {
    link?.invalidate()
    link = nil
    step = nil
  }

  @objc private func frame(_ link: CADisplayLink) {
    if step?(link.targetTimestamp - link.timestamp) != true { stop() }
  }
}

/// How fast the fingers moved just before they lifted.
struct VelocityTracker {
  private var samples: [(time: TimeInterval, delta: CGPoint)] = []

  mutating func add(_ delta: CGPoint, at time: TimeInterval) {
    samples.append((time, delta))
    samples.removeAll { time - $0.time > 0.1 }
  }

  /// Points per second. Zero when the fingers rested before lifting.
  func velocity(at time: TimeInterval) -> CGPoint {
    let recent = samples.filter { time - $0.time < 0.1 }
    guard let first = recent.first, let last = recent.last, last.time - first.time > 0.005, time - last.time < 0.05 else { return .zero }
    let sum = recent.dropFirst().reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.delta.x, y: $0.y + $1.delta.y) }
    let seconds = last.time - first.time
    return CGPoint(x: sum.x / seconds, y: sum.y / seconds)
  }
}
