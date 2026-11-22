extends SceneTree
## Builds assets/ui/theme.tres (the project's theme, gui/theme/custom) from the 9-slice PNGs in assets/ui
## (tools/make_ui.py) and Monocraft. A starting point: after this, edit theme.tres in the Godot editor; running this
## again overwrites those edits.
##   python3 tools/make_ui.py && godot --headless --path . --script res://scripts/dev/make_theme.gd

const UI := "res://assets/ui/"
const PX := 3
const INK := Color("f4f4f8")
const DIM := Color("bdb3aa")
const OUTLINE := Color("1a1514")
const SHADOW := Color("0e0b0a")
const PANEL := Color("292524")
const PANEL_HI := Color("433d3b")
const PANEL_LO := Color("1f1c1b")
const ACCENT := Color("ffb627")
const BLUE := Color("2fb8ff")

var t := Theme.new()


## A 9-slice box: 2 art px left / top (outline + 1 fill), 3 right / bottom (fill + outline / shadow).
## `pad` is the space between the frame and the content (px); `shift` moves the content (pressed buttons).
func box(name: String, pad_x := 12, pad_y := 6, shift := 0) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load(UI + name + ".png")
	sb.texture_margin_left = 2 * PX + (PX if shift else 0)
	sb.texture_margin_top = 2 * PX + (PX if shift else 0)
	sb.texture_margin_right = 3 * PX - (PX if shift else 0)
	sb.texture_margin_bottom = 3 * PX - (PX if shift else 0)
	sb.content_margin_left = 2 * PX + pad_x + shift
	sb.content_margin_top = 2 * PX + pad_y + shift
	sb.content_margin_right = 3 * PX + pad_x - shift
	sb.content_margin_bottom = 3 * PX + pad_y - shift
	return sb


func flat(col: Color, border := 0, border_col := OUTLINE, pad := 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_border_width_all(border)
	sb.border_color = border_col
	sb.set_content_margin_all(pad)
	sb.anti_aliasing = false
	return sb


func button_like(type: String, prefix := "button", text := INK) -> void:
	t.set_stylebox("normal", type, box(prefix))
	t.set_stylebox("hover", type, box(prefix + "_hover"))
	t.set_stylebox("pressed", type, box(prefix + "_pressed", 12, 6, PX))
	t.set_stylebox("hover_pressed", type, box(prefix + "_pressed", 12, 6, PX))
	t.set_stylebox("disabled", type, box("button_disabled"))
	t.set_stylebox("focus", type, box("button_focus"))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, type, text)
	t.set_color("font_disabled_color", type, DIM)


func _init() -> void:
	var font: Font = load("res://assets/fonts/Monocraft.ttf")
	t.default_font = font
	t.default_font_size = 18

	# panels
	t.set_stylebox("panel", "PanelContainer", box("panel", 18, 18))
	t.set_stylebox("panel", "Panel", box("panel", 18, 18))
	t.set_stylebox("panel", "PopupPanel", box("panel", 6, 6))
	t.set_stylebox("panel", "TooltipPanel", box("panel", 8, 4))
	t.set_color("font_color", "TooltipLabel", INK)

	# labels
	t.set_color("font_color", "Label", INK)
	t.set_color("font_outline_color", "Label", OUTLINE)
	t.set_type_variation("Caption", "Label")
	t.set_color("font_color", "Caption", DIM)
	t.set_type_variation("Heading", "Label")
	t.set_font_size("font_size", "Heading", 36)
	t.set_color("font_color", "Heading", ACCENT)
	t.set_color("font_outline_color", "Heading", OUTLINE)
	t.set_constant("outline_size", "Heading", 8)
	t.set_color("font_shadow_color", "Heading", SHADOW)
	t.set_constant("shadow_offset_x", "Heading", 4)
	t.set_constant("shadow_offset_y", "Heading", 4)
	t.set_constant("shadow_outline_size", "Heading", 8)
	t.set_color("default_color", "RichTextLabel", INK)

	# buttons
	button_like("Button")
	t.set_constant("h_separation", "Button", 8)
	t.set_type_variation("AccentButton", "Button")
	button_like("AccentButton", "accent", OUTLINE)   # text on an accent fill is dark
	button_like("OptionButton")
	t.set_icon("arrow", "OptionButton", load(UI + "arrow.png"))
	t.set_constant("arrow_margin", "OptionButton", 10)
	button_like("MenuButton")
	button_like("ColorPickerButton")

	# check boxes: a small plate, amber when on
	for type in ["CheckBox", "CheckButton"]:
		for s in ["normal", "pressed", "hover", "hover_pressed", "focus", "disabled"]:
			t.set_stylebox(s, type, StyleBoxEmpty.new())
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			t.set_color(c, type, INK)
		t.set_color("font_disabled_color", type, DIM)
		t.set_constant("h_separation", type, 10)
	t.set_icon("checked", "CheckBox", load(UI + "check_on.png"))
	t.set_icon("unchecked", "CheckBox", load(UI + "check_off.png"))
	t.set_icon("radio_checked", "CheckBox", load(UI + "check_on.png"))
	t.set_icon("radio_unchecked", "CheckBox", load(UI + "check_off.png"))

	# text fields
	for type in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", type, box("field", 8, 6))
		t.set_stylebox("focus", type, box("field_focus", 8, 6))
		t.set_stylebox("read_only", type, box("field", 8, 6))
		t.set_color("font_color", type, INK)
		t.set_color("font_placeholder_color", type, DIM)
		t.set_color("caret_color", type, ACCENT)
		t.set_color("selection_color", type, Color(BLUE, 0.45))
	t.set_stylebox("normal", "SpinBox", box("field", 4, 2))

	# menus (OptionButton lists)
	t.set_stylebox("panel", "PopupMenu", box("panel", 4, 4))
	t.set_stylebox("hover", "PopupMenu", flat(PANEL_HI, 0, OUTLINE, 4))
	t.set_color("font_color", "PopupMenu", INK)
	t.set_color("font_hover_color", "PopupMenu", ACCENT)
	t.set_color("font_disabled_color", "PopupMenu", DIM)
	t.set_icon("radio_checked", "PopupMenu", load(UI + "check_on.png"))
	t.set_icon("radio_unchecked", "PopupMenu", load(UI + "check_off.png"))
	t.set_icon("checked", "PopupMenu", load(UI + "check_on.png"))
	t.set_icon("unchecked", "PopupMenu", load(UI + "check_off.png"))
	t.set_constant("v_separation", "PopupMenu", 8)

	# sliders: an inset track with an amber fill and a block grabber
	var track := flat(PANEL_LO, PX, OUTLINE, 0)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", flat(ACCENT, PX, OUTLINE, 0))
	t.set_stylebox("grabber_area_highlight", "HSlider", flat(Color("ffc95a"), PX, OUTLINE, 0))
	t.set_icon("grabber", "HSlider", load(UI + "grabber.png"))
	t.set_icon("grabber_highlight", "HSlider", load(UI + "grabber_hover.png"))

	# separators: one art px line in panel-hi
	var line := StyleBoxLine.new()
	line.color = PANEL_HI
	line.thickness = PX
	t.set_stylebox("separator", "HSeparator", line)
	t.set_constant("separation", "HSeparator", 12)

	# scroll bars: flat, inset track
	for type in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", type, flat(PANEL_LO, 0, OUTLINE, 3))
		t.set_stylebox("grabber", type, flat(PANEL_HI, PX, OUTLINE, 3))
		t.set_stylebox("grabber_highlight", type, flat(Color("5a5250"), PX, OUTLINE, 3))
		t.set_stylebox("grabber_pressed", type, flat(ACCENT, PX, OUTLINE, 3))

	# tabs (Feel Studio)
	t.set_stylebox("panel", "TabContainer", box("panel", 10, 10))
	t.set_stylebox("tab_selected", "TabContainer", flat(ACCENT, 0, OUTLINE, 8))
	t.set_stylebox("tab_unselected", "TabContainer", flat(PANEL, 0, OUTLINE, 8))
	t.set_stylebox("tab_hovered", "TabContainer", flat(PANEL_HI, 0, OUTLINE, 8))
	t.set_color("font_selected_color", "TabContainer", OUTLINE)
	t.set_color("font_unselected_color", "TabContainer", DIM)
	t.set_color("font_hovered_color", "TabContainer", INK)

	# lists (level editor)
	t.set_stylebox("panel", "ItemList", box("inset", 4, 4))
	t.set_stylebox("selected", "ItemList", flat(PANEL_HI, 0, OUTLINE, 2))
	t.set_stylebox("selected_focus", "ItemList", flat(PANEL_HI, 0, OUTLINE, 2))
	t.set_color("font_color", "ItemList", INK)
	t.set_color("font_selected_color", "ItemList", ACCENT)

	var err := ResourceSaver.save(t, "res://assets/ui/theme.tres")
	print("theme saved: ", error_string(err))
	quit()
