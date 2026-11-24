class_name InputSetup
## Registers all input actions in code so project.godot stays readable.

const KEYS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE],
	"crouch": [KEY_CTRL, KEY_SHIFT],   # two keys per action (Options > Controls has two slots)
	"grenade": [KEY_G],
	"reload": [KEY_R],
	"weapon_1": [KEY_1],
	"weapon_2": [KEY_2],
	"weapon_3": [KEY_3],
	"weapon_4": [KEY_4],
	"weapon_5": [KEY_5],
	"weapon_6": [KEY_6],
	"scores": [KEY_TAB],
	"studio": [KEY_F1],
	"debug": [KEY_F2],
	"third_person": [KEY_F3],
	"mute": [KEY_M],
	"console": [KEY_QUOTELEFT],
	"chat": [KEY_T],
	"release_mouse": [KEY_ESCAPE],
}
const MOUSE := {
	"fire": [MOUSE_BUTTON_LEFT],
	"alt_fire": [MOUSE_BUTTON_RIGHT],
	"grenade": [MOUSE_BUTTON_MIDDLE],
}


## Sets every action to its default keys (again: it also runs when a new match loads), then the player's own
## bindings from the settings on top (Settings.apply_keys).
static func register() -> void:
	for action in actions():
		_ensure(action)
		InputMap.action_erase_events(action)
		for e in default_events(action):
			InputMap.action_add_event(action, e)
	Settings.apply_keys()


static func actions() -> Array:
	var all := KEYS.keys()
	for action in MOUSE:
		if not action in all:
			all.append(action)
	return all


## The default keys and mouse buttons of an action.
static func default_events(action: String) -> Array[InputEvent]:
	var out: Array[InputEvent] = []
	for k in KEYS.get(action, []):
		var e := InputEventKey.new()
		e.physical_keycode = k
		out.append(e)
	for btn in MOUSE.get(action, []):
		var e := InputEventMouseButton.new()
		e.button_index = btn
		out.append(e)
	return out


static func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
