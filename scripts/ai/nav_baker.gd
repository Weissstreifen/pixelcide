class_name NavBaker
extends Node
## Bakes `levels/<name>.nav`: puts standing points on every walkable top surface (plus spawns, pickups,
## waypoints and jump pads), then tests every nearby pair with real fighters and the real movement code
## (NavManeuver: walk, then jump, then duck jump). Only links a fighter actually made are kept.
##
## Run: godot --headless --path . --fixed-fps 120 -- --bake-nav levels/arena_01.level
## (--fixed-fps makes the test runs go as fast as the machine can simulate them.)

const SPACING := 4.0          # grid spacing of points on big surfaces
const SLOTS := 96             # test fighters running at the same time
const NEAR := 6.2             # max horizontal distance for links on the same level
const NEAR_UP := 9.0          # max horizontal distance for links that change height
const PAD_RANGE := 34.0
const KINDS := ["walk", "jump", "duck"]

var level: LevelBuilder
var level_path := ""
var graph := NavGraph.new()
var _is_pad: Array[bool] = []
var _queue: Array = []        # [from, to, kind_index]
var _slots: Array = []        # BakeSlot
var _done_pairs := {}         # "a>b" -> true when a link was found
var _tests := 0
var _found := 0
var _started_ms := 0
var _total := 0


class BakeSlot:
	extends Node
	var fighter: Fighter
	var man := NavManeuver.new()
	var busy := false
	var from := 0
	var to := 0
	var kind_i := 0
	var t := 0.0
	var limit := 0.0
	var best := INF
	var best_t := 0.0

	func update_input(f: Fighter, delta: float) -> void:
		var c := f.cmd
		c.look_abs = true
		c.pitch = 0.0
		c.fire = false
		c.grenade = false
		if not busy:
			c.yaw = f.yaw
			c.move = Vector2.ZERO
			c.jump = false
			c.crouch = false
			return
		var dir := man.move_dir(f)
		if dir != Vector3.ZERO:
			c.yaw = atan2(-dir.x, -dir.z)
		else:
			c.yaw = f.yaw
		man.drive(f, dir, delta)

	func speed_mult() -> float:
		return Tuning.f("bots.speed_mult")


func bake(p_level: LevelBuilder, p_path: String) -> void:
	level = p_level
	level_path = p_path
	_started_ms = Time.get_ticks_msec()
	_make_points()
	_make_candidates()
	_total = _queue.size()
	print("[nav] %d points, %d candidate links" % [graph.points.size(), _total])
	for k in SLOTS:
		var f := Fighter.new()
		f.name = "Probe%d" % k
		get_parent().add_child(f)
		f.setup("Probe", k)
		f.visible = false
		var s := BakeSlot.new()
		f.add_child(s)
		s.fighter = f
		f.controller = s
		f.global_position = Vector3(0, -500 - k * 4, 0)   # parked out of the way
		_slots.append(s)


# --------------------------------------------------------------------------- points

func _make_points() -> void:
	var space := level.get_world_3d().direct_space_state
	var cands: Array = []   # [pos, is_pad]
	for p in level.pads:
		cands.append([p[0], true])
	for t in level.teleporters:
		cands.append([t.global_position, false, true])   # forced: never merged away
		cands.append([t.exit_point(), false, true])
	for s in level.spawns:
		cands.append([s[0], false])
	for p in level.pickups:
		cands.append([p.global_position, false])
	for w in level.waypoints:
		cands.append([w, false])
	for b in level.solid_boxes():
		var xf: Transform3D = b[0]
		var size: Vector3 = b[1]
		var up := xf.basis.y.normalized()
		if up.y < 0.72:   # steeper than ~44 deg: not walkable
			continue
		var ax := xf.basis.x.normalized()
		var az := xf.basis.z.normalized()
		var top := xf.origin + up * size.y * 0.5
		var inset := minf(0.45, minf(size.x, size.z) * 0.25)   # narrow planks keep a middle line
		var w := size.x - inset * 2.0
		var d := size.z - inset * 2.0
		if w < 0.2 or d < 0.2:
			continue
		var nx := maxi(1, int(round(w / SPACING)) + 1) if w > SPACING * 0.75 else 1
		var nz := maxi(1, int(round(d / SPACING)) + 1) if d > SPACING * 0.75 else 1
		for i in nx:
			for j in nz:
				var u := 0.0 if nx == 1 else (float(i) / (nx - 1) - 0.5) * w
				var v := 0.0 if nz == 1 else (float(j) / (nz - 1) - 0.5) * d
				var pt := top + ax * u + az * v
				# if it doesn't fit (a post, a wall corner), try closer to the middle of the surface
				cands.append([pt, false, false, [pt.lerp(top, 0.5), top]])
	# ramp tiles (stairs between floors): a point in the middle of every ramp cell
	var d := level.data
	if d:
		for y in d.sy:
			for z in d.sz:
				for x in d.sx:
					var ch := d.get_cell(x, y, z)
					if ch != LevelData.AIR and d.shape_of(ch) != "block":
						cands.append([d.cell_center(x, y, z) + Vector3(0, d.cell_h * 0.5, 0), false])
	var capsule := CapsuleShape3D.new()
	capsule.radius = Fighter.RADIUS
	var h := 16 * Tuning.f("char.pixel_size")
	capsule.height = h
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.collision_mask = Fighter.LAYER_WORLD
	var next_id := 1
	for c in cands:
		var tries: Array = [c[0]]
		if c.size() > 3:
			tries.append_array(c[3])
		var p := Vector3.INF
		for t: Vector3 in tries:
			# drop onto the surface below
			var ray := PhysicsRayQueryParameters3D.create(t + Vector3.UP * 0.6, t + Vector3.DOWN * 3.0, Fighter.LAYER_WORLD)
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y < 0.72:
				continue
			# room to stand
			q.transform = Transform3D(Basis(), hit.position + Vector3.UP * (h * 0.5 + 0.08))
			if space.intersect_shape(q, 1).is_empty():
				p = hit.position
				break
		if p == Vector3.INF:
			continue
		var dup := false
		for o in graph.points:
			if o.distance_to(p) < 1.4:
				dup = true
				break
		if dup and not c[1] and not (c.size() > 2 and c[2]):
			continue
		graph.add_node(next_id, p)
		_is_pad.append(c[1])
		next_id += 1


func _make_candidates() -> void:
	var n := graph.points.size()
	for a in n:
		var pa := graph.points[a]
		for b in n:
			if a == b:
				continue
			var pb := graph.points[b]
			var flat := Vector2(pb.x - pa.x, pb.z - pa.z).length()
			var dy := pb.y - pa.y
			var ok := false
			if _is_pad[a]:
				ok = flat <= PAD_RANGE and dy > -3.0 and dy < 16.0 and flat > 1.0
			elif absf(dy) < 0.4:
				ok = flat <= NEAR
			else:
				ok = flat <= NEAR_UP and dy < 3.2 and dy > -14.0
			if ok:
				_queue.append([a, b, 0])
	# nearest first: they finish fast and make the progress output honest
	_queue.sort_custom(func(x: Array, y: Array) -> bool:
		return graph.points[x[0]].distance_squared_to(graph.points[x[1]]) > graph.points[y[0]].distance_squared_to(graph.points[y[1]]))


# --------------------------------------------------------------------------- test runs

func _physics_process(delta: float) -> void:
	if _slots.is_empty():
		return
	var idle := 0
	for s: BakeSlot in _slots:
		if s.busy:
			_check(s, delta)
		if not s.busy:
			if _queue.is_empty():
				idle += 1
			else:
				_start(s, _queue.pop_back())
	if idle == _slots.size():
		_finish()


func _start(s: BakeSlot, job: Array) -> void:
	var a: int = job[0]
	var b: int = job[1]
	var from := graph.points[a]
	var to := graph.points[b]
	var dir := Vector3(to.x - from.x, 0, to.z - from.z).normalized()
	var f := s.fighter
	f.spawn_at(from + Vector3.UP * 0.05, atan2(-dir.x, -dir.z))
	# bots arrive at a node already moving toward the next one
	f.velocity = dir * Tuning.f("move.speed") * Tuning.f("bots.speed_mult") * 0.5
	s.from = a
	s.to = b
	s.kind_i = job[2]
	var kind: String = "pad" if _is_pad[a] else KINDS[s.kind_i]
	s.man.start("walk" if kind == "pad" else kind, to)
	s.man.kind = "walk" if kind == "pad" else kind
	s.t = 0.0
	var flat := Vector2(to.x - from.x, to.z - from.z).length()
	s.limit = 1.2 + flat / 5.0 + maxf(0.0, to.y - from.y) * 0.4
	s.best = INF
	s.best_t = 0.0
	s.busy = true
	_tests += 1


func _check(s: BakeSlot, delta: float) -> void:
	s.t += delta
	var f := s.fighter
	var to := graph.points[s.to]
	var from := graph.points[s.from]
	var p := f.global_position
	var flat := Vector2(to.x - p.x, to.z - p.z).length()
	if flat < 0.8 and absf(p.y - to.y) < 0.5 and f.is_on_floor():
		_record(s, true)
		return
	# onto a jump pad: it launches us the moment we touch it, so reaching it is arriving
	if _is_pad[s.to] and flat < 1.4 and absf(p.y - to.y) < 1.5:
		_record(s, true)
		return
	if flat < s.best - 0.1:
		s.best = flat
		s.best_t = s.t
	var lowest := minf(from.y, to.y)
	var stalled := s.t - s.best_t > 0.9 and not _is_pad[s.from]
	if s.t > s.limit or p.y < lowest - 2.5 or not f.alive or stalled:
		_record(s, false)


func _record(s: BakeSlot, ok: bool) -> void:
	s.busy = false
	var f := s.fighter
	f.global_position = Vector3(0, -500 - _slots.find(s) * 4, 0)
	f.velocity = Vector3.ZERO
	if ok:
		var kind: String = "pad" if _is_pad[s.from] else KINDS[s.kind_i]
		var a := graph.points[s.from]
		var b := graph.points[s.to]
		if kind == "walk" and b.y < a.y - 1.0:
			kind = "drop"
		graph.links[s.from].append([s.to, kind, s.t])
		_found += 1
	elif not _is_pad[s.from] and s.kind_i + 1 < KINDS.size():
		_queue.append([s.from, s.to, s.kind_i + 1])
	if _tests % 2000 == 0:
		print("[nav] %d tests, %d links, %d queued" % [_tests, _found, _queue.size()])


## Teleporters are not tested: stepping on one always works. Link each pad to the exit of its target.
func _teleport_links() -> void:
	for t in level.teleporters:
		var dest := level.teleporter_named(t.target)
		if dest == null:
			continue
		var a := _nearest_point(t.global_position)
		var b := _nearest_point(dest.exit_point())
		if a >= 0 and b >= 0 and a != b:
			graph.links[a].append([b, "teleport", 0.2])


func _nearest_point(p: Vector3) -> int:
	var best := -1
	var best_d := 1.5
	for i in graph.points.size():
		var d := graph.points[i].distance_to(p)
		if d < best_d:
			best_d = d
			best = i
	return best


func _finish() -> void:
	_teleport_links()
	_prune()
	var out := NavGraph.nav_path_for(level_path)
	graph.save(out)
	print("[nav] wrote %s: %d nodes, %d links, %d tests in %.1f s" % [
		out, graph.points.size(), graph.link_count(), _tests, (Time.get_ticks_msec() - _started_ms) / 1000.0])
	for s in _slots:
		s.fighter.queue_free()
	_slots.clear()
	get_tree().quit()


## Drops nodes nobody can reach or leave (closed pockets), keeps the rest.
func _prune() -> void:
	var has_in := {}
	for i in graph.points.size():
		for l in graph.links[i]:
			has_in[l[0]] = true
	var keep := NavGraph.new()
	var map := {}
	for i in graph.points.size():
		if graph.links[i].size() > 0 or has_in.has(i):
			map[i] = keep.points.size() + 1
			keep.add_node(map[i], graph.points[i])
	for i in graph.points.size():
		if not map.has(i):
			continue
		for l in graph.links[i]:
			if map.has(l[0]):
				keep.add_link(map[i], map[l[0]], l[1], l[2])
	graph = keep
