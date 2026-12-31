import ExpoModulesCore
import UIKit

/// For features that only Android has so far. JS keeps people from getting here; see `src/lib/ipad.ts`.
private final class NotPortedException: Exception, @unchecked Sendable {
  override var reason: String { "This is coming to iPad" }
}

private func notPorted() throws { throw NotPortedException() }

public final class RihaInkModule: Module {
  private var windowControlsWidth: CGFloat = 0

  public func definition() -> ModuleDefinition {
    Name("RihaInk")
    Events("onUpdateProgress", "onWindowControlsChange")

    OnCreate {
      guard let config = appContext?.config, let files = config.documentDirectory, let cache = config.cacheDirectory else { return }
      PageStore.shared.start(files: files, cache: cache)
      guard #available(iOS 26.0, *) else { return }
      DispatchQueue.main.async { [weak self] in
        WindowControls.watch { width in
          self?.windowControlsWidth = width
          self?.sendEvent("onWindowControlsChange")
        }
      }
    }
    Function("windowControlsWidth") { self.windowControlsWidth }
    OnAppEntersBackground { PageStore.shared.flush() }

    // Page files

    AsyncFunction("flushPages") { PageStore.shared.flush() }
    AsyncFunction("copyPages") { (pairs: [[String]]) in
      for pair in pairs where pair.count == 2 { try PageStore.shared.copy(from: pair[0], to: pair[1]) }
    }
    AsyncFunction("closeDocument") { (id: String, pageIds: [String]) in
      History.close(id)
      PageStore.shared.forget(pageIds)
    }.runOnQueue(.main)
    AsyncFunction("deletePages") { (ids: [String]) in try ids.forEach(PageStore.shared.delete) }
    AsyncFunction("deleteAssets") { (names: [String]) in
      for name in names { try? FileManager.default.removeItem(at: PageStore.shared.asset(name)) }
    }
    AsyncFunction("thumbnail") { (page: PageRecord, width: Int) in try Thumbnails.url(page.spec, width: width).absoluteString }

    // Nothing on the iPad needs reading yet: it has no typed text, PDFs or pictures.

    AsyncFunction("isLanguageReady") { (_: String) in false }
    AsyncFunction("readPrinted") { (_: PageRecord) in [[String: String]]() }

    // Only the starter set, to look at. Placing and saving elements is not ported yet.
    AsyncFunction("listElements") {
      try BuiltInElements.all.map { ["id": $0.id, "preview": try ElementPreviews.url($0.id, $0.strokes).absoluteString, "mine": false] as [String: Any] }
    }

    // Not ported yet

    AsyncFunction("downloadLanguage") { (_: String) in try notPorted() }
    AsyncFunction("readHandwriting") { (_: String, _: String) in try notPorted() }
    AsyncFunction("importPdf") { (_: String) in try notPorted() }
    AsyncFunction("importPicture") { (_: String) in try notPorted() }
    AsyncFunction("exportPdf") { (_: [PageRecord], _: String) in try notPorted() }
    AsyncFunction("exportPicture") { (_: PageRecord, _: String) in try notPorted() }
    AsyncFunction("saveToDownloads") { (_: String, _: String) in try notPorted() }
    AsyncFunction("deleteElement") { (_: String) in try notPorted() }
    AsyncFunction("createBackup") { (_: String, _: String) in try notPorted() }
    AsyncFunction("restoreBackup") { (_: String) in try notPorted() }
    AsyncFunction("driveStatus") { try notPorted() }
    AsyncFunction("connectDrive") { try notPorted() }
    AsyncFunction("disconnectDrive") { try notPorted() }
    AsyncFunction("planDriveBackup") { (_: String) in try notPorted() }
    AsyncFunction("backUpToDrive") { try notPorted() }
    AsyncFunction("driveBackups") { try notPorted() }
    AsyncFunction("restoreFromDrive") { (_: String) in try notPorted() }

    // Apple only allows app builds from the App Store and TestFlight, so these stay Android only.

    AsyncFunction("newerVersion") { try notPorted() }
    AsyncFunction("planUpdates") { (_: String) in try notPorted() }
    AsyncFunction("allowUpdates") { try notPorted() }
    AsyncFunction("installUpdate") { try notPorted() }

    View(InkEditorView.self) {
      Events(
        "onHistoryChange", "onPageChange", "onRest", "onPageSaved", "onSelectionChange", "onEmptyTap", "onPullPastEnd", "onToolFinished",
        "onTap", "onTextEditing", "onStylus", "onEraserToggle"
      )
      Prop("documentId") { (view: InkEditorView, id: String) in view.nextProps.documentId = id }
      Prop("initialPage") { (view: InkEditorView, index: Int) in view.nextProps.initialPage = index }
      Prop("initialPosition") { (view: InkEditorView, position: Position?) in view.nextProps.initialPosition = position }
      Prop("vertical") { (view: InkEditorView, vertical: Bool) in view.nextProps.vertical = vertical }
      Prop("pages") { (view: InkEditorView, pages: [PageRecord]) in view.nextProps.pages = pages.map(\.spec) }
      Prop("tool") { (view: InkEditorView, tool: ToolSpec) in view.nextProps.tool = tool }
      OnViewDidUpdateProps { (view: InkEditorView) in view.applyProps() }
      Prop("fingerDraws") { (view: InkEditorView, on: Bool) in view.fingerDraws = on }
      Prop("accent") { (view: InkEditorView, color: Int) in view.accent = .argb(Int32(truncatingIfNeeded: color)) }

      AsyncFunction("undo") { (view: InkEditorView) in view.undo() }
      AsyncFunction("redo") { (view: InkEditorView) in view.redo() }
      AsyncFunction("goToPage") { (view: InkEditorView, index: Int, animated: Bool) in view.goToPage(index, animated: animated) }
      AsyncFunction("clearPage") { (view: InkEditorView, inkOnly: Bool) in view.clearPage(inkOnly: inkOnly) }
      AsyncFunction("selectionAction") { (view: InkEditorView, name: String, color: Int?) in view.selectionAction(name, color: color) }
      AsyncFunction("paste") { (view: InkEditorView, x: Double?, y: Double?) in
        view.paste(at: x.flatMap { x in y.map { CGPoint(x: x, y: $0) } })
      }

      // Not ported yet

      AsyncFunction("zoomWindowStep") { (_: InkEditorView, _: String) in try notPorted() }
      AsyncFunction("insertPicture") { (_: InkEditorView, _: String, _: Double, _: Double) in try notPorted() }
      AsyncFunction("insertElement") { (_: InkEditorView, _: String) in try notPorted() }
      AsyncFunction("insertText") { (_: InkEditorView, _: String) in try notPorted() }
      AsyncFunction("saveSelectionAsElement") { (_: InkEditorView) in try notPorted() }
      AsyncFunction("shareSelection") { (_: InkEditorView) in try notPorted() }
      AsyncFunction("readSelection") { (_: InkEditorView, _: String) in try notPorted() }
    }
  }
}

/// Small pictures of pages for the library, kept until the page changes.
private enum Thumbnails {
  static func url(_ spec: PageSpec, width: Int) throws -> URL {
    let store = PageStore.shared, files = FileManager.default
    let saved = try? files.attributesOfItem(atPath: store.file(spec.id).path)[.modificationDate] as? Date
    let stamp = Int(((saved ?? nil)?.timeIntervalSince1970 ?? 0) * 1000)
    let name = "\(try store.safe(spec.id))_\(width)_"
    let look = "\(spec.paper)_\(spec.color)_\(Int(spec.width))x\(Int(spec.height))"
    let target = store.thumbsDir.appendingPathComponent("\(name)\(stamp)_\(look).png")
    if files.fileExists(atPath: target.path) { return target }
    guard let raster = Raster(spec, region: spec.bounds, scale: CGFloat(max(width, 1)) / spec.width),
      let image = raster.update(store.load(spec.id)), let png = UIImage(cgImage: image).pngData()
    else { throw NotDrawnException() }
    let old = (try? files.contentsOfDirectory(at: store.thumbsDir, includingPropertiesForKeys: nil)) ?? []
    try png.write(to: target, options: .atomic)
    for file in old where file.lastPathComponent.hasPrefix(name) && file != target { try? files.removeItem(at: file) }
    return target
  }
}

/// Pictures of the stickers for the Elements panel, drawn once.
private enum ElementPreviews {
  static func url(_ id: String, _ strokes: [Stroke]) throws -> URL {
    let target = PageStore.shared.elementPreviewsDir.appendingPathComponent("\(id).png")
    if FileManager.default.fileExists(atPath: target.path) { return target }
    let box = strokes.unionBounds().insetBy(dx: -4, dy: -4), scale = 240 / max(box.width, box.height)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let size = CGSize(width: box.width * scale, height: box.height * scale)
    let png = UIGraphicsImageRenderer(size: size, format: format).pngData { renderer in
      renderer.cgContext.scaleBy(x: scale, y: scale)
      renderer.cgContext.translateBy(x: -box.minX, y: -box.minY)
      PageRenderer.draw(renderer.cgContext, strokes, clip: box)
    }
    try png.write(to: target, options: .atomic)
    return target
  }
}

private final class NotDrawnException: Exception, @unchecked Sendable {
  override var reason: String { "The page could not be drawn" }
}
