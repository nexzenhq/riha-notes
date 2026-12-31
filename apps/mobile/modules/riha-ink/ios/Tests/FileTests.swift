import CoreGraphics
import CryptoKit
import ImageIO
import PDFKit
import XCTest
import ZIPFoundation

@testable import RihaInkCore

/// Pictures, PDFs and backups, with a store of their own for every test.
final class FileTests: XCTestCase {
  private var root = URL(fileURLWithPath: "/")
  private var store: PageStore { .shared }

  override func setUp() {
    root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    open("riha")
  }

  override func tearDown() { try? FileManager.default.removeItem(at: root) }

  /// Starts over like another device would.
  private func open(_ name: String) {
    store.forgetAll()
    Pdfs.close()
    store.start(files: root.appendingPathComponent(name), cache: root.appendingPathComponent("\(name)-cache"))
  }

  private let black: Int32 = -0x1000000
  private var line: Stroke { Stroke(pen: .ball, color: black, pts: [10, 10, 4, 0, 90, 10, 4, 0], shape: true) }

  /// 0 to 255 for red, green and blue.
  private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
    let c = Raster.context(width: 1, height: 1)!
    c.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    let p = c.data!.assumingMemoryBound(to: UInt8.self)
    return [p[2], p[1], p[0]]
  }

  /// A page with "Findable" near its top and a red block in its top left corner, stored turned if asked to.
  private func samplePdf(turned: Bool) throws -> URL {
    let url = root.appendingPathComponent("Sample notes.pdf")
    var box = CGRect(x: 0, y: 0, width: 200, height: 300)
    let c = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
    c.beginPDFPage(nil)
    c.translateBy(x: 0, y: 300)
    c.scaleBy(x: 1, y: -1)
    c.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
    TextLayout.draw(c, "Findable", size: 20, color: CGColor(gray: 0, alpha: 1), x: 60, y: 30)
    c.endPDFPage()
    c.closePDF()
    if turned {
      let document = try XCTUnwrap(PDFDocument(url: url))
      document.page(at: 0)?.rotation = 90
      XCTAssertTrue(document.write(to: url))
    }
    return url
  }

  func testPdfPagesShowTheRightWayUpAndKeepTheirTextWhenExported() throws {
    for turned in [false, true] {
      let pdf = try Pdfs.add(samplePdf(turned: turned))
      XCTAssertEqual(pdf.sizes, [turned ? CGSize(width: 300, height: 200) : CGSize(width: 200, height: 300)])
      let page = PageSpec(id: "p\(turned)", width: pdf.sizes[0].width, height: pdf.sizes[0].height, file: pdf.name, filePage: 0)
      store.set(page.id, [Stroke(pen: .ball, color: black, pts: [100, 150, 8, 0, 120, 150, 8, 0], shape: true)]) {}
      func check(_ image: CGImage, _ what: String) {
        // A quarter turn clockwise moves the top left corner to the top right.
        XCTAssertGreaterThan(pixel(image, turned ? 280 : 20, 20)[0], 200, what)
        XCTAssertLessThan(pixel(image, turned ? 280 : 20, 20)[1], 90, what)
        XCTAssertGreaterThan(pixel(image, turned ? 20 : 180, 20)[1], 200, what)
        XCTAssertLessThan(pixel(image, 110, 150)[0], 60, what)
      }
      check(try Exporter.page(page, width: Int(page.width)), "on the page, turned \(turned)")

      let blank = PageSpec(id: "blank", paper: "ruled")
      let target = root.appendingPathComponent("out\(turned).pdf")
      try Exporter.pdf([page, blank], to: target)
      let out = try XCTUnwrap(PDFDocument(url: target))
      XCTAssertEqual(out.pageCount, 2)
      XCTAssertEqual(out.page(at: 1)?.bounds(for: .mediaBox).size, CGSize(width: 595, height: 842))
      XCTAssertTrue(out.page(at: 0)?.string?.contains("Findable") == true)
      let again = try Pdfs.add(target)
      check(try Exporter.page(PageSpec(id: "again", width: page.width, height: page.height, file: again.name, filePage: 0), width: Int(page.width)), "exported, turned \(turned)")
    }
  }

  func testOnlyPdfsComeInAsPdfs() throws {
    let url = root.appendingPathComponent("fake.pdf")
    try Data("not a pdf".utf8).write(to: url)
    XCTAssertThrowsError(try Pdfs.add(url)) { XCTAssertEqual(($0 as? AssetError)?.message, "This file could not be opened as a PDF") }
    let locked = root.appendingPathComponent("locked.pdf")
    XCTAssertTrue(try XCTUnwrap(PDFDocument(url: samplePdf(turned: false))).write(to: locked, withOptions: [.userPasswordOption: "a", .ownerPasswordOption: "b"]))
    XCTAssertThrowsError(try Pdfs.add(locked)) { XCTAssertEqual(($0 as? AssetError)?.message, "This PDF is password protected") }
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.assetsDir.path), [])
  }

  func testPicturesComeInUprightAndLieUnderTheInk() throws {
    let c = try XCTUnwrap(Raster.context(width: 60, height: 30))
    c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 60, height: 30))
    c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 30, height: 30))
    // Held a quarter turn: what is stored on the left belongs at the top.
    let url = root.appendingPathComponent("IMG 1.jpg")
    let file = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
    CGImageDestinationAddImage(file, c.makeImage()!, [kCGImagePropertyOrientation: 6] as CFDictionary)
    XCTAssertTrue(CGImageDestinationFinalize(file))
    let photo = try Pictures.add(url)
    XCTAssertEqual([photo.width, photo.height], [30, 60])
    XCTAssertTrue(photo.name.hasSuffix(".jpg"))

    let picture = Picture(file: photo.name, aspect: 0.5, matrix: CGAffineTransform(a: 50, b: 0, c: 0, d: 100, tx: 0, ty: 0))
    let image = try Exporter.picture([line, picture], on: PageSpec(id: "p", width: 100, height: 100), region: CGRect(x: 0, y: 0, width: 100, height: 100), scale: 1)
    XCTAssertGreaterThan(pixel(image, 25, 30)[0], 200)
    XCTAssertGreaterThan(pixel(image, 25, 80)[2], 200)
    XCTAssertLessThan(pixel(image, 25, 10).max()!, 60)
  }

  func testBackupsBringEverythingToAnotherDevice() throws {
    store.set("page", [line]) {}
    try PageFile.encode([line]).write(to: store.element("mine"))
    try Data("photo".utf8).write(to: store.asset("a.jpg"))
    let file = root.appendingPathComponent("b.rihabackup")
    try Backup.write(to: file, library: #"{"items":[]}"#)
    open("other")
    XCTAssertEqual(try Backup.read(file, temp: root.appendingPathComponent("t")), #"{"items":[]}"#)
    XCTAssertEqual((store.load("page").first as? Stroke)?.pts, line.pts)
    XCTAssertEqual(try PageFile.decode(Data(contentsOf: store.element("mine"))).count, 1)
    XCTAssertEqual(try Data(contentsOf: store.asset("a.jpg")), Data("photo".utf8))
    try Data("nothing".utf8).write(to: file)
    XCTAssertNil(try Backup.read(file, temp: root.appendingPathComponent("t")))
  }

  /// What Google Drive makes of the backup folder. An incomplete one must not change anything.
  func testDownloadedDriveFoldersOpenOnlyWhenComplete() throws {
    let page = PageFile.encode([line]), name = "9f86", target = try store.file("page")
    func folder(_ files: [String: Data]) throws -> URL {
      let url = root.appendingPathComponent("\(UUID().uuidString).zip"), zip = try Archive(url: url, accessMode: .create, pathEncoding: nil)
      for (path, data) in files {
        try zip.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { data.subdata(in: Int($0)..<Int($0) + $1) }
      }
      return url
    }
    func snapshot(_ hash: String) -> Data {
      Data(#"{"version":1,"at":5,"library":{"items":[1]},"files":[{"path":"pages/page.ink","sha256":"\#(hash)","size":\#(page.count),"id":"x"}]}"#.utf8)
    }
    let temp = root.appendingPathComponent("t")
    XCTAssertThrowsError(try Backup.read(folder(["Riha/files/\(name)": page, "Riha/a.json": snapshot(name)]), temp: temp))
    XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    let hash = SHA256.hash(data: page).map { String(format: "%02x", $0) }.joined()
    XCTAssertEqual(try Backup.read(folder(["Riha/files/\(hash).bin": page, "Riha/a.json": snapshot(hash)]), temp: temp), #"{"items":[1]}"#)
    XCTAssertEqual(try Data(contentsOf: target), page)
  }
}
