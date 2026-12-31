import CoreGraphics
import Foundation

/// Graphite is drawn in two passes through the same paper grain: the whole line lightly, then a
/// darker core. Pressing harder widens the core much more than the line. Each pass is one path, so
/// a stroke never darkens where it overlaps itself, but a second stroke on top does.
/// A port of Pencil.kt; keep them alike.
enum Pencil {
  /// Opacity of the light pass. Alone it is what a very soft stroke looks like.
  static let lineAlpha = 0.4
  /// Opacity of the core pass.
  static let coreAlpha = 0.75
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

  // MARK: - Grain

  /// Texels along one side of the square, repeating tile.
  static let tile = 128
  /// Side of the tile in page points. A texel is about one pixel at normal zoom.
  static let tileSize: CGFloat = 32

  /// One place of the repeating tile on the page.
  struct Cell: Hashable {
    let row: Int, column: Int
    var frame: CGRect { CGRect(x: CGFloat(column) * tileSize, y: CGFloat(row) * tileSize, width: tileSize, height: tileSize) }
  }

  /// The tiles that cover `area` of a page. Live and finished ink both use these, so their grain lines up.
  static func cells(over area: CGRect) -> [Cell] {
    if area.isNull || area.isInfinite { return [] }
    let rows = Int(floor(area.minY / tileSize))...Int(floor(area.maxY / tileSize))
    let columns = Int(floor(area.minX / tileSize))...Int(floor(area.maxX / tileSize))
    return rows.flatMap { row in columns.map { Cell(row: row, column: $0) } }
  }

  /// Opacity in the paper's hollows, where graphite barely reaches.
  private static let hollow: Float = 0.2

  /// Opacity of every texel: fine speckle over a tooth four times as coarse. Its edges join up.
  static let grain: [UInt8] = {
    var random = KotlinRandom(seed: 7)
    let coarse = tile / 4
    let fine = (0..<tile * tile).map { _ in random.nextFloat() }
    let tooth = (0..<coarse * coarse).map { _ in random.nextFloat() }
    return (0..<tile * tile).map { i in
      let x = i % tile, y = i / tile
      let right = (x + 1) % tile, below = (y + 1) % tile
      let speckle = (fine[i] + fine[y * tile + right] + fine[below * tile + x] + fine[below * tile + right]) / 4
      let cx = x / 4, cy = y / 4
      let nx = (cx + 1) % coarse, ny = (cy + 1) % coarse
      let tx = Float(x % 4) / 4, ty = Float(y % 4) / 4
      let top = tooth[cy * coarse + cx] * (1 - tx) + tooth[cy * coarse + nx] * tx
      let bottom = tooth[ny * coarse + cx] * (1 - tx) + tooth[ny * coarse + nx] * tx
      let height = speckle * 0.72 + (top * (1 - ty) + bottom * ty) * 0.28
      let covered = min(max((height - 0.27) / 0.45, 0), 1)
      return UInt8(255 * (hollow + (1 - hollow) * covered * covered * (3 - 2 * covered)))
    }
  }()

  /// Average opacity of the grain, for places that cannot draw it.
  static let flat = Double(grain.reduce(0) { $0 + Int($1) }) / Double(255 * grain.count)

  private static var images: [Int32: CGImage] = [:]
  private static let lock = NSLock()

  /// The tile in one colour. Its place is fixed to the page, so ink looks the same live, cached and zoomed.
  static func image(_ color: Int32) -> CGImage? {
    lock.lock()
    defer { lock.unlock() }
    if let image = images[color] { return image }
    let alpha = Int((color >> 24) & 255)
    var pixels = [UInt8]()
    pixels.reserveCapacity(grain.count * 4)
    for texel in grain {
      let a = Int(texel) * alpha / 255
      for shift: Int32 in [16, 8, 0] { pixels.append(UInt8(Int((color >> shift) & 255) * a / 255)) }
      pixels.append(UInt8(a))
    }
    guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
    let image = CGImage(
      width: tile, height: tile, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: tile * 4, space: space,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil,
      shouldInterpolate: true, intent: .defaultIntent
    )
    // Someone trying every colour of the picker should not fill the memory.
    if images.count > 24 { images = [:] }
    images[color] = image
    return image
  }
}

/// `kotlin.random.Random`, so the grain is the same on every device.
struct KotlinRandom {
  private var x: UInt32, y: UInt32, z: UInt32 = 0, w: UInt32 = 0, v: UInt32, addend: UInt32

  init(seed: Int32) {
    x = UInt32(bitPattern: seed)
    y = UInt32(bitPattern: seed >> 31)
    v = ~x
    addend = (x << 10) ^ (y >> 4)
    for _ in 0..<64 { _ = next() }
  }

  private mutating func next() -> UInt32 {
    var t = x
    t ^= t >> 2
    x = y
    y = z
    z = w
    w = v
    t = (t ^ (t << 1)) ^ v ^ (v << 4)
    v = t
    addend &+= 362_437
    return t &+ addend
  }

  mutating func nextFloat() -> Float { Float(next() >> 8) / Float(1 << 24) }
}
