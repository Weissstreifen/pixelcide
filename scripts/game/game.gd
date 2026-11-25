class_name Game
extends Node3D
## Root of a match: builds the world, spawns fighters, owns hitscan / explosions / effects,
## frag counting, respawns, mouse capture and the HUD + Feel Studio.

static var instance: Game

const BOT_NAMES := ["Pixel", "Texel", "Dither", "Raster", "Blit", "Palette",
	"Scanline", "Bitmap", "Sprite", "Quad", "Voxel", "Nibble"]

var level: LevelBuilder
var nav: NavGraph            # null if the level has no baked .nav file
var net: NetGame             # null when playing offline
var pause_menu: PauseMenu
var console: GameConsole
var debug_overlay: DebugOverlay
var announcer: Announcer
var replay: Replay
var _stuck_bolts := {}       # shooter key -> Array[Bolt], oldest first

## How the menu started this match: {"mode": "offline"/"online", "level", "host", "port", "name", "color"}.
static var launch := {}
var effects: Effects
var hud: Hud
var studio: FeelStudio
var player: Fighter
var player_controller: PlayerController
var fighters: Array[Fighter] = []
var _dummies: Array = []   # [Fighter, spot]
var _respawns: Array = []  # [Fighter, time_left]
var _match_over := 0.0
var _rng := RandomNumberGenerator.new()


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	_rng.randomize()
	InputSetup.register()   # default keys + the player's own bindings
	Settings.apply()        # mouse sensitivity from the options
	_build_environment()
	level = LevelBuilder.new()
	level.name = "Level"
	add_child(level)
	level.load_file(level_path())
	effects = Effects.new()
	effects.name = "Effects"
	add_child(effects)
	nav = NavGraph.load_for_level(level.file_path)

	var bake_arg := _arg_value("--bake-nav")
	if bake_arg != "":
		await get_tree().physics_frame
		await get_tree().physics_frame
		var baker := NavBaker.new()
		baker.name = "NavBaker"
		add_child(baker)
		baker.bake(level, level.file_path)
		return

	hud = Hud.new()
	add_child(hud)
	studio = FeelStudio.new()
	add_child(studio)
	studio.restart_requested.connect(restart)

	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	console = GameConsole.new()
	add_child(console)
	debug_overlay = DebugOverlay.new()
	add_child(debug_overlay)
	announcer = Announcer.new()
	add_child(announcer)
	replay = Replay.new()
	add_child(replay)

	# local player
	var online := _online_target()
	player = _make_fighter(PlayerName.clean(str(launch.get("name", "Player"))), int(launch.get("color", 0)))
	player_controller = PlayerController.new()
	player.add_child(player_controller)
	player_controller.attach(player)
	hud.bind(player, player_controller)

	if "--net-bot" in OS.get_cmdline_user_args():
		# test client: the bot AI plays our fighter (camera and HUD stay)
		var bc := BotController.new()
		player.add_child(bc)
		bc.attach(player)

	_spawn_dummies()
	if online.is_empty():
		restart()
	else:
		# online: no bots; the server spawns us
		player.alive = false
		player.visible = false
		net = NetGame.new()
		net.name = "Net"
		add_child(net)
		net.start(self, online.host, online.port, player.display_name, player.team)

	Tuning.changed.connect(_on_tuning)
	Tuning.reloaded.connect(func() -> void: Engine.time_scale = Tuning.f("game.time_scale"))
	Engine.time_scale = Tuning.f("game.time_scale")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if net == null:
		hud.message("Paper Arena  -  F1 opens the Feel Studio" if studio_allowed() else "Paper Arena", 4.0)
	var shots_dir := _arg_value("--net-shots")
	if shots_dir != "":
		_net_shots(shots_dir)

	if _arg_value("--dev-script") != "":   # dev: run a one-off test script (a Node script) in this match
		add_child(load(_arg_value("--dev-script")).new())
	if _arg_value("--viewpoints") != "":
		add_child(preload("res://scripts/dev/viewpoints.gd").new())
	if "--autoshot" in OS.get_cmdline_user_args():
		var shot := preload("res://scripts/dev/autoshot.gd").new()
		add_child(shot)


## {"host", "port"} when this match is online (menu or `--connect host:port`), else {}.
func _online_target() -> Dictionary:
	var addr := _arg_value("--connect")
	if addr == "" and launch.get("mode", "") == "online":
		addr = "%s:%d" % [launch.get("host", "127.0.0.1"), int(launch.get("port", 27500))]
	if addr == "":
		return {}
	if _arg_value("--name") != "":
		launch["name"] = _arg_value("--name")
	if _arg_value("--color") != "":
		launch["color"] = int(_arg_value("--color"))
	elif "--net-bot" in OS.get_cmdline_user_args() and addr != "":
		launch["color"] = randi() % Tiles.TEAM_COLORS.size()   # bots the server starts: a random color
	var parts := addr.rsplit(":", true, 1)
	return {"host": parts[0], "port": int(parts[1]) if parts.size() > 1 else 27500}


## Value of a user argument given as `--name value` or `--name=value` ("" if missing).
static func _arg_value(arg_name: String) -> String:
	var args := OS.get_cmdline_user_args()
	for k in args.size():
		if args[k].begins_with(arg_name + "="):
			return args[k].substr(arg_name.length() + 1)
		if args[k] == arg_name and k + 1 < args.size():
			return args[k + 1]
	return ""


## Release builds (export presets with the feature `release_build`) have no Feel Studio.
static func studio_allowed() -> bool:
	return not OS.has_feature("release_build")


## The level to load: `-- --level path` (or `--bake-nav path`) on the command line, else the default arena.
static func level_path() -> String:
	var p := _arg_value("--level")
	if p == "":
		p = _arg_value("--bake-nav")
	if p == "":
		p = str(launch.get("level", ""))
	if p == "":
		return "res://levels/atoll.level"
	if p.is_relative_path() and not p.begins_with("res://"):
		p = "res://" + p
	return p


func _on_tuning(key: String) -> void:
	if key == "game.time_scale":
		Engine.time_scale = Tuning.f("game.time_scale")


func _build_environment() -> void:
	add_environment(self)


## The world's look: the blocky sky, ambient light, haze, the sun with shadows. Also behind the main menu.
static func add_environment(parent: Node) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("29366f")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8a8fb8")
	env.ambient_light_energy = 0.7
	env.fog_enabled = true
	env.fog_light_color = Color("29366f")
	env.fog_density = 0.006
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	BlockySky.apply(env)   # the sky: square sun, blocky clouds (also sets the fog to the horizon haze)
	var we := WorldEnvironment.new()
	we.environment = env
	parent.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.0
	sun.light_color = Color("fff1e8")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	parent.add_child(sun)


func _make_fighter(p_name: String, team: int) -> Fighter:
	var f := Fighter.new()
	f.name = p_name
	add_child(f)
	f.setup(p_name, team)
	f.died.connect(_on_died.bind(f))
	fighters.append(f)
	return f


## Loads another level in place (joining a server that runs a different one).
func switch_level(path: String) -> void:
	clear_stuck_bolts()
	if announcer:
		announcer.reset()
	if replay:
		replay.reset()
	for d in _dummies:
		fighters.erase(d[0])
		d[0].queue_free()
	_dummies.clear()
	_respawns.clear()
	level.load_file(path)
	nav = NavGraph.load_for_level(level.file_path)
	_spawn_dummies()


## A fighter drawn from network states (NetGame gives it a RemoteController).
func add_remote(p_name: String, color: int) -> Fighter:
	return _make_fighter(p_name, color)


# =========================================================================== bots (offline: /bot add, /bot remove)

var _bot_delta := 0   # bots added (+) / removed (-) with /bot offline; kept when the match restarts


## Offline: one more bot (a free name, a free color), spawned right away. Returns its name ("" = none left).
func add_bot() -> String:
	if net:
		return ""
	var used := fighters.map(func(f: Fighter) -> String: return PlayerName.plain(f.display_name))
	var k := 0
	while k < BOT_NAMES.size() and BOT_NAMES[k] in used:
		k += 1
	if k >= BOT_NAMES.size():
		return ""
	var b := _make_fighter(BOT_NAMES[k], k + 1)
	var bc := BotController.new()
	b.add_child(bc)
	bc.attach(b)
	_spawn(b)
	_bot_delta += 1
	return BOT_NAMES[k]


## Offline: takes the bot called `bot_name` (any case) out of the match. Returns its name ("" = no such bot).
func remove_bot(bot_name: String) -> String:
	if net:
		return ""
	for f in fighters:
		var n := PlayerName.plain(f.display_name)
		if f.controller is BotController and n.to_lower() == bot_name.strip_edges().to_lower():
			_respawns = _respawns.filter(func(e: Array) -> bool: return e[0] != f)
			remove_fighter(f)
			_bot_delta -= 1
			return n
	return ""


func bot_names() -> Array:
	return fighters.filter(func(f: Fighter) -> bool: return f.controller is BotController) \
		.map(func(f: Fighter) -> String: return PlayerName.plain(f.display_name))


func remove_fighter(f: Fighter) -> void:
	clear_stuck_bolts(f)
	fighters.erase(f)
	f.queue_free()


func _spawn_dummies() -> void:
	for spot in level.dummy_spots:
		var f := _make_fighter("Dummy", 8)
		f.is_dummy = true
		f.spawn_at(spot[0], spot[1])
		if spot[2] == "duck":
			f.cmd.crouch = true
		f.damaged.connect(_on_dummy_damaged.bind(f))
		_dummies.append([f, spot])


## (Re)start the match: rebuild bots from tuning, reset scores, respawn everyone.
func restart() -> void:
	if net:
		return   # the server runs online matches
	for f in fighters.duplicate():
		if f.controller is BotController:
			fighters.erase(f)
			f.queue_free()
	_respawns = _respawns.filter(func(e: Array) -> bool: return is_instance_valid(e[0]) and e[0].is_dummy)
	clear_stuck_bolts()
	if announcer:
		announcer.reset()
	if replay:
		replay.reset()
	for node in get_children():
		if node is Grenade and not is_instance_valid(node.thrower):
			node.queue_free()
	var n := Tuning.i("bots.count")
	if level.data and level.data.bots >= 0:
		n = level.data.bots   # the level says how many (e.g. none in Movement Lab)
	n = clampi(n + _bot_delta, 0, BOT_NAMES.size())   # plus / minus the bots added / removed with /bot
	for k in n:
		var b := _make_fighter(BOT_NAMES[k % BOT_NAMES.size()], k + 1)
		var bc := BotController.new()
		b.add_child(bc)
		bc.attach(b)
	for f in fighters:
		if f.is_dummy:
			continue
		f.frags = 0
		f.deaths = 0
		_spawn(f)
	_match_over = 0.0


func _spawn(f: Fighter) -> void:
	# farthest spawn from living enemies (with a bit of randomness), among the spawns this fighter may use
	var usable := spawns_for(f.squad)
	var best: Array = usable[0]
	var best_score := -INF
	for s in usable:
		var nearest := 1000.0
		for o in fighters:
			if o != f and o.alive and not o.is_dummy:
				nearest = minf(nearest, o.global_position.distance_to(s[0]))
		var score := nearest + _rng.randf_range(0.0, 8.0)
		if score > best_score:
			best_score = score
			best = s
	f.spawn_at(best[0] + Vector3(0, 0.05, 0), best[1])


## The spawns of a team: free for all (squad 0) uses every spawn; in a team mode team 1 only spawns on
## team 1 spawns, team 2 on team 2 spawns (a level without spawns for that team: every spawn).
func spawns_for(squad: int) -> Array:
	if squad == 0:
		return level.spawns
	var own: Array = level.spawns.filter(func(s: Array) -> bool: return int(s[2]) == squad)
	return own if not own.is_empty() else level.spawns


func _on_died(killer: Fighter, weapon_id: String, victim: Fighter) -> void:
	if announcer:
		announcer.on_kill(killer, victim)
	if replay:
		replay.on_kill(killer, victim, weapon_id)
	if weapon_id == "crossbow":
		# pinned to the wall behind: the bolt's direction, or from the killer if we never saw the bolt
		var dir := victim.last_hit_dir
		if Time.get_ticks_msec() - victim.last_hit_ms > 1500 or dir.length() < 0.1:
			dir = (victim.center() - killer.eye_position()).normalized() if killer else -victim.forward()
		Corpse.spawn(victim, dir)
	if victim.is_dummy:
		hud.feed("Dummy down (%s)" % _weapon_name(weapon_id))
		_respawns.append([victim, 0.6])
		return
	if net:
		# online the server keeps score and respawns; just tell what happened
		if killer == null or killer == victim:
			hud.feed(_death_line(null, victim, weapon_id))
		else:
			hud.feed(_death_line(killer, victim, weapon_id))
		_death_burst(victim)
		return
	var text := ""
	if killer == null or killer == victim:
		victim.frags -= 1
		text = _death_line(null, victim, weapon_id)
	else:
		killer.frags += 1
		text = _death_line(killer, victim, weapon_id)
		var limit := Tuning.i("game.frag_limit")
		if limit > 0 and killer.frags >= limit and _match_over <= 0.0:
			# winner screen; with replays of the round's best kills when there are some
			_match_over = 15.0
			hud.message("%s wins the match!" % PlayerName.plain(killer.display_name), _match_over)
			if replay:
				replay.play_round_end(_match_over)
	hud.feed(text)
	_death_burst(victim)
	_respawns.append([victim, Tuning.f("char.respawn_time")])


## A kill feed line (BBCode: names keep their colors) with the weapon as an icon: {icon:crossbow} is
## assets/sprites/killfeed_crossbow.png (also rocket, grenade, saw, fall).
func _death_line(killer: Fighter, victim: Fighter, weapon_id: String) -> String:
	var icon := "{icon:%s}" % (weapon_id if weapon_id in ["crossbow", "rocket", "grenade", "saw"] else "fall")
	if killer == null or killer == victim:
		return "%s  %s" % [icon, victim.display_name]
	return "%s  %s  %s" % [killer.display_name, icon, victim.display_name]


## /name in the console (and the menu): BBCode allowed, cleaned; online everyone sees it.
func set_player_name(raw: String) -> void:
	var n := PlayerName.clean(raw)
	if PlayerName.plain(n) == "":
		return
	player.display_name = n
	launch["name"] = raw
	var cfg := ConfigFile.new()
	cfg.load("user://player.cfg")
	cfg.set_value("player", "name", raw)
	cfg.save("user://player.cfg")
	if net:
		net.send_name(n)
	console.add_line("You are now " + n)


func _death_burst(victim: Fighter) -> void:
	effects.spark(victim.center(), 1.2)


func _weapon_name(id: String) -> String:
	if id == "grenade":
		return "Grenade"
	if id == "rocket":
		return "Rocket"
	if id == "crossbow":
		return "Crossbow"
	if id == "saw":
		return "Saw"
	return Weapons.NAMES.get(id, id)


func _on_dummy_damaged(amount: float, _attacker: Fighter, dummy: Fighter) -> void:
	var l := Label3D.new()
	l.text = str(int(round(amount)))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 63            # Monocraft: whole pixels at multiples of 9
	l.pixel_size = 0.006
	l.outline_size = 14
	l.outline_modulate = UiStyle.OUTLINE
	l.modulate = Color("ffec27") if amount >= 30.0 else Color.WHITE
	add_child(l)
	l.global_position = dummy.center() + Vector3(_rng.randf_range(-0.4, 0.4), 1.0, 0)
	var tw := l.create_tween()
	tw.tween_property(l, "global_position:y", l.global_position.y + 1.2, 0.8)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)


func _process(delta: float) -> void:
	Tiles.poll(delta)
	# a fighter freed without remove_fighter() must not stay in the list (typed loops over it fail)
	for k in range(fighters.size() - 1, -1, -1):
		if not is_instance_valid(fighters[k]) or fighters[k].is_queued_for_deletion():
			fighters.remove_at(k)


func _physics_process(delta: float) -> void:
	for k in range(_respawns.size() - 1, -1, -1):
		_respawns[k][1] -= delta
		if _respawns[k][1] <= 0.0:
			var f: Fighter = _respawns[k][0]
			_respawns.remove_at(k)
			if not is_instance_valid(f):
				continue
			if f.is_dummy:
				for d in _dummies:
					if d[0] == f:
						f.spawn_at(d[1][0], d[1][1])
			else:
				_spawn(f)
	var spin := Tuning.f("game.dummy_spin") * TAU * delta
	for d in _dummies:
		if d[1][2] == "spin":
			d[0].yaw += spin
	if _match_over > 0.0:
		_match_over -= delta
		if _match_over <= 0.0:
			restart()


# =========================================================================== combat helpers

## Hitscan: world first, then pixel-perfect paper test against every fighter.
func hitscan(shooter: Fighter, from: Vector3, dir: Vector3, max_range: float) -> Dictionary:
	var to := from + dir * max_range
	var q := PhysicsRayQueryParameters3D.create(from, to, Fighter.LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var res := {}
	var max_d := max_range
	if not hit.is_empty():
		max_d = from.distance_to(hit.position)
		res = {"pos": hit.position, "normal": hit.normal, "dist": max_d}
	for f in fighters:
		if f == shooter or not f.alive:
			continue
		# cheap reject: distance from the ray to the fighter's center
		var c := f.center()
		var t := (c - from).dot(dir)
		if t < -2.0 or t > max_d + 2.0:
			continue
		if (from + dir * t).distance_to(c) > 2.5:
			continue
		var h := f.paper.ray_hit(from, dir, max_d)
		if not h.is_empty():
			max_d = h.dist
			res = {"pos": h.pos, "normal": -dir, "dist": h.dist, "fighter": f, "head": h.head}
	return res


## Damage from a shot or a blast. Offline it is applied at once. Online, hits on other players become
## HIT claims (we show the hit marker now, the server sends the health), damage to ourselves is
## reported to the server, and dummies stay local.
func apply_hit(target: Fighter, dmg: float, attacker: Fighter, weapon_id: String, head: bool) -> void:
	if net and not target.is_dummy:
		if target.puppet:
			if attacker == player and target.alive:
				net.send_hit(target, dmg, weapon_id, head)
				target.paper.hit_flash()
				player.hit_confirmed.emit(head, false)
		elif target == player:
			net.send_self_damage(attacker, dmg, weapon_id)
		return
	target.take_damage(dmg, attacker, weapon_id, head)


## Called by a fighter after every shot (online: tracers for the others).
func on_fired(shooter: Fighter, weapon_id: String, from: Vector3, ends: Array) -> void:
	if net and shooter == player:
		net.send_fire(weapon_id, from, ends)


## A blast. `announce`: online, our own grenades tell the others where they went off.
## A blast. `kind` is "grenade" or "rocket" (their tunables: radius, damage, knockback, self multipliers).
func explode(pos: Vector3, attacker: Fighter, gid := 0xFFFF, announce := true, kind := "grenade") -> void:
	if net and announce and attacker == player:
		net.send_explode(gid, pos, kind)
	if "--blast-log" in OS.get_cmdline_user_args() and player:
		print("[blast-log] %s at y %.2f, player y %.2f, dist %.2f, on floor %s" % [kind, pos.y, player.global_position.y,
			pos.distance_to(player.center()), player.is_on_floor()])
	var radius := Tuning.f(kind + ".radius")
	effects.explosion(pos, radius)
	if replay and not replay.playing:
		replay.record_explosion(pos, radius)
	Sfx.play_at("explosion", pos, 0.1, 4.0)
	var space := get_world_3d().direct_space_state
	for f in fighters:
		if not f.alive or f.puppet:
			continue   # other players' own clients judge blasts on them
		# closest point on the fighter's vertical axis
		var y := clampf(pos.y, f.global_position.y + 0.1, f.global_position.y + f.body_height() - 0.1)
		var p := Vector3(f.global_position.x, y, f.global_position.z)
		var dist := pos.distance_to(p)
		if dist > radius:
			continue
		if dist > 0.6:
			var q := PhysicsRayQueryParameters3D.create(pos, p, Fighter.LAYER_WORLD)
			if not space.intersect_ray(q).is_empty():
				continue
		var k := 1.0 - dist / radius
		var is_self := f == attacker
		var dmg := lerpf(Tuning.f(kind + ".min_damage"), Tuning.f(kind + ".damage"), k)
		# the push falls off faster than the damage (falloff > 1): only a blast right next to you
		# launches you far (makes air combos a matter of timing)
		# the push has its own (smaller) radius and falls off faster than the damage: only a blast
		# right next to you launches you far (air combos are a matter of timing)
		var kk := clampf(1.0 - dist / Tuning.f(kind + ".knockback_radius"), 0.0, 1.0)
		var kb := Tuning.f(kind + ".knockback") * pow(kk, Tuning.f(kind + ".knockback_falloff"))
		if is_self:
			dmg *= Tuning.f(kind + ".self_damage_mult")
			kb *= Tuning.f(kind + ".self_knockback_mult")
		var dir := (f.center() - pos)
		if f.is_on_floor():
			dir.y = maxf(dir.y, 0.0)   # the floor absorbs downward push - keep the useful part
		dir = dir.normalized() if dir.length() > 0.05 else Vector3.UP
		dir = (dir + Vector3.UP * Tuning.f(kind + ".knockback_up_bias")).normalized()
		if not f.is_dummy:
			f.apply_knockback(dir * kb)
		apply_hit(f, dmg, attacker, kind, false)
	if player_controller and player:
		var d := player.global_position.distance_to(pos)
		player_controller.add_shake(Tuning.f(kind + ".shake") * clampf(1.0 - d / (radius * 4.0), 0.0, 1.0))


func spawn_grenade(thrower: Fighter, pos: Vector3, vel: Vector3, fuse: float, ghost := false) -> Grenade:
	var g := Grenade.new()
	g.setup(thrower, vel, fuse)
	g.ghost = ghost
	add_child(g)
	g.global_position = pos
	if net and not ghost and thrower == player:
		g.gid = net.next_grenade_id()
		net.send_grenade(g.gid, pos, vel, fuse)
	return g


func spawn_rocket(shooter: Fighter, pos: Vector3, vel: Vector3, ghost := false) -> Rocket:
	var r := Rocket.new()
	r.setup(shooter, vel)
	r.ghost = ghost
	add_child(r)
	r.launch_at(pos)
	if net and not ghost and shooter == player:
		r.gid = net.next_grenade_id()
		net.send_rocket(r.gid, pos, vel)
	return r


func spawn_bolt(shooter: Fighter, pos: Vector3, vel: Vector3, ghost := false) -> Bolt:
	var b := Bolt.new()
	b.setup(shooter, vel)
	b.ghost = ghost
	add_child(b)
	b.launch_at(pos)
	if net and not ghost and shooter == player:
		b.gid = net.next_grenade_id()
		net.send_bolt(b.gid, pos, vel)
	return b


func spawn_saw(shooter: Fighter, pos: Vector3, vel: Vector3, ghost := false) -> Saw:
	var s := Saw.new()
	s.setup(shooter, vel)
	s.ghost = ghost
	add_child(s)
	s.launch_at(pos)
	if net and not ghost and shooter == player:
		s.gid = net.next_grenade_id()
		net.send_saw(s.gid, pos, vel)
	return s


## Keeps the newest `crossbow.persistent_bolts` stuck bolts of every player (bolt ladders).
func register_stuck_bolt(b: Bolt) -> void:
	var key: int = b.shooter.get_instance_id() if is_instance_valid(b.shooter) else 0
	var list: Array = _stuck_bolts.get(key, [])
	list = list.filter(func(x: Bolt) -> bool: return is_instance_valid(x))
	list.append(b)
	while list.size() > maxi(0, Tuning.i("crossbow.persistent_bolts")):
		var old: Bolt = list.pop_front()
		old.queue_free()
	_stuck_bolts[key] = list


## Removes stuck bolts (of one shooter, or all).
func clear_stuck_bolts(shooter: Fighter = null) -> void:
	for key in _stuck_bolts.keys():
		if shooter and key != shooter.get_instance_id():
			continue
		for b in _stuck_bolts[key]:
			if is_instance_valid(b):
				b.queue_free()
		_stuck_bolts.erase(key)


func spawn_tracer(from: Vector3, to: Vector3, weapon_id: String) -> void:
	effects.tracer(from, to, weapon_id)


func spawn_decal(pos: Vector3, normal: Vector3) -> void:
	effects.decal(pos, normal)


func spawn_blood(pos: Vector3, _normal: Vector3) -> void:
	effects.spark(pos, 0.3)


# =========================================================================== input / mouse

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("console"):
		console.toggle()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("chat") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not console.is_open:
		console.open(true)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("studio") and studio_allowed():
		studio.visible = not studio.visible
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if studio.visible else Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("mute"):
		Sfx.toggle_mute()
		hud.message("Sound off (M)" if Sfx.muted else "Sound on", 1.2)
	elif event.is_action_pressed("debug"):
		debug_overlay.visible = not debug_overlay.visible
	elif event.is_action_pressed("third_person"):
		Tuning.set_value("camera.third_person", not Tuning.b("camera.third_person"))
	elif event.is_action_pressed("release_mouse"):
		if pause_menu.visible:
			if not pause_menu.back():
				pause_menu.close()
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			if not studio.visible:
				pause_menu.open()
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if not studio.is_over_panel(event.position) and not pause_menu.visible and not console.is_open:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Dev: a screenshot every 4 s (third person) to look at other players online.
func _net_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	Tuning.set_value("camera.third_person", true)
	for k in 12:
		await get_tree().create_timer(4.0).timeout
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png("%s/net_%02d.png" % [dir, k])


func _exit_tree() -> void:
	if instance == self:
		instance = null
	Tiles.clear()
	if "--soak" in OS.get_cmdline_user_args() or "--net-bot" in OS.get_cmdline_user_args():
		for f in fighters:
			if is_instance_valid(f) and not f.is_dummy:
				print("[soak] %s frags=%d deaths=%d weapon=%s" % [f.display_name, f.frags, f.deaths, f.weapon])
				if f.controller is RemoteController:
					var rc: RemoteController = f.controller
					print("[soak]   interp: avg delay %.1f ms, extrapolated %.1f %% of %d frames" % [
						rc.stat_delay_sum / maxf(1, rc.stat_frames), 100.0 * rc.stat_extrap / maxf(1, rc.stat_frames), rc.stat_frames])
		print("[soak] nav: ", BotController.stats)
