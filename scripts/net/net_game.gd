class_name NetGame
extends Node
## The online match on the client side (docs/net_protocol.md). The local fighter is simulated exactly
## like offline and never waits for the network; this sends its state 60 times a second, turns its
## shots into HIT claims (favor the shooter) and its grenades into GRENADE/EXPLODE, reports blast damage
## to itself, and applies what the server decides: health, deaths, spawns, frags, pickups.

const WEAPON_IDS := ["pistol", "mg", "shotgun", "sniper", "grenade", "void", "rocket", "crossbow", "saw"]
const NONE := 255
## Tuning keys that stay personal online (everything else comes from the server's rules).
const PERSONAL_PREFIXES := ["camera.", "game.volume", "game.show_hitboxes", "game.decal_life",
	"game.tracer_life", "char.shadows", "crossbow.zoom_sens_mult", "crossbow.scope_mode"]

var client: NetClient
var game: Game
var remotes := {}            # id -> Fighter
var names := {}              # id -> String
var spawn_seq := 0
var _state_t := 0.0
var _gid := 0
var _ghosts := {}            # "thrower:gid" -> Grenade
var _connected := false
# a vote the server asks everyone (/bot add, /bot remove <name>): answered with the weapon 1 / 2 keys
var vote_id := -1             # the running vote (-1: none)
var vote_answered := false    # we said yes / no (asking counts as yes)


func start(p_game: Game, host: String, port: int, player_name: String, color: int) -> void:
	game = p_game
	client = NetClient.new()
	client.name = "NetClient"
	add_child(client)
	client.accepted.connect(_on_accepted)
	client.failed.connect(_on_failed)
	client.message.connect(_on_message)
	client.connect_to(host, port, player_name, color)
	game.hud.message("Connecting to %s:%d ..." % [host, port], 10.0)


func status_text() -> String:
	if client == null:
		return ""
	match client.status:
		NetClient.Status.CONNECTING:
			return "connecting..."
		NetClient.Status.CONNECTED:
			return "ping %d ms" % int(client.rtt_ms) if client.rtt_ms >= 0.0 else "online"
	return "offline"


func leave() -> void:
	if client:
		client.close()
	Tuning.load_saved()


func _exit_tree() -> void:
	if client and client.status == NetClient.Status.CONNECTED:
		client.close()


# =========================================================================== connection

func _on_accepted() -> void:
	_connected = true
	print("[net] connected as #%d, level %s" % [client.my_id, client.level_name])
	game.player.net_id = client.my_id
	# the server's rules on top of the defaults; personal settings (camera, volume, ...) stay
	var rules: Variant = JSON.parse_string(client.rules_json)
	var keep := {}
	for k in Tuning.to_dict(true):
		if _is_personal(k):
			keep[k] = Tuning.get_value(k)
	var merged := keep.duplicate()
	if rules is Dictionary:
		for k in rules:
			if not _is_personal(k):
				merged[k] = rules[k]
	Tuning.apply_dict(merged, true)
	# the server's level, before any spawn or item message arrives (downloaded when we lack its version)
	_use_level(client.level_name, client.level_hash, "Connected - ")


func _is_personal(key: String) -> bool:
	for p in PERSONAL_PREFIXES:
		if key.begins_with(p):
			return true
	return false


func _on_failed(reason: String) -> void:
	_connected = false
	print("[net] ", reason)
	if "--net-bot" in OS.get_cmdline_user_args() and not "--net-shots" in OS.get_cmdline_user_args():
		get_tree().quit()   # a bot the server started: done when the server lets it go
	game.hud.message(reason + "  -  Esc for the menu", 1e9)
	game.player.die(null, "void")


# =========================================================================== sending

func _physics_process(delta: float) -> void:
	if not _connected or client.status != NetClient.Status.CONNECTED:
		return
	_state_t -= delta
	if _state_t > 0.0:
		return
	_state_t += 1.0 / 60.0
	if _state_t < 0.0:
		_state_t = 0.0
	var f := game.player
	if not f.alive:
		return
	var b := NetClient.buffer()
	b.put_u8(50)
	# simulation time, not wall time: physics ticks run in bursts at the start of a frame
	b.put_u32(int(Engine.get_physics_frames() * 1000.0 / Engine.physics_ticks_per_second) & 0xFFFFFFFF)
	b.put_u8(spawn_seq)
	NetClient.put_vec3(b, f.global_position)
	NetClient.put_vec3(b, f.velocity)
	b.put_float(f.yaw)
	b.put_float(f.pitch)
	var flags := 0
	if f.ducked: flags |= 1
	if f.is_on_floor(): flags |= 2
	if f.sliding: flags |= 4
	if f.zoomed: flags |= 8
	if f.cooking: flags |= 16
	if f.teleport_count & 1: flags |= 32
	b.put_u8(flags)
	b.put_u8(maxi(0, WEAPON_IDS.find(f.weapon)))
	b.put_float(f.paper.vis_offset)
	client.send_unreliable(b.data_array)


static func weapon_index(id: String) -> int:
	var i := WEAPON_IDS.find(id)
	return i if i >= 0 else 5


func send_hit(target: Fighter, dmg: float, weapon: String, head: bool) -> void:
	var b := NetClient.buffer()
	b.put_u8(10)
	b.put_u8(target.net_id)
	b.put_float(dmg)
	b.put_u8(weapon_index(weapon))
	b.put_u8(1 if head else 0)
	client.send_reliable(b.data_array)


func send_self_damage(attacker: Fighter, dmg: float, weapon: String) -> void:
	var b := NetClient.buffer()
	b.put_u8(11)
	b.put_u8(attacker.net_id if attacker and attacker != game.player and attacker.net_id >= 0 else NONE)
	b.put_float(dmg)
	b.put_u8(weapon_index(weapon))
	client.send_reliable(b.data_array)


func send_fire(weapon: String, origin: Vector3, ends: Array) -> void:
	var b := NetClient.buffer()
	b.put_u8(12)
	b.put_u8(weapon_index(weapon))
	NetClient.put_vec3(b, origin)
	var n := mini(ends.size(), 64)
	b.put_u8(n)
	for k in n:
		NetClient.put_vec3(b, ends[k][0])
		b.put_u8(ends[k][1])
	client.send_reliable(b.data_array)


func next_grenade_id() -> int:
	_gid = (_gid + 1) % 0xFFFF
	return _gid


func send_grenade(gid: int, pos: Vector3, vel: Vector3, fuse: float) -> void:
	var b := NetClient.buffer()
	b.put_u8(13)
	b.put_u16(gid)
	NetClient.put_vec3(b, pos)
	NetClient.put_vec3(b, vel)
	b.put_float(fuse)
	client.send_reliable(b.data_array)


func send_explode(gid: int, pos: Vector3, kind := "grenade") -> void:
	var b := NetClient.buffer()
	b.put_u8(14)
	b.put_u16(gid)
	NetClient.put_vec3(b, pos)
	b.put_u8(1 if kind == "rocket" else 0)
	client.send_reliable(b.data_array)


func send_bolt(gid: int, pos: Vector3, vel: Vector3) -> void:
	var b := NetClient.buffer()
	b.put_u8(19)
	b.put_u16(gid)
	NetClient.put_vec3(b, pos)
	NetClient.put_vec3(b, vel)
	client.send_reliable(b.data_array)


func send_bolt_stuck(gid: int, tip: Vector3, dir: Vector3) -> void:
	var b := NetClient.buffer()
	b.put_u8(20)
	b.put_u16(gid)
	NetClient.put_vec3(b, tip)
	NetClient.put_vec3(b, dir)
	client.send_reliable(b.data_array)


func send_rocket(gid: int, pos: Vector3, vel: Vector3) -> void:
	var b := NetClient.buffer()
	b.put_u8(18)
	b.put_u16(gid)
	NetClient.put_vec3(b, pos)
	NetClient.put_vec3(b, vel)
	client.send_reliable(b.data_array)


func send_saw(gid: int, pos: Vector3, vel: Vector3) -> void:
	var b := NetClient.buffer()
	b.put_u8(22)
	b.put_u16(gid)
	NetClient.put_vec3(b, pos)
	NetClient.put_vec3(b, vel)
	client.send_reliable(b.data_array)


func send_chat(text: String) -> void:
	var b := NetClient.buffer()
	b.put_u8(16)
	NetClient.put_str8(b, text.substr(0, 200))
	client.send_reliable(b.data_array)


## Our answer to the running vote.
func send_vote(yes: bool) -> void:
	if vote_id < 0 or vote_answered:
		return
	vote_answered = true
	var b := NetClient.buffer()
	b.put_u8(24)
	b.put_u8(vote_id)
	b.put_u8(1 if yes else 0)
	client.send_reliable(b.data_array)
	game.hud.vote_answered(yes)


## A vote waits for our answer (the weapon 1 / 2 keys answer it instead of switching weapons).
func vote_waiting() -> bool:
	return vote_id >= 0 and not vote_answered


func send_name(bb: String) -> void:
	var b := NetClient.buffer()
	b.put_u8(21)
	NetClient.put_str8(b, bb)
	client.send_reliable(b.data_array)


func request_pickup(p: Pickup) -> void:
	var i := game.level.pickups.find(p)
	if i < 0 or not _connected:
		return
	var b := NetClient.buffer()
	b.put_u8(15)
	b.put_u16(i)
	client.send_reliable(b.data_array)


# =========================================================================== receiving

func _fighter(id: int) -> Fighter:
	if id == client.my_id:
		return game.player
	return remotes.get(id)


func _on_message(type: int, m: StreamPeerBuffer) -> void:
	match type:
		30: _on_join(m.get_u8(), NetClient.get_str8(m), m.get_u8())
		31: _on_leave(m.get_u8())
		32: _on_damage(m)
		33: _on_kill(m)
		34: _on_spawn(m)
		35: _on_item(m.get_u16(), m.get_u8())
		36: _on_fire(m)
		37: _on_grenade(m)
		38: _on_explode(m)
		39: _on_match(m)
		49: _on_level(NetClient.get_str8(m), m.get_u32())
		54: _on_map_data(m)
		40: _on_scores(m)
		41: _on_chat(m.get_u8(), NetClient.get_str8(m))
		47: _on_name(m.get_u8(), NetClient.get_str8(m))
		42:
			var f := _fighter(m.get_u8())
			if f:
				f.health = m.get_float()
		43: _on_items(m)
		44: _on_rocket(m)
		45: _on_bolt(m)
		46: _on_bolt_stuck(m)
		48: _on_saw(m)
		55: _on_vote(m)
		56: _on_vote_end(m)
		51: _on_snapshot(m)


func _on_join(id: int, player_name: String, color: int) -> void:
	player_name = PlayerName.clean(player_name)
	names[id] = player_name
	if id == client.my_id:
		return
	if remotes.has(id):
		return
	var f := game.add_remote(player_name, color)
	f.net_id = id
	var rc := RemoteController.new()
	f.add_child(rc)
	rc.attach(f, id)
	f.alive = false
	f.visible = false
	remotes[id] = f
	game.hud.chat(player_name + PlayerName.esc(" joined"))


func _on_leave(id: int) -> void:
	var f: Fighter = remotes.get(id)
	if f:
		game.hud.chat(f.display_name + PlayerName.esc(" left"))
		game.remove_fighter(f)
	remotes.erase(id)


func _on_damage(m: StreamPeerBuffer) -> void:
	var victim := _fighter(m.get_u8())
	var attacker := _fighter(m.get_u8())
	var amount := m.get_float()
	var after := m.get_float()
	m.get_u8()   # weapon
	m.get_u8()   # head
	if victim == null:
		return
	victim.health = after
	if victim == game.player:
		victim.paper.hit_flash()
		victim.damaged.emit(amount, attacker)
	elif attacker != game.player:
		victim.paper.hit_flash()   # our own hits flashed already


func _on_kill(m: StreamPeerBuffer) -> void:
	var victim := _fighter(m.get_u8())
	var killer := _fighter(m.get_u8())
	var weapon: String = WEAPON_IDS[mini(m.get_u8(), WEAPON_IDS.size() - 1)]
	var killer_frags := m.get_16()
	var victim_frags := m.get_16()
	var victim_deaths := m.get_16()
	if killer and killer != victim:
		killer.frags = killer_frags
		if killer == game.player:
			game.player.hit_confirmed.emit(false, true)
	if victim:
		victim.frags = victim_frags
		victim.health = 0.0
		victim.alive = true   # make sure die() runs its effects
		victim.die(killer, weapon)
		victim.deaths = victim_deaths


func _on_spawn(m: StreamPeerBuffer) -> void:
	var f := _fighter(m.get_u8())
	var seq := m.get_u8()
	var pos := NetClient.get_vec3(m)
	var yaw := m.get_float()
	var hp := m.get_float()
	if f == null:
		return
	if f == game.player:
		spawn_seq = seq
		f.spawn_at(pos, yaw)
		f.health = hp
		_state_t = 0.0
	else:
		var rc := f.controller as RemoteController
		if rc:
			rc.on_spawn(seq)
		f.alive = true
		f.visible = true
		f.health = hp
		f.global_position = pos
		f.yaw = yaw
		f.ducked = false
		f.apply_shape()


func _on_item(index: int, by: int) -> void:
	if index >= game.level.pickups.size():
		return
	var p: Pickup = game.level.pickups[index]
	if by == NONE:
		p.set_net_available(true)
		return
	p.set_net_available(false)
	var f := _fighter(by)
	if f == game.player:
		p.give(f, false)
	p.taken_by(f)


func _on_items(m: StreamPeerBuffer) -> void:
	var n := m.get_u16()
	for k in n:
		var on := m.get_u8() == 1
		if k < game.level.pickups.size():
			game.level.pickups[k].set_net_available(on)


func _on_fire(m: StreamPeerBuffer) -> void:
	var shooter := _fighter(m.get_u8())
	var weapon: String = WEAPON_IDS[mini(m.get_u8(), 3)]
	var origin := NetClient.get_vec3(m)
	var n := m.get_u8()
	var muzzle := origin
	if shooter:
		muzzle = shooter.eye_position() + shooter.aim_basis() * Vector3(0.12, -0.12, -0.3)
	for k in n:
		var end := NetClient.get_vec3(m)
		var what := m.get_u8()
		game.spawn_tracer(muzzle, end, weapon)
		if what == 1:
			game.spawn_decal(end, (origin - end).normalized())
		elif what == 2:
			game.spawn_blood(end, (origin - end).normalized())
	Sfx.play_at(Weapons.SOUND[weapon], muzzle, 0.06)


func _on_grenade(m: StreamPeerBuffer) -> void:
	var thrower := _fighter(m.get_u8())
	var gid := m.get_u16()
	var pos := NetClient.get_vec3(m)
	var vel := NetClient.get_vec3(m)
	var fuse := m.get_float()
	var g := game.spawn_grenade(thrower, pos, vel, fuse, true)
	g.gid = gid
	_ghosts["%d:%d" % [thrower.net_id if thrower else -1, gid]] = g
	if thrower:
		Sfx.play_at("throw", pos)


func _on_bolt(m: StreamPeerBuffer) -> void:
	var shooter := _fighter(m.get_u8())
	var gid := m.get_u16()
	var pos := NetClient.get_vec3(m)
	var vel := NetClient.get_vec3(m)
	var b := game.spawn_bolt(shooter, pos, vel, true)
	b.gid = gid
	_ghosts["b%d:%d" % [shooter.net_id if shooter else -1, gid]] = b
	Sfx.play_at("shot_crossbow", pos, 0.06)


## Where another player's bolt stuck (exactly; the ledge is the same for everyone). Also sent for
## bolts that were already there when we joined.
func _on_bolt_stuck(m: StreamPeerBuffer) -> void:
	var shooter := _fighter(m.get_u8())
	var gid := m.get_u16()
	var tip := NetClient.get_vec3(m)
	var dir := NetClient.get_vec3(m)
	if shooter == null or shooter == game.player:
		return
	var key := "b%d:%d" % [shooter.net_id, gid]
	# the ghost may be gone already (here it hit a player or flew out while the server's stuck in a wall):
	# never assign a freed node to a typed variable, that is a script error
	var ghost: Variant = _ghosts.get(key)
	_ghosts.erase(key)
	var b: Bolt = ghost if is_instance_valid(ghost) else null
	if b == null or b.stuck:
		b = game.spawn_bolt(shooter, tip, dir, true)
		b.gid = gid
	b.stick(tip, dir)


func _on_rocket(m: StreamPeerBuffer) -> void:
	var shooter := _fighter(m.get_u8())
	var gid := m.get_u16()
	var pos := NetClient.get_vec3(m)
	var vel := NetClient.get_vec3(m)
	var r := game.spawn_rocket(shooter, pos, vel, true)
	r.gid = gid
	_ghosts["r%d:%d" % [shooter.net_id if shooter else -1, gid]] = r
	Sfx.play_at("shot_rocket", pos, 0.06)


func _on_saw(m: StreamPeerBuffer) -> void:
	var shooter := _fighter(m.get_u8())
	var gid := m.get_u16()
	var pos := NetClient.get_vec3(m)
	var vel := NetClient.get_vec3(m)
	var s := game.spawn_saw(shooter, pos, vel, true)
	s.gid = gid
	Sfx.play_at("shot_saw", pos, 0.06)


func _on_explode(m: StreamPeerBuffer) -> void:
	var thrower := _fighter(m.get_u8())
	var gid := m.get_u16()
	var pos := NetClient.get_vec3(m)
	var kind := "rocket" if m.get_available_bytes() > 0 and m.get_u8() == 1 else "grenade"
	var key := "%s%d:%d" % ["r" if kind == "rocket" else "", thrower.net_id if thrower else -1, gid]
	var g: Variant = _ghosts.get(key)   # may be freed already (blew up here first)
	_ghosts.erase(key)
	if is_instance_valid(g):
		(g as Node).queue_free()
	# the blast: effects for everyone, damage + knockback for our own fighter (we report it)
	game.explode(pos, thrower, 0xFFFF, false, kind)


var _match_state := 0


func _on_match(m: StreamPeerBuffer) -> void:
	var state := m.get_u8()
	var winner := m.get_u8()
	var seconds := m.get_float()
	# newer servers: seconds left in the round and the next level
	var round_left := m.get_float() if m.get_available_bytes() >= 4 else 0.0
	var next := NetClient.get_str8(m) if m.get_available_bytes() >= 1 else ""
	var _match_state_prev := _match_state
	if state == 0 and _match_state == 1:
		game.clear_stuck_bolts()   # a new match starts clean
		game.announcer.reset()
		game.replay.reset()
	_match_state = state
	if state == 1:
		var w := _fighter(winner)
		var wname: String = names.get(winner, "") if w == null else w.display_name
		game.hud.show_round_end(wname, w.frags if w else 0, Hud.level_title(next), seconds)
		if _match_state_prev != 1:
			game.replay.play_round_end(seconds)   # the round's farthest and coolest kill
	else:
		game.hud.hide_round_end()
		game.hud.set_round_time(round_left)
	# scores come with SCORES (sent after a restart and on join)


## Map rotation: the server's next round is on another level. Load it now; SPAWN, SCORES and ITEMS follow.
func _on_level(level_name: String, hash: int) -> void:
	_use_level(level_name, hash, "")


# =========================================================================== maps from the server

const MAP_DIR := "user://maps"
var _download := {}   # {name, hash, size, total, data: PackedByteArray} while a map comes in


## Plays the server's level `level_name` in the version `hash`: the game's own copy, one downloaded
## earlier (user://maps), or else it asks the server for the file (MAP_REQUEST) and switches when it's here.
func _use_level(level_name: String, hash: int, prefix: String) -> void:
	if not level_name.is_valid_filename() or level_name.contains(".."):
		return
	var path := _local_level(level_name, hash)
	if path != "":
		_download = {}
		if game.level.file_path != path:
			game.switch_level(path)
		game.hud.message(prefix + Hud.level_title(level_name), 2.5)
		return
	_download = {"name": level_name, "hash": hash, "data": PackedByteArray()}
	var b := NetClient.buffer()
	b.put_u8(23)
	NetClient.put_str8(b, level_name)
	client.send_reliable(b.data_array)
	game.hud.message("Downloading the map %s from the server ..." % Hud.level_title(level_name), 30.0)
	print("[net] downloading level %s (%08x)" % [level_name, hash])
	# don't fall through the old level's floor meanwhile
	game.player.velocity = Vector3.ZERO
	game.player.set_physics_process(false)


## A copy of the level with exactly this hash: in the game (levels/) or downloaded before (user://maps/).
func _local_level(level_name: String, hash: int) -> String:
	for path in ["res://levels/%s.level" % level_name, "%s/%s.level" % [MAP_DIR, level_name]]:
		if FileAccess.file_exists(path) and LevelBuilder.fnv1a(FileAccess.get_file_as_bytes(path)) == hash:
			return path
	return ""


## A piece of a level file (zlib), in order (reliable channel). When the last one is here: unpack, check,
## save to user://maps and play it.
func _on_map_data(m: StreamPeerBuffer) -> void:
	var level_name := NetClient.get_str8(m)
	var hash := m.get_u32()
	var raw_size := m.get_u32()
	var total := m.get_u32()
	var offset := m.get_u32()
	var n := m.get_u16()
	var part: PackedByteArray = m.get_data(n)[1]
	if _download.is_empty() or _download.name != level_name or _download.hash != hash:
		return
	var data: PackedByteArray = _download.data
	if offset != data.size():
		return   # out of order (can't happen on the reliable channel) - wait for the next request
	data.append_array(part)
	_download.data = data
	if data.size() < total:
		game.hud.message("Downloading the map %s from the server ... %d %%" % [Hud.level_title(level_name), 100 * data.size() / maxi(1, total)], 30.0)
		return
	_download = {}
	game.player.set_physics_process(true)
	var raw := data.decompress(raw_size, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != raw_size or LevelBuilder.fnv1a(raw) != hash:
		game.hud.message("The map %s from the server is broken" % Hud.level_title(level_name), 8.0)
		return
	DirAccess.make_dir_recursive_absolute(MAP_DIR)
	var path := "%s/%s.level" % [MAP_DIR, level_name]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		game.hud.message("Can't save the map %s (%s)" % [level_name, error_string(FileAccess.get_open_error())], 8.0)
		return
	f.store_buffer(raw)
	f.close()
	print("[net] level %s downloaded (%d bytes) -> %s" % [level_name, raw_size, path])
	game.switch_level(path)
	game.hud.message("Map %s downloaded" % Hud.level_title(level_name), 2.5)


func _on_scores(m: StreamPeerBuffer) -> void:
	var n := m.get_u8()
	for k in n:
		var f := _fighter(m.get_u8())
		var fr := m.get_16()
		var de := m.get_16()
		if f:
			f.frags = fr
			f.deaths = de


func _on_chat(from: int, text: String) -> void:
	var who: String = names.get(from, "server") if from != NONE else "[color=#ffec27]server[/color]"
	game.hud.chat("%s[color=#c2c3c7]:[/color] %s" % [who, PlayerName.clean(text, 200)])


## The server asks everyone: VOTE (id, who asked, the question, seconds).
func _on_vote(m: StreamPeerBuffer) -> void:
	vote_id = m.get_u8()
	var by := m.get_u8()
	var question := NetClient.get_str8(m)
	var seconds := m.get_u8()
	vote_answered = by == client.my_id   # asking is a yes
	game.hud.show_vote(question, names.get(by, "someone"), seconds, vote_answered)


## VOTE_END (id, passed, yes, no).
func _on_vote_end(m: StreamPeerBuffer) -> void:
	var id := m.get_u8()
	var passed := m.get_u8() == 1
	var yes := m.get_u8()
	var no := m.get_u8()
	if id == vote_id:
		vote_id = -1
	game.hud.end_vote(passed, yes, no)


## Someone changed their name (/name).
func _on_name(id: int, raw: String) -> void:
	var n := PlayerName.clean(raw)
	var old: String = names.get(id, "")
	names[id] = n
	var f := _fighter(id)
	if f and f != game.player:
		f.display_name = n
	if old != "" and id != client.my_id:
		game.hud.chat(old + PlayerName.esc(" is now ") + n)


func _on_snapshot(m: StreamPeerBuffer) -> void:
	m.get_u32()   # server time (we interpolate in each sender's own clock)
	var n := m.get_u8()
	for k in n:
		var id := m.get_u8()
		var alive := m.get_u8() == 1
		var hp := m.get_float()
		var t := m.get_u32()
		var seq := m.get_u8()
		var pos := NetClient.get_vec3(m)
		var vel := NetClient.get_vec3(m)
		var yaw := m.get_float()
		var pitch := m.get_float()
		var flags := m.get_u8()
		var weapon := m.get_u8()
		var vis := m.get_float()
		var f: Fighter = remotes.get(id)
		if f == null:
			continue
		f.health = hp
		var rc := f.controller as RemoteController
		if alive and not f.alive and not rc.seen_spawn:
			# someone who was alive before we joined (we never got their SPAWN)
			rc.seen_spawn = true
			rc.spawn_seq = seq
			f.alive = true
			f.visible = true
		rc.push_state(t, seq, pos, vel, yaw, pitch, flags, weapon, vis)
