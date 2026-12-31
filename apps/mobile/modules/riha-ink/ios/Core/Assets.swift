import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct AssetError: Error { let message: String }

/// Pictures decoded for drawing, capped so a page full of photos cannot run out of memory.
enum Pictures {
  /// Longest side in pixels.
  private static let maxSide = 2400
  private static let cache: NSCache<NSString, CGImage> = {
    let cache = NSCache<NSString, CGImage>()
    cache.totalCostLimit = 96 * 1024 * 1024
    return cache
  }()

  static func get(_ name: String) -> CGImage? {
    if let image = cache.object(forKey: name as NSString) { return image }
    guard let url = try? PageStore.shared.asset(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = decode(source)
    else { return nil }
    cache.setObject(image, forKey: name as NSString, cost: image.bytesPerRow * image.height)
    return image
  }

  /// Upright, whatever way the camera was held.
  private static func decode(_ source: CGImageSource) -> CGImage? {
    CGImageSourceCreateThumbnailAtIndex(source, 0, [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maxSide,
    ] as CFDictionary)
  }

  /// Copies a picture in, upright and no larger than needed.
  static func add(_ url: URL) throws -> (name: String, width: Int, height: Int) {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = decode(source) else {
      throw AssetError(message: "This picture could not be opened")
    }
    let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let seeThrough = details?[kCGImagePropertyHasAlpha] as? Bool ?? false
    let name = "\(UUID().uuidString.lowercased()).\(seeThrough ? "png" : "jpg")"
    try write(image, to: PageStore.shared.asset(name), as: seeThrough ? .png : .jpeg)
    return (name, image.width, image.height)
  }

  static func write(_ image: CGImage, to url: URL, as type: UTType) throws {
    let data = NSMutableData()
    guard let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
      throw AssetError(message: "The picture could not be saved")
    }
    CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(target) else { throw AssetError(message: "The picture could not be saved") }
    try (data as Data).write(to: url, options: .atomic)
  }
}

/// PDFKit is not safe to use from several threads at once, so all access is serialized here.
enum Pdfs {
  struct Imported {
    let name: String
    let sizes: [CGSize]
    let outline: [(title: String, page: Int)]
  }

  private static let lock = NSRecursiveLock()
  /// The last one used, as pages of the same PDF are drawn one after another.
  private static var open: (name: String, document: PDFDocument)?

  private static func document(_ name: String) -> PDFDocument? {
    if let open, open.name == name { return open.document }
    guard let url = try? PageStore.shared.asset(name), let document = PDFDocument(url: url) else { return nil }
    open = (name, document)
    return document
  }

  static func close() { lock.withLock { open = nil } }

  /// Size as shown, so a page that is stored turned counts as turned.
  private static func size(_ page: PDFPage) -> CGSize {
    let box = page.bounds(for: .cropBox).size
    return page.rotation % 180 == 0 ? box : CGSize(width: box.height, height: box.width)
  }

  /// Fills the page with its PDF. Context units are page points with y pointing down.
  static func draw(_ c: CGContext, _ spec: PageSpec) {
    lock.lock()
    defer { lock.unlock() }
    guard let file = spec.file, let page = document(file)?.page(at: spec.filePage) else { return }
    let size = size(page)
    if size.width <= 0 || size.height <= 0 { return }
    c.saveGState()
    c.clip(to: spec.bounds)
    c.translateBy(x: 0, y: spec.height)
    c.scaleBy(x: spec.width / size.width, y: -spec.height / size.height)
    page.draw(with: .cropBox, to: c)
    c.restoreGState()
  }

  /// Copies a PDF in.
  static func add(_ url: URL) throws -> Imported {
    let name = "\(UUID().uuidString.lowercased()).pdf", target = try PageStore.shared.asset(name)
    try FileManager.default.copyItem(at: url, to: target)
    lock.lock()
    defer { lock.unlock() }
    guard let document = document(name), document.pageCount > 0, !document.isLocked else {
      let locked = open?.name == name && open?.document.isLocked == true
      open = nil
      try? FileManager.default.removeItem(at: target)
      throw AssetError(message: locked ? "This PDF is password protected" : "This file could not be opened as a PDF")
    }
    let sizes = (0..<document.pageCount).map { document.page(at: $0).map(size) ?? CGSize(width: 595, height: 842) }
    return Imported(name: name, sizes: sizes, outline: outline(document))
  }

  /// Top two levels of the PDF's own table of contents.
  private static func outline(_ document: PDFDocument) -> [(title: String, page: Int)] {
    var out: [(title: String, page: Int)] = []
    func add(_ parent: PDFOutline, depth: Int) {
      for i in 0..<parent.numberOfChildren {
        guard let item = parent.child(at: i) else { continue }
        if let title = item.label?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty, let page = item.destination?.page {
          let index = document.index(for: page)
          if index != NSNotFound { out.append((title, index)) }
        }
        if depth < 1 { add(item, depth: depth + 1) }
      }
    }
    if let root = document.outlineRoot { add(root, depth: 0) }
    return out
  }
}
