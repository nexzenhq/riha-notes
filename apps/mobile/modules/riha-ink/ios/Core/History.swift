import Foundation

struct Edit {
  let pageId: String
  let before: [Item]
  let after: [Item]
}

/// Undo stack for one document. Lasts until JS closes the document, so it survives switching between tabs.
final class History {
  private static let limit = 200
  private static var open: [String: History] = [:]

  private var undoable: [Edit] = []
  private var redoable: [Edit] = []
  var canUndo: Bool { !undoable.isEmpty }
  var canRedo: Bool { !redoable.isEmpty }

  static func of(_ documentId: String) -> History {
    if let history = open[documentId] { return history }
    let history = History()
    open[documentId] = history
    return history
  }

  static func close(_ documentId: String) { open[documentId] = nil }

  func record(_ edit: Edit) {
    undoable.append(edit)
    if undoable.count > History.limit { undoable.removeFirst() }
    redoable = []
  }

  func undo() -> Edit? {
    guard let edit = undoable.popLast() else { return nil }
    redoable.append(edit)
    return edit
  }

  func redo() -> Edit? {
    guard let edit = redoable.popLast() else { return nil }
    undoable.append(edit)
    return edit
  }

  /// Drops edits to pages that no longer exist.
  func retain(_ pageIds: Set<String>) {
    undoable.removeAll { !pageIds.contains($0.pageId) }
    redoable.removeAll { !pageIds.contains($0.pageId) }
  }
}
