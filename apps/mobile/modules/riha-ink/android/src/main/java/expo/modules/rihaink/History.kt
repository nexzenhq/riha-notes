package expo.modules.rihaink

class Edit(val pageId: String, val before: List<Item>, val after: List<Item>)

/** Undo stack for one document. Lasts until JS closes the document, so it survives switching between tabs. */
class History {
  private val undo = ArrayDeque<Edit>()
  private val redo = ArrayDeque<Edit>()
  val canUndo get() = undo.isNotEmpty()
  val canRedo get() = redo.isNotEmpty()

  fun record(edit: Edit) {
    undo.addLast(edit)
    if (undo.size > LIMIT) undo.removeFirst()
    redo.clear()
  }

  fun undo(): Edit? = undo.removeLastOrNull()?.also(redo::addLast)
  fun redo(): Edit? = redo.removeLastOrNull()?.also(undo::addLast)

  /** Drops edits to pages that no longer exist. */
  fun retain(pageIds: Set<String>) {
    undo.removeAll { it.pageId !in pageIds }
    redo.removeAll { it.pageId !in pageIds }
  }

  companion object {
    private const val LIMIT = 200
    private val open = HashMap<String, History>()
    fun of(documentId: String) = open.getOrPut(documentId) { History() }
    fun close(documentId: String) { open.remove(documentId) }
  }
}

/** Copied items, shared by all documents while the app runs. */
object InkClipboard {
  var items: List<Item> = emptyList()
}
