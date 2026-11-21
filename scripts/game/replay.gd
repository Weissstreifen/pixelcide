class_name Replay
extends Node
## Round-end replays: the round's FARTHEST KILL and its COOLEST KILL (an air shot: the victim was in the air,
## or the killer shot from the air), each played back from the killer's eyes.
##
## Every client records what it sees (all fighters, projectiles and explosions) at RATE Hz into a short ring
## buffer. When someone kills someone, the seconds around the kill become a clip candidate; the best two of
## the round are kept. At the end of the round (online: MATCH over, offline: the frag limit) they play during
## the winner screen. A replay is only a picture: the live game goes on underneath (nobody can get hurt
## between rounds anyway) and nothing is sent over the network.

const RATE := 30.0
const KEEP := 5.0          # seconds in the ring buffer
const BEFORE := 3.0        # clip: seconds before the kill ...
const AFTER := 1.0         # ... and after it
const AIR_MIN := 1.2       # meters above the ground that count as "in the air"

var playing := false

var _frames: Array = []          # ring buffer: {t, f: {id: [pos, yaw, pitch, ducked, alive, weapon, hspeed, floor]}, p: [[kind, pos]], e: [[pos, radius]]}
var _looks := {}                 # fighter id -> [front, back, swaps, name]
var _t := 0.0
var _acc := 0.0
var _events: Array = []          # explosions since the last frame
var _pending: Array = []         # kills waiting for their AFTER seconds: [due_t, info]
var _farthest := {}              # best clips: {frames, killer, victim, title, score}
var _coolest := {}
var _ghosts := {}
var _proj_nodes: Array = []
var _cam: Camera3D
var _ui: CanvasLayer
var _title: Label
var _hidden: Array = []
var _play_token := 0


func _ready() -> void:
	_cam = Camera3D.new()
	_cam.fov = 90.0
	_cam.near = 0.03
	add_child(_cam)
	_ui = CanvasLayer.new()
	_ui.layer = 30
	_ui.visible = false
	add_child(_ui)
	for top in [true, false]:   # letterbox bars
		var bar := ColorRect.new()
		bar.color = Color(0, 0, 0, 0.85)
		bar.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		bar.custom_minimum_size = Vector2(0, 70)
		bar.offset_top = 0 if top else -70
		bar.offset_bottom = 70 if top else 0
		_ui.add_child(bar)
	_title = Label.new()
	_title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_title.offset_top = 14
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_constant_override("outline_size", 8)
	_title.add_theme_color_override("font_outline_color", Color.BLACK)
	_ui.add_child(_title)


## A new round: forget the clips.
func reset() -> void:
	stop()
	_farthest = {}
	_coolest = {}
	_pending.clear()
	_frames.clear()


func has_clips() -> bool:
	return not _farthest.is_empty() or not _coolest.is_empty()


# =========================================================================== recording

func record_explosion(pos: Vector3, radius: float) -> void:
	_events.append([pos, radius])


func _physics_process(delta: float) -> void:
	_t += delta
	if playing:
		return
	_acc += delta
	if _acc >= 1.0 / RATE:
		_acc = fmod(_acc, 1.0 / RATE)
		_frames.append(_snapshot())
		while not _frames.is_empty() and _t - float(_frames[0].t) > KEEP:
			_frames.pop_front()
	while not _pending.is_empty() and _t >= float(_pending[0][0]):
		_finish_clip(_pending.pop_front()[1])


func _snapshot() -> Dictionary:
	var g := Game.instance
	var fs := {}
	for f: Fighter in g.fighters:
		if not is_instance_valid(f) or f.is_dummy:
			continue
		var id := f.get_instance_id()
		if not _looks.has(id):
			_looks[id] = [f.paper.front_sprite, f.paper.back_sprite, f.paper.swaps]
		var on_floor := f.puppet_on_floor if f.puppet else f.is_on_floor()
		fs[id] = [f.global_position, f.yaw, f.pitch, f.ducked, f.alive, f.weapon, f.hspeed(), on_floor]
	var ps := []
	for n in g.get_children():
		if n is Bolt:
			ps.append(["bolt", n.global_position])
		elif n is Rocket:
			ps.append(["rocket", n.global_position])
		elif n is Saw:
			ps.append(["saw", n.global_position])
		elif n is Grenade:
			ps.append(["grenade", n.global_position])
	var fr := {"t": _t, "f": fs, "p": ps, "e": _events}
	_events = []
	return fr


## Someone killed someone: measure it now (distance, who was in the air), cut the clip AFTER s later.
func on_kill(killer: Fighter, victim: Fighter, weapon_id: String) -> void:
	if playing or killer == null or victim == null or killer == victim or victim.is_dummy:
		return
	if not is_instance_valid(killer) or not is_instance_valid(victim):
		return
	var dist := killer.eye_position().distance_to(victim.center())
	var v_air := _height(victim)
	var k_air := _height(killer)
	var info := {"t": _t, "killer": killer.get_instance_id(), "victim": victim.get_instance_id(),
		"kname": killer.display_name, "vname": victim.display_name, "dist": dist, "weapon": weapon_id,
		"v_air": v_air, "k_air": k_air}
	_pending.append([_t + AFTER, info])


## Height above the ground under a fighter (0 on the floor).
func _height(f: Fighter) -> float:
	var on_floor := f.puppet_on_floor if f.puppet else f.is_on_floor()
	if on_floor:
		return 0.0
	var from := f.global_position + Vector3.UP * 0.1
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 40.0, Fighter.LAYER_WORLD)
	var hit := f.get_world_3d().direct_space_state.intersect_ray(q)
	return 40.0 if hit.is_empty() else from.y - float(hit.position.y)


func _finish_clip(info: Dictionary) -> void:
	var frames: Array = _frames.filter(func(fr: Dictionary) -> bool: return float(fr.t) >= float(info.t) - BEFORE)
	if frames.size() < 10:
		return
	var clip := info.duplicate()
	clip["frames"] = frames
	var weapon := Game.instance._weapon_name(str(info.weapon))
	# farthest kill
	clip["score"] = float(info.dist)
	clip["title"] = "FARTHEST KILL   %s  >  %s   %d m  (%s)" % [PlayerName.plain(info.kname), PlayerName.plain(info.vname), int(info.dist), weapon]
	if _farthest.is_empty() or float(info.dist) > float(_farthest.score):
		_farthest = clip.duplicate()
	# coolest kill: an air shot (victim in the air) or a kill from the air
	var v_air := float(info.v_air)
	var k_air := float(info.k_air)
	if v_air >= AIR_MIN or k_air >= AIR_MIN * 1.5:
		var cool := clip.duplicate()
		cool["score"] = v_air * 2.0 + k_air + float(info.dist) * 0.05
		var what := "AIR SHOT" if v_air >= AIR_MIN else "KILL FROM THE AIR"
		cool["title"] = "%s   %s" % [what, PlayerName.plain(info.kname)]   # no numbers: just watch it
		if _coolest.is_empty() or float(cool.score) > float(_coolest.score):
			_coolest = cool


# =========================================================================== playback

## The round is over: play the clips (each ~4 s) if they fit into `seconds`; `done` afterwards.
func play_round_end(seconds: float, delay := 2.5) -> void:
	_play_token += 1
	var token := _play_token
	# wait first: the round's last kill (often the one that ended it) is still being recorded for AFTER s
	await get_tree().create_timer(delay).timeout
	if token != _play_token:
		return
	var clips := []
	if not _farthest.is_empty():
		clips.append(_farthest)
	if not _coolest.is_empty():
		if not _farthest.is_empty() and is_equal_approx(float(_coolest.t), float(_farthest.t)):
			clips = [_coolest]   # the same kill is both: show it once, as the cool one
		else:
			clips.append(_coolest)
	var left := seconds - delay
	for clip in clips:
		var length := BEFORE + AFTER
		if token != _play_token or left < length + 0.3:
			break
		await _play_clip(clip, token)
		left -= length
	if token == _play_token:
		stop()


func stop() -> void:
	_play_token += 1
	if not playing:
		return
	playing = false
	_clear_visuals()
	_ui.visible = false
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = true
	_hidden.clear()
	var g := Game.instance
	if g and g.player_controller:
		g.player_controller.camera.current = true
		g.player_controller.input_enabled = true
	if g and g.hud:
		g.hud.visible = true


func _play_clip(clip: Dictionary, token: int) -> void:
	var g := Game.instance
	playing = true
	_clear_visuals()
	# hide the live world's fighters and projectiles, the HUD; the replay camera takes over
	for n in g.get_children():
		if (n is Fighter or n is Bolt or n is Rocket or n is Saw or n is Grenade or n is Corpse) and n.visible:
			n.visible = false
			_hidden.append(n)
	g.hud.visible = false
	g.player_controller.input_enabled = false
	_cam.current = true
	_ui.visible = true
	_title.text = clip.title
	var frames: Array = clip.frames
	var t0 := float(frames[0].t)
	var t_end := float(frames[frames.size() - 1].t)
	var start := Time.get_ticks_msec() / 1000.0
	var fi := 0
	var spark_done := false
	while token == _play_token:
		var now := t0 + (Time.get_ticks_msec() / 1000.0 - start)
		if now > t_end:
			break
		while fi < frames.size() - 2 and float(frames[fi + 1].t) <= now:
			fi += 1
			for e in frames[fi].e:
				g.effects.explosion(e[0], e[1])
		var a: Dictionary = frames[fi]
		var b: Dictionary = frames[mini(fi + 1, frames.size() - 1)]
		var k := clampf((now - float(a.t)) / maxf(0.001, float(b.t) - float(a.t)), 0.0, 1.0)
		_show_frame(a, b, k, clip)
		if not spark_done and now >= float(clip.t):
			spark_done = true
			var vs: Array = a.f.get(clip.victim, [])
			if not vs.is_empty():
				g.effects.spark(vs[0] + Vector3.UP * 0.9, 1.2)
		await get_tree().process_frame
	_clear_visuals()


func _show_frame(a: Dictionary, b: Dictionary, k: float, clip: Dictionary) -> void:
	var seen := {}
	for id in a.f:
		var fa: Array = a.f[id]
		var fb: Array = b.f.get(id, fa)
		seen[id] = true
		var ghost: PaperBody = _ghosts.get(id)
		if ghost == null:
			ghost = PaperBody.new()
			add_child(ghost)
			var look: Array = _looks.get(id, ["char_front", "char_back", {}])
			ghost.setup(look[0], look[1], look[2])
			_ghosts[id] = ghost
		var pos: Vector3 = (fa[0] as Vector3).lerp(fb[0], k)
		var yaw := lerp_angle(float(fa[1]), float(fb[1]), k)
		var pitch := lerpf(float(fa[2]), float(fb[2]), k)
		ghost.visible = bool(fa[4]) and id != clip.killer   # we look through the killer's eyes
		ghost.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
		ghost.set_held_weapon(str(fa[5]))
		ghost.animate(get_process_delta_time(), bool(fa[3]), bool(fa[7]), float(fa[6]))
		if id == clip.killer:
			var eye := pos + Vector3.UP * ghost.eye_height(bool(fa[3]))
			_cam.global_transform = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), eye)
	for id in _ghosts.keys():
		if not seen.has(id):
			_ghosts[id].visible = false
	# projectiles: little sprites where they were
	var ps: Array = a.p
	while _proj_nodes.size() < ps.size():
		var m := MeshInstance3D.new()
		m.mesh = QuadMesh.new()
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_proj_nodes.append(m)
	for i in _proj_nodes.size():
		var m: MeshInstance3D = _proj_nodes[i]
		m.visible = i < ps.size()
		if not m.visible:
			continue
		var kind: String = ps[i][0]
		if m.get_meta("kind", "") != kind:
			m.set_meta("kind", kind)
			m.material_override = Tiles.sprite_material(Tiles.texture(kind), true, true)
			(m.mesh as QuadMesh).size = Vector2.ONE * (0.45 if kind == "saw" else 0.3)
		m.global_position = ps[i][1]


func _clear_visuals() -> void:
	for id in _ghosts:
		_ghosts[id].queue_free()
	_ghosts.clear()
	for m in _proj_nodes:
		m.queue_free()
	_proj_nodes.clear()
