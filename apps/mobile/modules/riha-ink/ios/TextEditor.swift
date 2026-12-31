import UIKit

/// Edits one `TextBox` in place with a real text view laid over the page.
final class TextEditor: NSObject, UITextViewDelegate {
  private unowned let editor: InkEditorView
  private var field: UITextView?
  private var page = 0
  /// The box being edited, which is off the page meanwhile.
  private(set) var original: TextBox?
  private var matrix = CGAffineTransform.identity
  private var width: CGFloat = 200
  private var style = TextStyle(color: -0x1000000, size: 16)

  init(_ editor: InkEditorView) { self.editor = editor }

  var active: Bool { field != nil }

  func begin(page: Int, _ existing: TextBox?, at p: CGPoint, _ newStyle: TextStyle) {
    commit()
    let spec = editor.layout.pages[page]
    self.page = page
    original = existing
    style = existing?.style ?? newStyle
    if let existing {
      matrix = existing.matrix
      width = CGFloat(existing.width)
      // A single line was trimmed to its text; give it room to grow again.
      if style.align == 0 && TextLayout.extent(existing.text, style, width: width).lines == 1 {
        width = max(width, spec.width - existing.bounds.minX - 24)
      }
    } else {
      let left = min(max(p.x, 12), spec.width - 80)
      matrix = CGAffineTransform(translationX: left, y: max(p.y - CGFloat(style.size) * 0.6, 4))
      width = spec.width - left - 24
    }

    let view = UITextView()
    view.isScrollEnabled = false
    view.textContainer.lineFragmentPadding = 0
    view.layer.anchorPoint = .zero
    view.layer.borderWidth = FrameLook.line
    view.layer.borderColor = editor.accent
    view.accessibilityLabel = "Text on the page"
    view.text = existing?.text ?? ""
    view.delegate = self
    field = view
    applyStyle()
    editor.addSubview(view)
    place()
    view.becomeFirstResponder()
    editor.itemsHiddenChanged(page)
    editor.textEditingChanged(true, style)
  }

  func restyle(_ next: TextStyle) {
    if field == nil || next == style { return }
    style = next
    applyStyle()
    place()
  }

  private func applyStyle() {
    guard let field else { return }
    field.textColor = UIColor(cgColor: .argb(style.color))
    field.tintColor = UIColor(cgColor: editor.accent)
    field.backgroundColor = UIColor(cgColor: .argb(style.background))
    field.textAlignment = style.align == 1 ? .center : style.align == 2 ? .right : .natural
    field.font = nil
  }

  /// Follows the page while it scrolls or zooms.
  func place() {
    guard let field, editor.layout.pages.indices.contains(page) else { return }
    let viewport = editor.layout.viewport(page), scale = viewport.scale * matrix.meanScale, pad = TextLayout.padding * scale
    let font = TextLayout.font(style, size: CGFloat(style.size) * scale) as UIFont
    if field.font != font { field.font = font }
    field.textContainerInset = UIEdgeInsets(top: pad, left: pad, bottom: pad, right: pad)
    field.layer.cornerRadius = pad
    let w = width * scale + 2 * pad
    field.bounds = CGRect(x: 0, y: 0, width: w, height: ceil(field.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height))
    field.center = viewport.toView(CGPoint(x: -TextLayout.padding, y: -TextLayout.padding).applying(matrix))
    field.transform = CGAffineTransform(rotationAngle: atan2(matrix.b, matrix.a))
  }

  /// In view points, to scroll it clear of the keyboard.
  var bottom: CGFloat { field?.frame.maxY ?? 0 }

  func textViewDidChange(_ textView: UITextView) {
    place()
    editor.avoidKeyboard()
  }

  /// Saves the text (or removes the box if it is empty) and closes the field.
  func commit() {
    guard let field else { return }
    let text = String((field.text ?? "").reversed().drop { $0.isWhitespace }.reversed()), old = original
    self.field = nil
    original = nil
    field.delegate = nil
    field.resignFirstResponder()
    field.removeFromSuperview()

    if editor.layout.pages.indices.contains(page) {
      let id = editor.layout.pages[page].id, before = PageStore.shared.load(id)
      let next = text.isEmpty ? nil : TextBox(text: text, style: style, width: Float(trimmedWidth(text)), matrix: matrix)
      if let old, let next, old.text == next.text, old.style == next.style {
        editor.itemsHiddenChanged(page, loose: [old])
      } else if let old {
        editor.edit(id, before.compactMap { $0 === old ? next : $0 }, loose: next.map { [$0] } ?? [])
      } else if let next { editor.edit(id, before + [next], loose: [next]) }
    }
    editor.textEditingChanged(false, style)
  }

  /// Boxes hug their text so they are easy to grab, unless alignment needs the full width.
  private func trimmedWidth(_ text: String) -> CGFloat {
    style.align != 0 ? width : min(width, TextLayout.extent(text, style, width: width).width + 3)
  }
}
