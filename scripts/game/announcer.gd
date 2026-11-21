class_name Announcer
extends Node
## Kill streak callouts, like the old arena shooters:
##  - multi kills (each within MULTI_WINDOW s of the last): Double, Multi, Mega, Ultra, Monster Kill
##  - sprees (kills without dying): 5 Killing Spree, 10 Rampage, 15 Dominating, 20 Unstoppable, 25 Godlike
##  - First Blood (first kill of a round), and "X ended Y's killing spree" in the kill feed
## Your own streaks: big text in the middle of the screen + sound. Other players' sprees and First Blood:
## a kill feed line (and a quieter sound for the big ones). Counted on every client from the kills it
## sees (offline and online); reset when a round starts. Off in the Esc menu ("Announcer").
##
## Sounds: synthesized stingers (Sfx "ann_<id>"). A voice file assets/sounds/announcer/<id>.ogg or .wav
## (ids: first_blood, double_kill, multi_kill, mega_kill, ultra_kill, monster_kill, killing_spree,
## rampage, dominating, unstoppable, godlike) replaces the stinger.

const MULTI_WINDOW := 3.0
const MULTI := ["", "", "double_kill", "multi_kill", "mega_kill", "ultra_kill", "monster_kill"]
const SPREE := {5: "killing_spree", 10: "rampage", 15: "dominating", 20: "unstoppable", 25: "godlike"}
const TEXT := {
	"first_blood": ["FIRST BLOOD", Color("ff004d")],
	"double_kill": ["DOUBLE KILL", Color("ffec27")], "multi_kill": ["MULTI KILL", Color("ffa300")],
	"mega_kill": ["MEGA KILL", Color("ff77a8")], "ultra_kill": ["ULTRA KILL", Color("ff004d")],
	"monster_kill": ["M O N S T E R   K I L L", Color("ff004d")],
	"killing_spree": ["KILLING SPREE", Color("00e436")], "rampage": ["RAMPAGE", Color("29adff")],
	"dominating": ["DOMINATING", Color("ffec27")], "unstoppable": ["UNSTOPPABLE", Color("ffa300")],
	"godlike": ["G O D L I K E", Color("ff004d")],
}
const FEED := {   # other players' sprees in the kill feed
	"killing_spree": "is on a killing spree!", "rampage": "is on a rampage!", "dominating": "is dominating!",
	"unstoppable": "is unstoppable!", "godlike": "is godlike!",
}
const VOICE_DIR := "res://assets/sounds/announcer/"

var _spree := {}        # fighter instance id -> kills since the last death
var _multi := {}        # id -> kills in the current chain
var _last := {}         # id -> time of the last kill (s)
var _first_done := false
var _queue: Array = []  # callouts waiting (two at once: the second after the first)
var _queue_t := 0.0


func _ready() -> void:
	for id in TEXT:
		for ext in [".ogg", ".wav"]:
			var path: String = VOICE_DIR + id + ext
			if ResourceLoader.exists(path):
				Sfx.set_stream("ann_" + id, load(path))   # a recorded voice replaces the stinger
				break


static func enabled() -> bool:
	return Tuning.b("game.announcer")


## Kills since the fighter's last death (the scoreboard shows it from 3 on).
func streak(f: Fighter) -> int:
	return int(_spree.get(f.get_instance_id(), 0)) if f else 0


## A new round (or level): everyone starts from zero, First Blood is up for grabs again.
func reset() -> void:
	_spree.clear()
	_multi.clear()
	_last.clear()
	_first_done = false
	_queue.clear()


## Every death (offline and online). `killer` null or the victim itself = a suicide / fall.
func on_kill(killer: Fighter, victim: Fighter) -> void:
	if victim == null or victim.is_dummy:
		return
	var g := Game.instance
	var vid := victim.get_instance_id()
	# the victim's streak ends
	var had: int = _spree.get(vid, 0)
	_spree[vid] = 0
	_multi[vid] = 0
	if had >= 5 and killer and killer != victim:
		g.hud.feed("%s %s %s" % [killer.display_name, PlayerName.esc("ended"), victim.display_name + PlayerName.esc("'s killing spree")])
	if killer == null or killer == victim or not is_instance_valid(killer):
		return
	var kid := killer.get_instance_id()
	var now := Time.get_ticks_msec() / 1000.0
	var mine := killer == g.player
	if not _first_done:
		_first_done = true
		if mine:
			_callout("first_blood")
		else:
			g.hud.feed("%s %s" % [killer.display_name, PlayerName.esc("drew first blood")])
	_spree[kid] = int(_spree.get(kid, 0)) + 1
	if now - float(_last.get(kid, -100.0)) <= MULTI_WINDOW:
		_multi[kid] = int(_multi.get(kid, 1)) + 1
	else:
		_multi[kid] = 1
	_last[kid] = now
	var m: int = _multi[kid]
	if mine and m >= 2:
		_callout(MULTI[mini(m, MULTI.size() - 1)])
	var s: int = _spree[kid]
	if SPREE.has(s):
		if mine:
			_callout(SPREE[s])
		else:
			g.hud.feed("%s %s" % [killer.display_name, PlayerName.esc(FEED[SPREE[s]])])
			if enabled():
				Sfx.play("ann_" + SPREE[s], 0.0, -10.0)


func _callout(id: String) -> void:
	if not enabled():
		return
	_queue.append(id)


func _process(delta: float) -> void:
	_queue_t -= delta
	if _queue_t > 0.0 or _queue.is_empty():
		return
	var id: String = _queue.pop_front()
	Game.instance.hud.callout(TEXT[id][0], TEXT[id][1])
	Sfx.play("ann_" + id)
	_queue_t = 1.1
