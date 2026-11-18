class_name FighterInput
extends RefCounted
## One tick of intent for a Fighter. Filled by a controller (local player, bot, later network).

var move := Vector2.ZERO        # x = right, y = forward, length <= 1
var look_delta := Vector2.ZERO  # degrees to add (yaw, pitch) - player mouse
var look_abs := false           # if true, yaw/pitch below are absolute (bots)
var yaw := 0.0
var pitch := 0.0
var jump := false
var jump_pressed := false
var crouch := false
var fire := false
var fire_pressed := false
var alt := false
var alt_pressed := false
var grenade := false
var reload_pressed := false
var select_slot := -1           # 0..3
var cycle := 0                  # -1 / +1


func clear_edges() -> void:
	jump_pressed = false
	fire_pressed = false
	alt_pressed = false
	reload_pressed = false
	select_slot = -1
	cycle = 0
	look_delta = Vector2.ZERO
