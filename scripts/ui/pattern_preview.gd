class_name PatternPreview
extends Control
## Simulates a burst of shots (spread, bloom, recoil + recovery, pellet pattern) against a
## paper target at a given distance and shows where the shots land + expected damage.

var weapon := "shotgun"
var distance := 10.0
var shots := 1
var stance := "standing"   # standing / moving / air / crouch
var seed_value := 1

var _target_img: Image
var _target_tex: Texture2D
var _result := ""


func _ready() -> void:
	custom_minimum_size = Vector2(380, 380)
	_target_img = Tiles.image("char_front", Tiles.team_swap(1))
	_target_tex = Tiles.texture("char_front", Tiles.team_swap(1))
	Tuning.changed.connect(func(_k: String) -> void: queue_redraw())
	Tuning.reloaded.connect(queue_redraw)


func result_text() -> String:
	return _result


func _stance_mult() -> float:
	match stance:
		"moving":
			return Weapons.stat(weapon, "move_spread")
		"air":
			return Weapons.stat(weapon, "air_spread")
		"crouch":
			return Weapons.stat(weapon, "crouch_spread")
	return 1.0


func _draw() -> void:
	_target_img = Tiles.image("char_front", Tiles.team_swap(1))   # cached; changes when the file does
	var sz := size
	var c := sz * 0.5
	draw_rect(Rect2(Vector2.ZERO, sz), Color("0b0e1a"))
	var px := Tuning.f("char.pixel_size")
	var char_h_deg := rad_to_deg(atan(16.0 * px / distance))
	var base_spread := Weapons.stat(weapon, "spread") * _stance_mult()
	var view_deg := maxf(char_h_deg * 1.6, (base_spread + Weapons.stat(weapon, "bloom_max")) * 2.6)
	view_deg = maxf(view_deg, 1.0)
	var ppd := sz.y / view_deg   # pixels per degree

	# target: aim point is the chest (row 6 of 16)
	var tw := rad_to_deg(atan(8.0 * px / distance)) * ppd
	var th := char_h_deg * ppd
	var aim_row := 6.0
	var target_rect := Rect2(c.x - tw * 0.5, c.y - th * aim_row / 16.0, tw, th)
	draw_texture_rect(_target_tex, target_rect, false)

	# spread cone circle
	draw_arc(c, base_spread * ppd, 0, TAU, 64, Color(1, 1, 1, 0.25), 1.0)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var recoil := Vector2.ZERO
	var bloom := 0.0
	var hits := 0
	var pellets := 0
	var dmg := 0.0
	var interval := Weapons.stat(weapon, "interval")
	for s in shots:
		var spread := (Weapons.stat(weapon, "spread") + bloom) * _stance_mult()
		var offs := Weapons.pattern(weapon, spread, rng)
		var col := Color.from_hsv(0.12 - 0.12 * float(s) / maxf(1.0, shots - 1.0), 0.9, 1.0)
		for o in offs:
			var p := o + recoil
			var sp := c + Vector2(p.x, -p.y) * ppd
			pellets += 1
			# hit test against the target sprite
			var rel := sp - target_rect.position
			var hit := false
			if target_rect.has_point(sp):
				var col_i := int(rel.x / target_rect.size.x * 8.0)
				var row_i := int(rel.y / target_rect.size.y * 16.0)
				if _target_img.get_pixel(clampi(col_i, 0, 7), clampi(row_i, 0, 15)).a > 0.5:
					hit = true
					hits += 1
					var d := Weapons.stat(weapon, "damage") * Weapons.falloff(weapon, distance)
					if row_i < Tuning.i("char.headshot_rows"):
						d *= Weapons.stat(weapon, "head_mult")
					dmg += d
			draw_circle(sp, 4.0 if hit else 3.0, col if hit else Color(col, 0.6))
		# after the shot: bloom + recoil, then recovery until the next shot
		bloom = minf(bloom + Weapons.stat(weapon, "bloom"), Weapons.stat(weapon, "bloom_max"))
		var rp := Weapons.stat(weapon, "recoil_pitch")
		var ry := Weapons.stat(weapon, "recoil_yaw")
		recoil += Vector2(rng.randf_range(-ry, ry), rp)
		recoil.y = maxf(0.0, recoil.y - Weapons.stat(weapon, "recoil_recover") * interval)
		bloom = maxf(0.0, bloom - Weapons.stat(weapon, "bloom_recover") * interval)
	# crosshair
	draw_line(c - Vector2(6, 0), c + Vector2(6, 0), Color.WHITE, 1.0)
	draw_line(c - Vector2(0, 6), c + Vector2(0, 6), Color.WHITE, 1.0)
	var hp := Tuning.f("char.max_health")
	var per_shot := dmg / maxf(1.0, shots)
	var ttk := "-" if per_shot <= 0.0 else str(int(ceil(hp / per_shot)))
	_result = "%d / %d pellets hit   %.0f dmg   (%.0f per trigger pull, %s pulls to kill %d hp)\nview: %.1f deg tall   falloff x%.2f" % [
		hits, pellets, dmg, per_shot, ttk, int(hp), view_deg, Weapons.falloff(weapon, distance)]
	draw_string(get_theme_default_font(), Vector2(8, sz.y - 10), "%d m" % int(distance), HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
