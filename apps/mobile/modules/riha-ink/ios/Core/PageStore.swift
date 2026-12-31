import Foundation

/// Owns page contents: an in-memory copy of open pages and one small binary file per page.
/// A changed page is written within a second, however fast the strokes come. Writes are atomic,
/// so a crash never leaves a half-written page. Safe to use from any thread.
final class PageStore {
  static let shared = PageStore()
  private static let saveDelay = 1.0

  private struct Unsaved {
    let items: [Item]
    /// Tells a newer edit from the one being written.
    let edit: Int
  }

  private var root = URL(fileURLWithPath: NSTemporaryDirectory())
  private var cacheRoot = URL(fileURLWithPath: NSTemporaryDirectory())
  private var live: [String: [Item]] = [:]
  private var unsaved: [String: Unsaved] = [:]
  private var scheduled: Set<String> = []
  private var edits = 0
  /// Guards everything above. Never held while waiting for `io`.
  private let lock = NSLock()
  private let io = DispatchQueue(label: "riha.pages", qos: .userInitiated)

  func start(files: URL, cache: URL) {
    root = files.appendingPathComponent("riha", isDirectory: true)
    cacheRoot = cache.appendingPathComponent("riha", isDirectory: true)
  }

  private func folder(_ parent: URL, _ name: String) -> URL {
    let url = parent.appendingPathComponent(name, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  /// Pictures and PDFs. Referenced by file name so backups stay portable.
  func asset(_ name: String) throws -> URL { assetsDir.appendingPathComponent(try safe(name)) }
  var pagesDir: URL { folder(root, "pages") }
  var assetsDir: URL { folder(root, "assets") }
  var elementsDir: URL { folder(root, "elements") }
  func element(_ id: String) throws -> URL { elementsDir.appendingPathComponent("\(try safe(id)).ink") }
  var thumbsDir: URL { folder(cacheRoot, "thumbs") }
  var elementPreviewsDir: URL { folder(cacheRoot, "elements") }
  func file(_ pageId: String) throws -> URL {
    pagesDir.appendingPathComponent("\(try safe(pageId)).ink")
  }

  /// Ids come from JS or a backup file; never let one point outside its folder.
  func safe(_ name: String) throws -> String {
    guard !name.isEmpty, name != "..", !name.contains("/"), !name.contains("\\") else {
      throw PageFileError(message: "Bad file name")
    }
    return name
  }

  func load(_ pageId: String) -> [Item] {
    lock.lock()
    defer { lock.unlock() }
    if let items = live[pageId] { return items }
    let items = read(pageId)
    live[pageId] = items
    return items
  }

  /// A page that cannot be read shows up empty, so its file is set aside before anything can write over it.
  private func read(_ pageId: String) -> [Item] {
    guard let file = try? file(pageId), FileManager.default.fileExists(atPath: file.path) else { return [] }
    do { return try PageFile.decode(Data(contentsOf: file)) } catch {
      NSLog("Riha Notes: could not read page \(pageId): \(error)")
      try? FileManager.default.copyItem(at: file, to: file.appendingPathExtension("unreadable"))
      return []
    }
  }

  /// `onSaved` runs on another thread.
  func set(_ pageId: String, _ items: [Item], onSaved: @escaping () -> Void) {
    lock.lock()
    defer { lock.unlock() }
    edits += 1
    live[pageId] = items
    unsaved[pageId] = Unsaved(items: items, edit: edits)
    guard scheduled.insert(pageId).inserted else { return }
    io.asyncAfter(deadline: .now() + PageStore.saveDelay) { [self] in
      // Cleared first: a stroke that lands during the write needs a write of its own.
      _ = lock.withLock { scheduled.remove(pageId) }
      if write(pageId) { onSaved() }
    }
  }

  /// Writes everything outstanding and waits for it. Call before the app may be stopped.
  func flush() {
    io.sync { lock.withLock { Array(unsaved.keys) }.forEach { _ = write($0) } }
  }

  /// Forget pages nobody shows any more. Saved content is reloaded on demand.
  func trim(keep: Set<String>) {
    lock.withLock { live = live.filter { keep.contains($0.key) || unsaved[$0.key] != nil } }
  }

  /// Drops the pages of a document that was closed.
  func forget(_ ids: [String]) {
    flush()
    lock.withLock { for id in ids where unsaved[id] == nil { live[id] = nil } }
  }

  func forgetAll() { lock.withLock { live = [:] } }

  func copy(from: String, to: String) throws {
    flush()
    let source = try file(from), target = try file(to)
    if FileManager.default.fileExists(atPath: source.path) {
      try Data(contentsOf: source).write(to: target, options: .atomic)
    }
    _ = lock.withLock { live.removeValue(forKey: to) }
  }

  func delete(_ pageId: String) throws {
    let file = try file(pageId)
    lock.withLock {
      unsaved[pageId] = nil
      live[pageId] = nil
    }
    io.async { try? FileManager.default.removeItem(at: file) }
  }

  /// Runs on `io` only. False when there was nothing to write or it failed; then the edit stays unsaved.
  private func write(_ pageId: String) -> Bool {
    guard let page = lock.withLock({ unsaved[pageId] }) else { return false }
    do { try PageFile.encode(page.items).write(to: file(pageId), options: .atomic) } catch {
      NSLog("Riha Notes: could not save page \(pageId): \(error)")
      return false
    }
    // Keep the entry if a newer edit arrived meanwhile; its own save will follow.
    lock.withLock { if unsaved[pageId]?.edit == page.edit { unsaved[pageId] = nil } }
    return true
  }
}
