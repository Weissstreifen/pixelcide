class_name Arena01
## "Scaffold" - first parkour arena. 64 x 64 m field, center tower, four corner towers
## with different access routes, duck-jump windows, crawl gaps, catwalks, sniper bridges.
## South door leads to the shooting range.
##
## Reference numbers (default tuning): jump apex 1.4 m, duck-jump +0.44 m,
## mantle reach +0.9 m, ~5 m horizontal jump at run speed.
## Rises of 1.2 = clean jump, 1.6-1.8 = duck jump (or slow mantle), 2.2+ = mantle / wall jump.

const H := 14.0  # outer wall height


static func build(b: LevelBuilder) -> void:
	_field(b)
	_center(b)
	_corner_ne(b)
	_corner_nw(b)
	_corner_se(b)
	_corner_sw(b)
	_catwalks(b)
	_duck_walls(b, 13.0)
	_duck_walls(b, -13.0)
	_ring(b)
	_cover(b)
	_spawns_and_items(b)
	_range(b)


static func _field(b: LevelBuilder) -> void:
	b.block(-33, -33, 33, 33, -1, 0, "floor")
	# outer walls
	b.block(-33, -33, 33, -32, 0, H, "brick")          # north
	b.block(-33, -32, -32, 32, 0, H, "brick")          # west
	b.block(32, -32, 33, 32, 0, H, "brick")            # east
	# south wall with a door to the range (x -2..2, 3 m tall)
	b.block(-33, 32, -2, 33, 0, H, "brick")
	b.block(2, 32, 33, 33, 0, H, "brick")
	b.block(-2, 32, 2, 33, 3, H, "brick")


static func _center(b: LevelBuilder) -> void:
	b.block(-4, -4, 4, 4, 0, 4, "metal")               # base, top at 4
	b.block(-2, -2, 2, 2, 4, 7, "metal")               # upper tier, top at 7
	# steps on the base up to the tier: 1.8 (duck jump) then 1.2
	b.block(2, -1, 3.5, 1, 4, 5.8, "wood")
	b.block(-3.5, -1, -2, 1, 4, 5.2, "wood")           # 1.2 + 1.8 the other way round
	# pads onto the base
	b.pad(Vector3(0, 0, -7), Vector3(0, 14, 4))
	b.pad(Vector3(0, 0, 7), Vector3(0, 14, -4))
	# stepping stones west -> base
	b.block(-12, -0.75, -10.5, 0.75, 0, 1.2, "wood")
	b.block(-9.5, -0.75, -8, 0.75, 0, 2.4, "wood")
	b.block(-7, -0.75, -5.5, 0.75, 0, 3.4, "wood")
	# stepping stones east -> base (bigger gaps, faster if you can make them)
	b.block(10, -0.75, 11.5, 0.75, 0, 1.2, "wood")
	b.block(7, -0.75, 8.2, 0.75, 0, 2.4, "wood")
	b.block(5, 1.5, 6, 2.5, 0, 3.4, "wood")


static func _corner_ne(b: LevelBuilder) -> void:
	# tower x 21..27, z -27..-21, top 6 - spiral of stepping stones
	b.block(21, -27, 27, -21, 0, 6, "brick")
	b.block(16, -16, 17.5, -14.5, 0, 1.2, "wood")
	b.block(17.5, -19.5, 19, -18, 0, 2.4, "wood")
	b.block(15.5, -22.5, 17, -21, 0, 3.6, "wood")
	b.block(18, -25.5, 19.5, -24, 0, 4.8, "wood")
	# last hop 1.2 onto the tower (gap 1.5)


static func _corner_nw(b: LevelBuilder) -> void:
	# tower x -27..-21, z -27..-21, top 6 - wall jump shaft with a rest ledge
	b.block(-27, -27, -21, -21, 0, 6, "brick")
	b.block(-18.8, -26, -18.3, -21.5, 0, 6.5, "dark")    # shaft wall (shaft is 2.2 wide)
	b.block(-19.8, -26, -18.8, -24.5, 2.8, 3.2, "metal") # rest ledge halfway up
	b.block(-19.8, -22, -18.8, -21.5, 0, 1.2, "wood")    # entry step


static func _corner_se(b: LevelBuilder) -> void:
	# tower x 21..27, z 21..27, top 6 - plain ramp (the slow, easy way)
	b.block(21, 21, 27, 27, 0, 6, "brick")
	b.ramp(Vector3(24, 0, 12), Vector3(24, 6, 21), 3.0, "metal")


static func _corner_sw(b: LevelBuilder) -> void:
	# tower x -27..-21, z 21..27, top 6 - jump pad
	b.block(-27, 21, -21, 27, 0, 6, "brick")
	b.pad(Vector3(-24, 0, 16.5), Vector3(0, 18, 6))


static func _catwalks(b: LevelBuilder) -> void:
	# north + south catwalks connect the corner towers at height 6
	b.block(-21, -32, 21, -30, 5.6, 6, "metal")
	b.block(-21, 30, 21, 32, 5.6, 6, "metal")
	# pads up to the catwalks from the field
	b.pad(Vector3(0, 0, -26), Vector3(0, 18, -6))
	b.pad(Vector3(0, 0, 26), Vector3(0, 18, 6))
	# sniper bridges from NE and SW tower to the center tier
	b.bridge(Vector3(21.5, 6, -21.5), Vector3(1.8, 7, -1.8), 1.4, "wood")
	b.bridge(Vector3(-21.5, 6, 21.5), Vector3(-1.8, 7, 1.8), 1.4, "wood")


## Wall across the field with a duck-jump window and a crawl gap.
## Window: y 1.0 .. 2.7 (standing body 1.76 does not fit, a tucked 1.32 does).
## Crawl gap: y 0 .. 1.45 (crouch / slide under).
static func _duck_walls(b: LevelBuilder, x: float) -> void:
	var x0 := x - 0.3
	var x1 := x + 0.3
	b.block(x0, -8, x1, -1, 0, 5, "brick")
	b.block(x0, -1, x1, 1, 0, 1.0, "brick")      # under window
	b.block(x0, -1, x1, 1, 2.7, 5, "brick")      # above window
	b.block(x0, 1, x1, 5, 0, 5, "brick")
	b.block(x0, 5, x1, 7, 1.45, 5, "brick")      # above crawl gap
	b.block(x0, 7, x1, 8, 0, 5, "brick")
	b.block(x0 - 0.2, -8, x1 + 0.2, 8, 5, 5.3, "hazard")


static func _ring(b: LevelBuilder) -> void:
	# floating platforms around the center, top 2.2; every other one has a 1.1 step
	for k in 8:
		var a := TAU * k / 8.0 + TAU / 16.0
		var p := Vector3(cos(a), 0, sin(a)) * 9.0
		b.box(Vector3(p.x, 2.0, p.z), Vector3(2.4, 0.4, 2.4), "metal", rad_to_deg(-a))
		b.box(Vector3(p.x, 1.0, p.z), Vector3(0.5, 2.0, 0.5), "dark")
		if k % 2 == 0:
			var s := p * 1.3
			b.box(Vector3(s.x, 0.55, s.z), Vector3(1.4, 1.1, 1.4), "wood", rad_to_deg(-a))


static func _cover(b: LevelBuilder) -> void:
	for c in [Vector2(-18, -8), Vector2(18, 8), Vector2(-8, -18), Vector2(8, 18),
			Vector2(-20, 12), Vector2(20, -12), Vector2(12, -24), Vector2(-12, 24)]:
		b.block(c.x - 0.75, c.y - 0.75, c.x + 0.75, c.y + 0.75, 0, 1.2, "wood")
	b.block(-19.5, -9.5, -18.75, -8.75, 1.2, 2.4, "wood")   # stacked crate
	b.block(18.75, 8.75, 19.5, 9.5, 1.2, 2.4, "wood")


static func _spawns_and_items(b: LevelBuilder) -> void:
	b.spawn(Vector3(18, 0, 0), 90)
	b.spawn(Vector3(-18, 0, 0), -90)
	b.spawn(Vector3(0, 0, 16), 0)
	b.spawn(Vector3(0, 0, -16), 180)
	b.spawn(Vector3(16, 0, 14), 45)
	b.spawn(Vector3(-16, 0, -14), -135)
	b.spawn(Vector3(-16, 0, 14), -45)
	b.spawn(Vector3(14, 0, -11), 135)

	b.pickup(Vector3(0, 7, 0), "weapon:sniper")
	b.pickup(Vector3(0, 0, -12), "weapon:shotgun")
	b.pickup(Vector3(0, 0, 12), "weapon:shotgun")
	b.pickup(Vector3(24, 6, 24), "weapon:mg")
	b.pickup(Vector3(-24, 6, -24), "weapon:mg")
	b.pickup(Vector3(18, 0, 18), "health")
	b.pickup(Vector3(-18, 0, -18), "health")
	b.pickup(Vector3(-18, 0, 18), "health")
	b.pickup(Vector3(18, 0, -18), "health")
	b.pickup(Vector3(0, 4, 3), "health")
	b.pickup(Vector3(24, 6, -24), "ammo")
	b.pickup(Vector3(-24, 6, 24), "ammo")
	b.pickup(Vector3(22, 0, 0), "ammo")
	b.pickup(Vector3(-22, 0, 0), "ammo")
	b.pickup(Vector3(0, 6, -31), "grenade")
	b.pickup(Vector3(0, 6, 31), "grenade")
	b.pickup(Vector3(-6, 0, 0), "grenade")
	b.pickup(Vector3(16, 0, 0), "grenade")

	for wp in [Vector3(0, 4, -3), Vector3(0, 4, 3), Vector3(10, 0, 10), Vector3(-10, 0, -10),
			Vector3(10, 0, -10), Vector3(-10, 0, 10), Vector3(24, 0, 10), Vector3(-24, 0, -10),
			Vector3(-20, 0, -24), Vector3(16, 0, -18)]:
		b.waypoint(wp)


static func _range(b: LevelBuilder) -> void:
	# shooting range south of the arena: x -8..8, z 33..110
	b.block(-8, 33, 8, 112, -1, 0, "grass")
	b.block(-9, 33, -8, 112, 0, 6, "brick")
	b.block(8, 33, 9, 112, 0, 6, "brick")
	b.block(-9, 112, 9, 113, 0, 10, "brick")
	b.block(-2, 33.5, 2, 34.5, 0, 0.05, "hazard")   # firing line
	var base := 35.0
	for d in [5, 10, 20, 40, 70]:
		var z: float = base + d
		b.dummy(Vector3(0, 0, z), 0.0, "normal")
		b.sign_text(Vector3(0, 2.6, z), "%d m" % d, 180)
	# no side view demo: edge-on, back facing, spinning, ducked
	b.dummy(Vector3(-5, 0, base + 10), 90.0, "normal")
	b.sign_text(Vector3(-5, 2.6, base + 10), "edge-on", 180)
	b.dummy(Vector3(5, 0, base + 10), 180.0, "normal")
	b.sign_text(Vector3(5, 2.6, base + 10), "back", 180)
	b.dummy(Vector3(-5, 0, base + 20), 0.0, "spin")
	b.sign_text(Vector3(-5, 2.6, base + 20), "spinning", 180)
	b.dummy(Vector3(5, 0, base + 20), 0.0, "duck")
	b.sign_text(Vector3(5, 2.6, base + 20), "ducked", 180)
