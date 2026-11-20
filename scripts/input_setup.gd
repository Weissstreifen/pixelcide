class_name InputSetup
## Registers all input actions in code so project.godot stays readable.

const KEYS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE],
	"crouch": [KEY_CTRL, KEY_C, KEY_SHIFT],
	"grenade": [KEY_G],
	"turn_left": [KEY_Q],
	"turn_right": [KEY_E],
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


static func register() -> void:
	for action in KEYS:
		_ensure(action)
		for k in KEYS[action]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)
	for action in MOUSE:
		_ensure(action)
		for b in MOUSE[action]:
			var e := InputEventMouseButton.new()
			e.button_index = b
			InputMap.action_add_event(action, e)


static func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
