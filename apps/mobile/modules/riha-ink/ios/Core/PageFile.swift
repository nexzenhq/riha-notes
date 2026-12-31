import CoreGraphics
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
    func float(_ value: Float) { write(value.bitPattern) }
    func flag(_ value: Bool) { write(UInt8(value ? 1 : 0)) }
    /// The nine numbers of Android's Matrix, row by row.
    func matrix(_ m: CGAffineTransform) { [m.a, m.c, m.tx, m.b, m.d, m.ty, 0, 0, 1].forEach { float(Float($0)) } }
    write(magic)
    write(items.contains { ($0 as? Stroke)?.pen == .pencil } ? version : 1)
    write(Int32(items.count))
    for item in items {
      switch item {
      case let stroke as Stroke:
        write(UInt8(0)); write(stroke.pen.rawValue); write(stroke.color)
        flag(stroke.shape); write(stroke.fill); write(Int32(stroke.pts.count))
        stroke.pts.forEach(float)
        if stroke.pen == .pencil { float(stroke.nib) }
      case let picture as Picture:
        let name = Data(picture.file.utf8)
        write(UInt8(1)); write(UInt16(name.count)); out.append(name)
        float(picture.aspect); matrix(picture.matrix)
      case let box as TextBox:
        let text = Data(box.text.utf8), style = box.style
        write(UInt8(2)); write(Int32(text.count)); out.append(text)
        write(style.color); float(style.size); write(style.font); flag(style.bold); flag(style.italic)
        write(style.align); write(style.background)
        float(box.width); matrix(box.matrix)
      default: preconditionFailure("Unknown item")
      }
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
    let kind = try reader.byte()
    switch kind {
    case 0:
      guard let pen = Pen(rawValue: try reader.byte()) else { throw PageFileError(message: "Unknown pen") }
      let color = try reader.int(), shape = try reader.byte() != 0, fill = try reader.int()
      let pts = try reader.floats(Int(try reader.int()))
      return Stroke(pen: pen, color: color, pts: pts, shape: shape, fill: fill, nib: pen == .pencil ? try reader.floats(1)[0] : 0)
    case 1:
      let length = Int(try reader.byte()) << 8 | Int(try reader.byte())
      return Picture(file: try reader.text(length), aspect: try reader.floats(1)[0], matrix: try reader.matrix())
    case 2:
      let text = try reader.text(Int(try reader.int()))
      let style = TextStyle(
        color: try reader.int(), size: try reader.floats(1)[0], font: try reader.int(), bold: try reader.byte() != 0,
        italic: try reader.byte() != 0, align: try reader.int(), background: try reader.int()
      )
      return TextBox(text: text, style: style, width: try reader.floats(1)[0], matrix: try reader.matrix())
    default: throw PageFileError(message: "Unknown item \(kind)")
    }
  }

  private struct Reader {
    private let bytes: [UInt8]
    private var position = 0

    init(data: Data) { bytes = [UInt8](data) }

    private mutating func skip(_ count: Int) throws {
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

    mutating func text(_ length: Int) throws -> String {
      try skip(length)
      return String(decoding: bytes[position - length..<position], as: UTF8.self)
    }

    mutating func matrix() throws -> CGAffineTransform {
      let v = try floats(9).map { CGFloat($0) }
      return CGAffineTransform(a: v[0], b: v[3], c: v[1], d: v[4], tx: v[2], ty: v[5])
    }

    private mutating func word() throws -> UInt32 {
      try skip(4)
      return bytes[position - 4..<position].reduce(0) { $0 << 8 | UInt32($1) }
    }
  }
}
