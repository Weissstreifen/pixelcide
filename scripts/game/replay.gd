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
## Playback is easy to follow: the lead-up runs at normal speed, the shot itself in slow motion (from the
## moment the killing projectile leaves until just after the kill), and the camera leaves the killer's eyes to
## chase that projectile; when it hits, the camera stays there and turns to the victim.

const RATE := 30.0
const KEEP := 5.0          # seconds in the ring buffer
const BEFORE := 3.0        # clip: seconds before the kill ...
const AFTER := 1.0         # ... and after it
const AIR_MIN := 1.2       # meters above the ground that count as "in the air"
const PRE_ROLL := 1.5      # playback starts this long (clip time) before the killing shot leaves
const SLOW_SPAN := 3.0     # the slow-motion part should take about this long (real seconds) ...
const SLOW_MIN := 0.25     # ... at a speed between these
const SLOW_MAX := 0.6
const RAMP := 0.15         # clip seconds to ease in and out of slow motion
const TAIL := 0.8          # clip seconds shown after the kill
const CHASE_BACK := 1.4    # chase camera: meters behind the projectile ...
const CHASE_UP := 0.25     # ... and above it
const PROJ_KIND := {"crossbow": "bolt", "rocket": "rocket", "saw": "saw", "grenade": "grenade"}

var playing := false

var _frames: Array = []          # ring buffer: {t, f: {id: [pos, yaw, pitch, ducked, alive, weapon, hspeed, floor]}, p: [[kind, pos, id, shooter_id, stuck]], e: [[pos, radius]]}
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
var _cam_mode := ""              # "eye", "chase", "hold" (the camera smooths between them)
var _chase_dir := Vector3.FORWARD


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
	UiStyle.text(_title, 30)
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
		var kind := ""
		var src: Variant = null   # untyped: the shooter may have left (a freed instance)
		if n is Bolt:
			kind = "bolt"
			src = n.shooter
		elif n is Rocket:
			kind = "rocket"
			src = n.shooter
		elif n is Saw:
			kind = "saw"
			src = n.shooter
		elif n is Grenade:
			kind = "grenade"
			src = n.thrower
		if kind != "":
			var oid: int = src.get_instance_id() if is_instance_valid(src) else 0
			ps.append([kind, n.global_position, n.get_instance_id(), oid, n is Bolt and n.stuck])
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
	_find_shot(clip)
	var weapon := Game.instance._weapon_name(str(info.weapon))
	# farthest kill
	clip["score"] = float(info.dist)
	clip["title"] = "FARTHEST KILL   %s   %d m  (%s)" % [PlayerName.plain(info.kname), int(info.dist), weapon]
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


## Which projectile made the kill: the killer's projectile of the weapon's kind whose last flying position
## (before the kill) is closest to the victim. Stores proj (id), fire_t, hit_t, vpos (victim at the kill).
func _find_shot(clip: Dictionary) -> void:
	var frames: Array = clip.frames
	var kill_t := float(clip.t)
	var vpos = null
	for fr: Dictionary in frames:
		if float(fr.t) > kill_t + 0.05:
			break
		var v: Array = fr.f.get(clip.victim, [])
		if not v.is_empty():
			vpos = v[0]
	clip["vpos"] = vpos
	var kind: String = PROJ_KIND.get(str(clip.weapon), "")
	if kind == "" or vpos == null:
		return
	var first := {}   # projectile id -> first time seen flying
	var last := {}    # id -> [time, position] last seen flying (up to the kill)
	for fr: Dictionary in frames:
		if float(fr.t) > kill_t + 0.05:
			break
		for p: Array in fr.p:
			if p.size() < 5 or p[0] != kind or int(p[3]) != int(clip.killer) or bool(p[4]):
				continue
			if not first.has(p[2]):
				first[p[2]] = float(fr.t)
			last[p[2]] = [float(fr.t), p[1]]
	var best := -1
	var best_d := INF
	for id in last:
		if kill_t - float(last[id][0]) > 0.6:
			continue   # an older shot that went elsewhere
		var d := (last[id][1] as Vector3).distance_to(vpos + Vector3.UP * 0.9)
		if d < best_d:
			best_d = d
			best = id
	if best == -1:
		return
	clip["proj"] = best
	clip["fire_t"] = first[best]
	clip["hit_t"] = float(last[best][0])


## Where playback starts and how fast it runs (clip seconds per real second) around clip time `t`.
func _clip_start(clip: Dictionary) -> float:
	var t0 := float(clip.frames[0].t)
	return maxf(t0, float(clip.get("fire_t", float(clip.t) - 0.5)) - PRE_ROLL)


func _clip_end(clip: Dictionary) -> float:
	return minf(float(clip.frames[clip.frames.size() - 1].t), float(clip.t) + TAIL)


func _slow_window(clip: Dictionary) -> Vector3:   # x: from, y: to, z: speed
	var a := float(clip.get("fire_t", float(clip.t) - 0.5)) - 0.1
	var b := float(clip.t) + 0.4
	return Vector3(a, b, clampf((b - a) / SLOW_SPAN, SLOW_MIN, SLOW_MAX))


func _speed(t: float, w: Vector3) -> float:
	var k := 0.0   # 0 inside the window (speed w.z), easing to 1 (full speed) within RAMP outside it
	if t < w.x:
		k = clampf((w.x - t) / RAMP, 0.0, 1.0)
	elif t > w.y:
		k = clampf((t - w.y) / RAMP, 0.0, 1.0)
	return lerpf(w.z, 1.0, smoothstep(0.0, 1.0, k))


## Real seconds a clip takes to play.
func clip_length(clip: Dictionary) -> float:
	var w := _slow_window(clip)
	var t := _clip_start(clip)
	var end := _clip_end(clip)
	var real := 0.0
	var dt := 1.0 / 60.0
	while t < end:
		t += dt * _speed(t, w)
		real += dt
	return real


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
		var length := clip_length(clip)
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
	var t_end := _clip_end(clip)
	var w := _slow_window(clip)
	var now := _clip_start(clip)
	var fi := 0
	var spark_done := false
	_cam_mode = ""
	while token == _play_token:
		var speed := _speed(now, w)
		now += get_process_delta_time() * speed
		if now > t_end:
			break
		while fi < frames.size() - 2 and float(frames[fi + 1].t) <= now:
			fi += 1
			for e in frames[fi].e:
				g.effects.explosion(e[0], e[1])
		var a: Dictionary = frames[fi]
		var b: Dictionary = frames[mini(fi + 1, frames.size() - 1)]
		var k := clampf((now - float(a.t)) / maxf(0.001, float(b.t) - float(a.t)), 0.0, 1.0)
		_show_frame(a, b, k, clip, speed, now)
		if not spark_done and now >= float(clip.t):
			spark_done = true
			var vs: Array = a.f.get(clip.victim, [])
			if not vs.is_empty():
				g.effects.spark(vs[0] + Vector3.UP * 0.9, 1.2)
		await get_tree().process_frame
	_clear_visuals()


func _show_frame(a: Dictionary, b: Dictionary, k: float, clip: Dictionary, speed: float, now: float) -> void:
	var seen := {}
	var eye_xf := Transform3D()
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
		ghost.animate(get_process_delta_time() * speed, bool(fa[3]), bool(fa[7]), float(fa[6]))
		if id == clip.killer:
			var eye := pos + Vector3.UP * ghost.eye_height(bool(fa[3]))
			eye_xf = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), eye)
	for id in _ghosts.keys():
		if not seen.has(id):
			_ghosts[id].visible = false
	# projectiles: little sprites where they were (between the two frames, so slow motion stays smooth)
	var ps: Array = a.p
	var b_pos := {}
	for p: Array in b.p:
		if p.size() > 2:
			b_pos[p[2]] = p[1]
	var shot_pos = null   # the killing projectile, now
	var shot_dir := Vector3.ZERO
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
		var pa: Vector3 = ps[i][1]
		var pid = ps[i][2] if ps[i].size() > 2 else null
		var pb: Vector3 = b_pos.get(pid, pa)
		m.global_position = pa.lerp(pb, k)
		if pid != null and pid == clip.get("proj", -1) and not bool(ps[i][4]):
			shot_pos = m.global_position
			shot_dir = pb - pa
	_place_camera(clip, eye_xf, shot_pos, shot_dir, now)


## The killer's eyes until the shot leaves, then chasing the shot, then (after the hit) watching the victim.
func _place_camera(clip: Dictionary, eye_xf: Transform3D, shot_pos, shot_dir: Vector3, now: float) -> void:
	var mode := "eye"
	if shot_pos != null:
		mode = "chase"
	elif clip.has("proj") and now >= float(clip.fire_t):
		mode = "hold"
	var target := eye_xf
	if mode == "chase":
		if shot_dir.length() > 0.001:
			_chase_dir = _chase_dir.slerp(shot_dir.normalized(), 0.35) if _cam_mode == "chase" else shot_dir.normalized()
		var back := minf(CHASE_BACK, (shot_pos as Vector3).distance_to(eye_xf.origin))
		var pos: Vector3 = shot_pos - _chase_dir * back + Vector3.UP * CHASE_UP * (back / CHASE_BACK)
		target = _look(pos, shot_pos + _chase_dir * 6.0)
	elif mode == "hold":
		var at = clip.get("vpos")
		target = _cam.global_transform if at == null else _look(_cam.global_position, at + Vector3.UP * 0.9)
	if _cam_mode == "" or (mode == "eye" and _cam_mode == "eye"):
		_cam.global_transform = target
	else:
		var f := 1.0 - exp(-(14.0 if mode == "chase" else 6.0) * get_process_delta_time())
		_cam.global_transform = _cam.global_transform.interpolate_with(target, f).orthonormalized()
	_cam_mode = mode


func _look(from: Vector3, at: Vector3) -> Transform3D:
	var d := at - from
	if d.length() < 0.01:
		return Transform3D(_cam.global_basis, from)
	var up := Vector3.UP if absf(d.normalized().y) < 0.98 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(d, up), from)


func _clear_visuals() -> void:
	for id in _ghosts:
		_ghosts[id].queue_free()
	_ghosts.clear()
	for m in _proj_nodes:
		m.queue_free()
	_proj_nodes.clear()
