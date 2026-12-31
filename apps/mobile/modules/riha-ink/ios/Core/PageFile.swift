import Foundation

struct PageFileError: Error { let message: String }

/// The page file format, byte for byte the one in PageStore.kt. Numbers are big-endian, as Java writes them.
enum PageFile {
  /// "RUNE", from the app's first name. Saved pages start with it, so it stays.
  private static let magic: Int32 = 0x5255_4E45
  /// Version 2 added the pencil. Pages without one are still written as 1, so older apps can open them.
  private static let version: Int32 = 2

  static func encode(_ items: [Item]) -> Data {
    var out = Data()
    func write<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.bigEndian) { out.append(contentsOf: $0) } }
    write(magic)
    write(items.contains { ($0 as? Stroke)?.pen == .pencil } ? version : 1)
    write(Int32(items.count))
    for item in items {
      if let foreign = item as? ForeignItem { out.append(foreign.bytes) }
      guard let stroke = item as? Stroke else { continue }
      write(UInt8(0)); write(stroke.pen.rawValue); write(stroke.color)
      write(UInt8(stroke.shape ? 1 : 0)); write(stroke.fill); write(Int32(stroke.pts.count))
      stroke.pts.forEach { write($0.bitPattern) }
      if stroke.pen == .pencil { write(stroke.nib.bitPattern) }
    }
    return out
  }

  static func decode(_ data: Data) throws -> [Item] {
    var reader = Reader(data: data)
    guard try reader.int() == magic else { throw PageFileError(message: "Not a page file") }
    guard try reader.int() <= version else {
      throw PageFileError(message: "Page was saved by a newer version of the app")
    }
    let count = try reader.int()
    var items: [Item] = []
    for _ in 0..<max(count, 0) { items.append(try item(&reader)) }
    return items
  }

  private static func item(_ reader: inout Reader) throws -> Item {
    let start = reader.position
    let kind = try reader.byte()
    switch kind {
    case 0:
      guard let pen = Pen(rawValue: try reader.byte()) else { throw PageFileError(message: "Unknown pen") }
      let color = try reader.int(), shape = try reader.byte() != 0, fill = try reader.int()
      let pts = try reader.floats(Int(try reader.int()))
      return Stroke(pen: pen, color: color, pts: pts, shape: shape, fill: fill, nib: pen == .pencil ? try reader.floats(1)[0] : 0)
    case 1:
      // File name, aspect, 9 matrix values.
      let name = Int(try reader.byte()) << 8 | Int(try reader.byte())
      try reader.skip(name + 4 + 36)
    case 2:
      // Text, then colour, size, font, bold, italic, align, background, width, 9 matrix values.
      try reader.skip(Int(try reader.int()))
      try reader.skip(4 + 4 + 4 + 1 + 1 + 4 + 4 + 4 + 36)
    default: throw PageFileError(message: "Unknown item \(kind)")
    }
    return ForeignItem(bytes: reader.bytes(from: start))
  }

  private struct Reader {
    private let bytes: [UInt8]
    private(set) var position = 0

    init(data: Data) { bytes = [UInt8](data) }

    mutating func skip(_ count: Int) throws {
      guard count >= 0, count <= bytes.count - position else { throw PageFileError(message: "Page file ends too soon") }
      position += count
    }

    mutating func byte() throws -> UInt8 {
      try skip(1)
      return bytes[position - 1]
    }

    mutating func int() throws -> Int32 { Int32(bitPattern: try word()) }

    mutating func floats(_ count: Int) throws -> [Float] {
      // Checked before anything is reserved, so a damaged count cannot ask for gigabytes.
      guard count >= 0, count <= (bytes.count - position) / 4 else { throw PageFileError(message: "Page file ends too soon") }
      return try (0..<count).map { _ in Float(bitPattern: try word()) }
    }

    func bytes(from start: Int) -> Data { Data(bytes[start..<position]) }

    private mutating func word() throws -> UInt32 {
      try skip(4)
      return bytes[position - 4..<position].reduce(0) { $0 << 8 | UInt32($1) }
    }
  }
}
