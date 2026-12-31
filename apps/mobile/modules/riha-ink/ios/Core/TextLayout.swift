import CoreText
import Foundation

/// Measures and draws typed text. CoreText objects are not safe to share between threads, so each
/// call makes its own.
enum TextLayout {
  /// Gap between typed text and the edge of its background, in points.
  static let padding: CGFloat = 4
  /// CoreText rounds line heights to whole points, which shows on a zoomed page. So lines are laid
  /// out this many times larger, and shrunk when drawn.
  private static let fine: CGFloat = 16

  /// Order matches the font list in the text toolbar. None of them changes its shapes with its size,
  /// as the system font does, so lines break at the same words at every zoom.
  private static let families = [
    "HelveticaNeue", "Georgia", "Menlo-Regular", "Noteworthy-Light", "SnellRoundhand", "AvenirNextCondensed-Regular",
  ]

  static func font(_ style: TextStyle, size: CGFloat) -> CTFont {
    let index = Int(style.font)
    var font = CTFontCreateWithName((families.indices.contains(index) ? families[index] : families[0]) as CFString, size, nil)
    for (wanted, trait) in [(style.bold, CTFontSymbolicTraits.traitBold), (style.italic, .traitItalic)] where wanted {
      if let styled = CTFontCreateCopyWithSymbolicTraits(font, size, nil, trait, trait) { font = styled } else if trait == .traitItalic {
        // No italic of its own, so lean it a little.
        var lean = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
        font = CTFontCreateCopyWithAttributes(font, size, &lean, nil)
      }
    }
    return font
  }

  private static func lines(_ text: String, _ style: TextStyle, width: CGFloat) -> CTFrame {
    var alignment: CTTextAlignment = style.align == 1 ? .center : style.align == 2 ? .right : .natural
    let paragraph = withUnsafeMutablePointer(to: &alignment) {
      CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: $0)], 1)
    }
    let styled = NSAttributedString(string: text, attributes: [
      NSAttributedString.Key(kCTFontAttributeName as String): font(style, size: CGFloat(style.size) * fine),
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor.argb(style.color),
      NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph,
    ])
    let setter = CTFramesetterCreateWithAttributedString(styled)
    let size = CTFramesetterSuggestFrameSizeWithConstraints(
      setter, CFRange(), nil, CGSize(width: max(width, 1) * fine, height: .greatestFiniteMagnitude), nil
    )
    // A little spare height, or rounding could drop the last line.
    let area = CGRect(x: 0, y: 0, width: max(width, 1) * fine, height: ceil(size.height) + fine)
    return CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: area, transform: nil), nil)
  }

  private static func area(_ frame: CTFrame) -> CGRect { CTFrameGetPath(frame).boundingBox }

  static func height(_ text: String, _ style: TextStyle, width: CGFloat) -> CGFloat {
    area(lines(text, style, width: width)).height / fine - 1
  }

  /// The longest line's width and the number of lines.
  static func extent(_ text: String, _ style: TextStyle, width: CGFloat) -> (width: CGFloat, lines: Int) {
    let all = CTFrameGetLines(lines(text, style, width: width)) as? [CTLine] ?? []
    return ((all.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) }.max() ?? 0) / fine, all.count)
  }

  /// Draws from the top left corner. Context y points down.
  static func draw(_ c: CGContext, _ box: TextBox) {
    let frame = lines(box.text, box.style, width: CGFloat(box.width))
    c.saveGState()
    c.textMatrix = .identity
    c.scaleBy(x: 1 / fine, y: -1 / fine)
    c.translateBy(x: 0, y: -area(frame).height)
    CTFrameDraw(frame, c)
    c.restoreGState()
  }

  /// One line of plain text, with its baseline at `y`.
  static func draw(_ c: CGContext, _ text: String, size: CGFloat, color: CGColor, x: CGFloat, y: CGFloat) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
      NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue" as CFString, size, nil),
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
    ]))
    c.saveGState()
    c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    c.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(line, c)
    c.restoreGState()
  }
}
