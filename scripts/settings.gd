class_name Settings
## The player's own settings that the options menu changes: mouse sensitivity and key bindings.
## Saved in user://settings.cfg (Sfx.SETTINGS, next to the volume and the gameplay toggles).

const SENS_MIN := 0.02
const SENS_MAX := 0.5

## Actions the player can rebind, in the order the menu shows them: [action, label].
const BINDABLE := [
	["move_forward", "Forward"],
	["move_back", "Back"],
	["move_left", "Left"],
	["move_right", "Right"],
	["jump", "Jump"],
	["crouch", "Crouch / slide"],
	["fire", "Fire"],
	["alt_fire", "Zoom"],
	["reload", "Reload"],
	["grenade", "Grenade"],
	["weapon_1", "Crossbow (slot 1)"],
	["weapon_2", "Saw Launcher (slot 2)"],
	["weapon_3", "Rocket Launcher (slot 3)"],
	["turn_left", "Quick turn left"],
	["turn_right", "Quick turn right"],
	["scores", "Scores"],
	["chat", "Chat"],
]


static func _cfg() -> ConfigFile:
	var c := ConfigFile.new()
	c.load(Sfx.SETTINGS)
	return c


# =========================================================================== mouse sensitivity

## Applies the saved settings (at the start of every match, after InputSetup.register).
static func apply() -> void:
	var c := _cfg()
	if c.has_section_key("controls", "sensitivity"):
		Tuning.set_value("camera.sensitivity", clampf(float(c.get_value("controls", "sensitivity")), SENS_MIN, SENS_MAX))


static func set_sensitivity(v: float) -> void:
	v = clampf(v, SENS_MIN, SENS_MAX)
	Tuning.set_value("camera.sensitivity", v)
	var c := _cfg()
	c.set_value("controls", "sensitivity", v)
	c.save(Sfx.SETTINGS)


# =========================================================================== key bindings

## The saved bindings on top of the defaults (an action with a saved binding uses only that one).
static func apply_keys() -> void:
	var c := _cfg()
	if not c.has_section("keys"):
		return
	for action in c.get_section_keys("keys"):
		if not InputMap.has_action(action):
			continue
		var events: Array[InputEvent] = []
		for code in c.get_value("keys", action, []):
			var e := decode(str(code))
			if e:
				events.append(e)
		InputMap.action_erase_events(action)
		for e in events:
			InputMap.action_add_event(action, e)


## `action` now uses only `event`. Another rebindable action on the same key or button loses it, so one key
## never does two things.
static func bind(action: String, event: InputEvent) -> void:
	var code := encode(event)
	if code == "":
		return
	var c := _cfg()
	for row in BINDABLE:
		var other: String = row[0]
		if other == action:
			continue
		var kept: Array[InputEvent] = []
		var lost := false
		for e in InputMap.action_get_events(other):
			if encode(e) == code:
				lost = true
			else:
				kept.append(e)
		if lost:
			InputMap.action_erase_events(other)
			for e in kept:
				InputMap.action_add_event(other, e)
			c.set_value("keys", other, kept.map(func(e: InputEvent) -> String: return encode(e)))
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, decode(code))
	c.set_value("keys", action, [code])
	c.save(Sfx.SETTINGS)


## All rebindable actions back to their default keys.
static func reset_keys() -> void:
	for row in BINDABLE:
		InputMap.action_erase_events(row[0])
		for e in InputSetup.default_events(row[0]):
			InputMap.action_add_event(row[0], e)
	var c := _cfg()
	if c.has_section("keys"):
		c.erase_section("keys")
	c.save(Sfx.SETTINGS)


## "k:<physical keycode>" or "m:<mouse button>"; "" for anything else.
static func encode(e: InputEvent) -> String:
	if e is InputEventKey:
		var k: int = e.physical_keycode if e.physical_keycode != 0 else e.keycode
		return "k:%d" % k
	if e is InputEventMouseButton:
		return "m:%d" % e.button_index
	return ""


static func decode(code: String) -> InputEvent:
	var parts := code.split(":")
	if parts.size() != 2 or not parts[1].is_valid_int():
		return null
	if parts[0] == "k":
		var e := InputEventKey.new()
		e.physical_keycode = int(parts[1]) as Key
		return e
	if parts[0] == "m":
		var e := InputEventMouseButton.new()
		e.button_index = int(parts[1]) as MouseButton
		return e
	return null


## How a key or button reads on screen ("W", "Space", "Mouse 4").
static func event_text(e: InputEvent) -> String:
	if e is InputEventKey:
		var k: int = e.physical_keycode if e.physical_keycode != 0 else e.keycode
		var shown := k   # the key's name on this keyboard layout (headless has no layout)
		if e.physical_keycode != 0 and DisplayServer.get_name() != "headless":
			shown = DisplayServer.keyboard_get_keycode_from_physical(k as Key)
		return OS.get_keycode_string(shown)
	if e is InputEventMouseButton:
		match e.button_index:
			MOUSE_BUTTON_LEFT: return "Left mouse"
			MOUSE_BUTTON_RIGHT: return "Right mouse"
			MOUSE_BUTTON_MIDDLE: return "Middle mouse"
			MOUSE_BUTTON_XBUTTON1: return "Mouse 4"
			MOUSE_BUTTON_XBUTTON2: return "Mouse 5"
		return "Mouse %d" % e.button_index
	return "?"


## The keys of an action, "W / Up"; "-" when nothing is bound.
static func action_text(action: String) -> String:
	if not InputMap.has_action(action):
		return "-"
	var names: PackedStringArray = []
	for e in InputMap.action_get_events(action):
		names.append(event_text(e))
	return " / ".join(names) if not names.is_empty() else "-"
