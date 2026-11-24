class_name Settings
## The player's own settings that the options change: mouse sensitivity, gameplay toggles, key bindings.
## Saved in user://settings.cfg (Sfx.SETTINGS, next to the volume and the gameplay toggles).

const GAMEPLAY := {"pickup_switch": false, "announcer": true}   # on/off options (game.<key>) and defaults
const SENS_MIN := 0.02
const SENS_MAX := 0.5

## Actions the player can rebind, in the order the menu shows them: [action, label, column (0 left, 1 right)].
const BINDABLE := [
	["move_forward", "Forward", 0],
	["move_back", "Back", 0],
	["move_left", "Left", 0],
	["move_right", "Right", 0],
	["jump", "Jump", 0],
	["crouch", "Crouch / slide", 0],
	["scores", "Scores", 0],
	["chat", "Chat", 0],
	["fire", "Fire", 1],
	["alt_fire", "Zoom", 1],
	["reload", "Reload", 1],
	["grenade", "Grenade", 1],
	["weapon_1", "Crossbow (1)", 1],
	["weapon_2", "Saw Launcher (2)", 1],
	["weapon_3", "Rocket Launcher (3)", 1],
]


static func _cfg() -> ConfigFile:
	var c := ConfigFile.new()
	c.load(Sfx.SETTINGS)
	return c


# =========================================================================== mouse sensitivity

## Applies the saved settings (the options page, and at the start of every match after InputSetup.register).
static func apply() -> void:
	var c := _cfg()
	if c.has_section_key("controls", "sensitivity"):
		Tuning.set_value("camera.sensitivity", clampf(float(c.get_value("controls", "sensitivity")), SENS_MIN, SENS_MAX))
	for key in GAMEPLAY:
		Tuning.set_value("game." + key, bool(c.get_value("gameplay", key, GAMEPLAY[key])))


static func set_sensitivity(v: float) -> void:
	v = clampf(v, SENS_MIN, SENS_MAX)
	Tuning.set_value("camera.sensitivity", v)
	var c := _cfg()
	c.set_value("controls", "sensitivity", v)
	c.save(Sfx.SETTINGS)


## An on/off gameplay option (GAMEPLAY): applied and saved.
static func set_gameplay(key: String, on: bool) -> void:
	Tuning.set_value("game." + key, on)
	var c := _cfg()
	c.set_value("gameplay", key, on)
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


const SLOTS := 2   # keys per action

## Puts `event` into key slot `slot` (0 or 1) of `action`; null clears that slot. The same key or button
## elsewhere (another action, or the action's other slot) is removed, so one key never does two things.
static func bind(action: String, slot: int, event: InputEvent) -> void:
	var code := encode(event) if event else ""
	var c := _cfg()
	if code != "":
		for row in BINDABLE:
			var other: String = row[0]
			if other == action:
				continue
			var codes := codes_of(other)
			if code in codes:
				codes.erase(code)
				_set_codes(c, other, codes)
	var mine := codes_of(action)
	while mine.size() < SLOTS:
		mine.append("")
	for k in mine.size():
		if mine[k] == code:
			mine[k] = ""   # moved to the other slot
	mine[slot] = code
	_set_codes(c, action, mine.filter(func(x: String) -> bool: return x != ""))
	c.save(Sfx.SETTINGS)


## The keys of an action as codes ("k:87", "m:1"), in slot order.
static func codes_of(action: String) -> Array:
	var out := []
	if InputMap.has_action(action):
		for e in InputMap.action_get_events(action):
			var code := encode(e)
			if code != "" and not code in out:
				out.append(code)
	return out


static func _set_codes(c: ConfigFile, action: String, codes: Array) -> void:
	InputMap.action_erase_events(action)
	for code in codes:
		var e := decode(code)
		if e:
			InputMap.action_add_event(action, e)
	c.set_value("keys", action, codes)


## How key slot `slot` of an action reads ("" when empty).
static func slot_text(action: String, slot: int) -> String:
	var codes := codes_of(action)
	return event_text(decode(codes[slot])) if slot < codes.size() else ""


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
