class_name Weapons
## Static weapon info + spread pattern generation. All stats live in Tuning ("<id>.<stat>").

const IDS := ["crossbow", "saw", "rocket"]   # fixed slots: 1 crossbow, 2 saw, 3 rocket
const NAMES := {"rocket": "Rocket Launcher", "crossbow": "Crossbow", "saw": "Saw Launcher"}
const SOUND := {"rocket": "shot_rocket", "crossbow": "shot_crossbow", "saw": "shot_saw"}


## Weapons that fire a projectile instead of a hitscan shot.
static func is_projectile(id: String) -> bool:
	return id == "rocket" or id == "crossbow" or id == "saw"


## Weapons that zoom on right mouse.
static func can_zoom(id: String) -> bool:
	return id == "crossbow"


static func zoom_fov(id: String) -> float:
	return Tuning.f("crossbow.zoom_fov")


static func slot_of(id: String) -> int:
	return IDS.find(id)


static func stat(id: String, key: String) -> float:
	return Tuning.f(id + "." + key)


static func infinite(id: String) -> bool:
	return Tuning.i(id + ".reserve") < 0


## Returns angular offsets in degrees (x = right, y = up) for one trigger pull.
## `spread` is the cone radius in degrees.
static func pattern(id: String, spread: float, rng: RandomNumberGenerator) -> Array[Vector2]:
	var n := maxi(1, Tuning.i(id + ".pellets"))
	var mode := "random"
	var jitter := 0.0
	if Tuning.has(id + ".pattern"):
		mode = Tuning.s(id + ".pattern")
		jitter = Tuning.f(id + ".pattern_jitter")
	var out: Array[Vector2] = []
	match mode:
		"ring":
			# center pellet, inner ring (~1/3), outer ring (rest)
			out.append(Vector2.ZERO)
			var rest := n - 1
			var inner := int(ceil(rest / 3.0)) if rest >= 6 else 0
			var outer := rest - inner
			var rot := rng.randf() * TAU
			for k in inner:
				var a := rot + TAU * k / inner
				out.append(Vector2(cos(a), sin(a)) * spread * 0.5)
			for k in outer:
				var a := rot + TAU * (k + 0.5) / outer
				out.append(Vector2(cos(a), sin(a)) * spread)
		"grid":
			var side := int(ceil(sqrt(n)))
			var placed := 0
			for gy in side:
				for gx in side:
					if placed >= n:
						break
					var p := Vector2(gx, gy) - Vector2(side - 1, side - 1) * 0.5
					if side > 1:
						p = p / ((side - 1) * 0.5) * spread * 0.7071
					out.append(p)
					placed += 1
		"spiral":
			var rot := rng.randf() * TAU
			for k in n:
				var r := spread * sqrt((k + 0.5) / n)
				var a := rot + k * 2.39996
				out.append(Vector2(cos(a), sin(a)) * r)
		_:
			for k in n:
				out.append(random_in_disk(rng) * spread)
			jitter = 0.0
	if jitter > 0.0:
		for k in out.size():
			out[k] += random_in_disk(rng) * spread * jitter
	return out


static func random_in_disk(rng: RandomNumberGenerator) -> Vector2:
	var r := sqrt(rng.randf())
	var a := rng.randf() * TAU
	return Vector2(cos(a), sin(a)) * r


## Converts an angular offset (deg) into a world direction relative to an aim basis
## (basis looks along -Z).
static func offset_dir(aim: Basis, off_deg: Vector2) -> Vector3:
	var local := Vector3(tan(deg_to_rad(off_deg.x)), tan(deg_to_rad(off_deg.y)), -1.0)
	return (aim * local).normalized()


static func falloff(id: String, dist: float) -> float:
	var a := stat(id, "falloff_start")
	var b := stat(id, "falloff_end")
	var mn := stat(id, "falloff_min")
	if dist <= a:
		return 1.0
	if dist >= b or b <= a:
		return mn
	return lerpf(1.0, mn, (dist - a) / (b - a))
