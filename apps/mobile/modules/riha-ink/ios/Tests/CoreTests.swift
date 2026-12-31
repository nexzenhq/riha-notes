import CoreGraphics
import XCTest

@testable import RihaInkCore

final class CoreTests: XCTestCase {
  /// The Kotlin tests open the same files. If this fails, notes stop moving between iPad and Android.
  func testSharedPageFilesOpenAndSaveUnchanged() throws {
    let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../fixtures").standardized
    for (name, strokes, foreign) in [("page-v1", 2, 2), ("page-v2", 2, 1)] {
      let data = try Data(contentsOf: fixtures.appendingPathComponent("\(name).ink"))
      let items = try PageFile.decode(data)
      XCTAssertEqual(items.filter { $0 is Stroke }.count, strokes)
      XCTAssertEqual(items.filter { $0 is ForeignItem }.count, foreign)
      XCTAssertEqual(PageFile.encode(items), data)
    }
    let pencil = try XCTUnwrap(PageFile.decode(Data(contentsOf: fixtures.appendingPathComponent("page-v2.ink")))[1] as? Stroke)
    XCTAssertEqual(pencil.pen, .pencil)
    XCTAssertEqual(pencil.nib, 1.125)
    XCTAssertEqual(pencil.pts, [10, 140, 1, 0, 90, 150, 1.25, 8])
  }

  func testDamagedAndNewerFilesAreRefused() throws {
    let good = PageFile.encode([stroke(length: 10)])
    for size in 0..<good.count { XCTAssertThrowsError(try PageFile.decode(good.prefix(size))) }
    var newer = good
    newer[7] = 3
    XCTAssertThrowsError(try PageFile.decode(newer))
  }

  func testPagesSurviveARestartAndUnreadableOnesAreSetAside() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    func open() -> PageStore {
      let store = PageStore()
      store.start(files: root, cache: root)
      return store
    }
    let store = open()
    store.set("a", [stroke(length: 10)]) {}
    try store.copy(from: "a", to: "b")
    XCTAssertEqual(open().load("a").count, 1)
    XCTAssertEqual(open().load("b").count, 1)

    let file = try store.file("a")
    try Data("not ink".utf8).write(to: file)
    let next = open()
    XCTAssertTrue(next.load("a").isEmpty)
    next.set("a", [stroke(length: 5)]) {}
    next.flush()
    XCTAssertEqual(try Data(contentsOf: file.appendingPathExtension("unreadable")), Data("not ink".utf8))
  }

  func testPageIdsCannotLeaveTheFolder() {
    for id in ["", "..", "../a", "a\\b"] { XCTAssertThrowsError(try PageStore().file(id)) }
  }

  private func stroke(length: Int) -> Stroke {
    Stroke(pen: .fountain, color: -1, pts: (0...length).flatMap { [Float($0), 0, 1, 0] })
  }

  func testEraserCutsAStrokeInTwoAtItsEdge() throws {
    let pieces = try XCTUnwrap(Eraser.cut(stroke(length: 100).pts, 50, 0, 10, minFragment: 0.4))
    XCTAssertEqual(pieces.count, 2)
    XCTAssertEqual(pieces[0][pieces[0].count - inkStride], 39.5, accuracy: 0.05)
    XCTAssertEqual(pieces[1][0], 60.5, accuracy: 0.05)
    XCTAssertEqual(Eraser.cut([0, 0, 1, 0, 100, 0, 1, 0], 50, 0, 5, minFragment: 0.4)?.count, 2)
    XCTAssertNil(Eraser.cut(stroke(length: 100).pts, 50, 30, 10, minFragment: 0.4))
  }

  func testStabilizerCalmsShakeButKeepsBothEnds() {
    func shake(_ amount: Float) -> Float {
      var b = StrokeBuilder(PenSpec(pen: .ball, color: 0, width: 1, stabilization: amount), hasPressure: false)
      for i in 0...100 { b.add(x: Float(i), y: i % 2 == 0 ? 1 : -1, pressure: 0.5, time: Double(i * 4), minGap: 0) }
      let p = b.points(finished: false)
      XCTAssertEqual(p[0], 0, accuracy: 0.001)
      XCTAssertEqual(p[p.count - inkStride], 100, accuracy: 0.001)
      return (20...80).map { abs(p[$0 * inkStride + 1]) }.max()!
    }
    XCTAssertLessThan(shake(1), 0.05)
    XCTAssertLessThanOrEqual(shake(1), shake(0))
  }

  /// Discs and ribbons must wind the same way, or their overlaps turn into holes.
  func testStrokeOutlinesHaveNoHoles() {
    let bent: [Float] = [0, 0, 10, 0, 50, 0, 10, 0, 50, 50, 10, 0, 0, 50, 10, 0]
    let line = StrokeGeometry.path(bent, constantWidth: false, polyline: false, nib: 0).line
    for x in stride(from: -4.0, through: 53, by: 1) {
      XCTAssertTrue(line.contains(CGPoint(x: x, y: 0.5), using: .winding), "hole at \(x)")
    }
    for y in stride(from: 0.0, through: 50, by: 1) {
      XCTAssertTrue(line.contains(CGPoint(x: 50.5, y: y), using: .winding), "hole at \(y)")
    }
  }

  func testNotesReopenWhereTheyWereLeft() {
    var left = PageLayout()
    left.pages = Array(repeating: PageSpec(id: "p"), count: 5)
    left.resize(CGSize(width: 800, height: 1000))
    left.zoom = 1.7
    left.x = 210
    left.y = 4321
    let page = left.current, corner = left.viewport(page).toPage(.zero)

    var again = PageLayout()
    again.pages = left.pages
    again.resize(left.size)
    again.show(page, at: corner, zoom: left.zoom)
    XCTAssertEqual(again.x, left.x, accuracy: 0.51)
    XCTAssertEqual(again.y, left.y, accuracy: 0.51)
    XCTAssertEqual(again.current, page)
  }

  func testZoomKeepsThePaperUnderTheFingers() {
    var layout = PageLayout()
    layout.pages = Array(repeating: PageSpec(id: "p"), count: 3)
    layout.resize(CGSize(width: 800, height: 1000))
    layout.y = 700
    let focus = CGPoint(x: 300, y: 400)
    let before = layout.viewport(layout.page(at: focus)!)
    layout.zoomAround(focus, 2)
    let after = layout.viewport(before.page)
    XCTAssertEqual(after.toPage(focus).x, before.toPage(focus).x, accuracy: 1)
    XCTAssertEqual(after.toPage(focus).y, before.toPage(focus).y, accuracy: 1)
  }
}
