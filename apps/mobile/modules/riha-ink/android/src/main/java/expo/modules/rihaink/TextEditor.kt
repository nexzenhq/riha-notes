package expo.modules.rihaink

import android.graphics.Color
import android.graphics.Matrix
import android.graphics.drawable.GradientDrawable
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import kotlin.math.ceil
import kotlin.math.max

/** Edits one [TextBox] in place with a real Android text field laid over the page. */
class TextEditor(private val editor: InkEditorView) {
  private var field: EditText? = null
  private var page = 0
  private var original: TextBox? = null
  private var matrix = Matrix()
  private var width = 200f
  private var style = TextStyle(Color.BLACK, 16f)

  val active get() = field != null
  val hiddenItem get() = original

  fun begin(page: Int, existing: TextBox?, x: Float, y: Float, newStyle: TextStyle, initial: String = "") {
    commit()
    val spec = editor.layoutInfo.pages[page]
    this.page = page
    original = existing
    style = existing?.style ?: newStyle
    if (existing != null) {
      matrix = Matrix(existing.matrix)
      width = existing.width
      // A single line was trimmed to its text; give it room to grow again.
      if (existing.layout.lineCount == 1 && style.align == 0) width = max(width, spec.width - existing.bounds.left - 24f)
    } else {
      val left = x.coerceIn(12f, spec.width - 80f)
      matrix = Matrix().apply { setTranslate(left, (y - style.size * 0.6f).coerceAtLeast(4f)) }
      width = spec.width - left - 24f
    }

    val view = EditText(editor.context).apply {
      setPadding(0, 0, 0, 0)
      includeFontPadding = false
      gravity = Gravity.TOP or Gravity.START
      inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
      imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI or EditorInfo.IME_FLAG_NO_FULLSCREEN
      isSingleLine = false
      background = GradientDrawable().apply { setStroke((1.5f * editor.dp).toInt(), editor.accent); cornerRadius = 3 * editor.dp }
      setText(existing?.text ?: initial)
      setSelection(text.length)
    }
    field = view
    editor.addView(view)
    applyStyle()
    place()
    view.addTextChangedListener(object : android.text.TextWatcher {
      override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
      override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
      override fun afterTextChanged(s: android.text.Editable?) { place() }
    })
    view.requestFocus()
    keyboard()?.showSoftInput(view, InputMethodManager.SHOW_IMPLICIT)
    editor.itemsHiddenChanged(page)
    editor.textEditingChanged(true, style)
  }

  fun restyle(next: TextStyle) {
    if (field == null || next == style) return
    style = next
    applyStyle()
    place()
  }

  private fun applyStyle() = field?.run {
    typeface = TextLayout.typeface(style)
    // Again on the paint, because the view adds the phone's own "bold text" setting on top.
    paint.typeface = TextLayout.typeface(style)
    setTextColor(style.color)
    gravity = Gravity.TOP or when (style.align) { 1 -> Gravity.CENTER_HORIZONTAL; 2 -> Gravity.END; else -> Gravity.START }
    (background as GradientDrawable).setColor(style.background)
  }

  /** Follows the page while it scrolls or zooms. */
  fun place() {
    val view = field ?: return
    val vp = editor.layoutInfo.viewport(page)
    val scale = vp.scale * matrix.meanScale()
    view.setTextSize(TypedValue.COMPLEX_UNIT_PX, style.size * scale)
    val w = ceil(width * scale).toInt()
    view.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
    val origin = floatArrayOf(0f, 0f).also(matrix::mapPoints)
    val left = (vp.left + origin[0] * vp.scale).toInt(); val top = (vp.top + origin[1] * vp.scale).toInt()
    view.layout(left, top, left + w, top + view.measuredHeight)
    val v = FloatArray(9).also(matrix::getValues)
    view.pivotX = 0f; view.pivotY = 0f
    view.rotation = Math.toDegrees(kotlin.math.atan2(v[Matrix.MSKEW_Y], v[Matrix.MSCALE_X]).toDouble()).toFloat()
  }

  fun contains(sx: Float, sy: Float): Boolean {
    val v = field ?: return false
    val slack = 12 * editor.dp
    return sx > v.left - slack && sx < v.right + slack && sy > v.top - slack && sy < v.bottom + slack
  }

  /** Bottom of the field in view pixels, to scroll it clear of the keyboard. */
  val bottom get() = field?.bottom ?: 0

  /** Saves the text (or removes the box if it is empty) and closes the field. */
  fun commit() {
    val view = field ?: return
    val text = view.text.toString().trimEnd()
    val old = original
    field = null
    original = null
    keyboard()?.hideSoftInputFromWindow(view.windowToken, 0)
    editor.removeView(view)

    val pageId = editor.layoutInfo.pages.getOrNull(page)?.id
    if (pageId != null) {
      val before = PageStore.load(pageId)
      val next = if (text.isEmpty()) null else TextBox(text, style, trimmedWidth(text), matrix)
      val unchanged = old != null && next != null && old.text == next.text && old.style == next.style
      val after = when {
        unchanged -> before
        old != null -> before.mapNotNull { if (it === old) next else it }
        next != null -> before + next
        else -> before
      }
      if (after !== before) editor.edit(pageId, after) else editor.itemsHiddenChanged(page)
    }
    editor.textEditingChanged(false, style)
  }

  /** Boxes hug their text so they are easy to grab, unless alignment needs the full width. */
  private fun trimmedWidth(text: String): Float {
    if (style.align != 0) return width
    val layout = TextLayout.build(text, style, width)
    return minOf(width, (0 until layout.lineCount).maxOf { layout.getLineWidth(it) } + 3f)
  }

  private fun keyboard() = editor.context.getSystemService(InputMethodManager::class.java)
}
