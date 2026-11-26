class_name EditorNumber
extends LineEdit
## A number field for the level editor: click and drag left / right to change the value (Shift: finer),
## or click without dragging and type a number (Enter or clicking elsewhere takes it).
## `changed(value)` comes on every change; `drag_started` / `drag_ended` frame a drag (one undo step).

signal changed(value: float)
signal drag_started
signal drag_ended

const DEAD_ZONE := 4.0   # pixels the mouse moves before a click becomes a drag

var value := 0.0
var step := 0.05
var min_value := -10000.0
var max_value := 10000.0
var per_px := 0.05       # change per pixel of dragging

var _down := false
var _dragging := false
var _moved := 0.0
var _raw := 0.0


func setup(p_value: float, p_step: float, lo: float, hi: float) -> EditorNumber:
	step = p_step
	min_value = lo
	max_value = hi
	per_px = step if step < 1.0 else step / 15.0   # turning: 1 degree per pixel, snapped to the step
	value = _snap(p_value)
	_show()
	mouse_default_cursor_shape = Control.CURSOR_HSIZE
	# no focus on mouse down (Godot focuses a clicked field before it sees the click): only a click
	# without dragging makes it a text field, until it loses focus again
	focus_mode = Control.FOCUS_NONE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size.x = 60
	text_submitted.connect(func(_t: String) -> void:
		_take_text()
		release_focus())
	focus_exited.connect(func() -> void:
		_take_text()
		focus_mode = Control.FOCUS_NONE)
	return self


func _snap(v: float) -> float:
	return clampf(snappedf(v, step), min_value, max_value)


func _show() -> void:
	var t := ("%.2f" % value).rstrip("0").rstrip(".")
	text = "0" if t == "-0" else t


func _take_text() -> void:
	var t := text.strip_edges().replace(",", ".")
	if t.is_valid_float():
		_set_value(float(t))
	_show()


func _set_value(v: float) -> void:
	v = _snap(v)
	if is_equal_approx(v, value):
		return
	value = v
	_show()
	changed.emit(value)


func _gui_input(e: InputEvent) -> void:
	if has_focus() and not _down:   # typing: the field works as usual
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down = true
			_dragging = false
			_moved = 0.0
			_raw = value
		else:
			_down = false
			if _dragging:
				_dragging = false
				drag_ended.emit()
			else:   # a click: type a number
				focus_mode = Control.FOCUS_ALL
				grab_focus()
				select_all()
		accept_event()
	elif e is InputEventMouseMotion and _down:
		_moved += absf(e.relative.x)
		_raw = clampf(_raw + e.relative.x * per_px * (0.2 if e.shift_pressed else 1.0), min_value, max_value)
		if not _dragging and _moved >= DEAD_ZONE:
			_dragging = true
			drag_started.emit()
		if _dragging:
			_set_value(_raw)
		accept_event()
