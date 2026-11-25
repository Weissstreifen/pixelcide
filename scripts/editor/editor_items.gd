class_name EditorItems
extends RefCounted
## Everything the level editor's inventory offers, found on disk, so adding things needs no code:
##
## - **Blocks**: every `assets/sprites/surface_<name>.png` is a surface. Each surface gives three items:
##   block (1 m cube = 2 layers), slab (0.5 m = 1 layer) and ramp (turns to face away from you).
##   Draw a new surface PNG (size a multiple of 8) and it is in the inventory the next time you open it.
## - **Models**: every `assets/models/*.bbmodel` (Blockbench). Save one there and it shows up the same way.
## - **Objects**: spawns, pickups, jump pads, teleporters, dummies, signs, bot waypoints (OBJECTS below).
##
## An item is a Dictionary: {"id", "kind" (block / slab / ramp / model / object), "name", plus "surface",
## "file" or "object"}. Ids: "block:brick", "slab:brick", "ramp:brick", "model:oak.bbmodel", "spawn",
## "spawn:1", "pickup:health", "pad", ...

const BLOCK_LAYERS := {"block": 2, "slab": 1, "ramp": 1}   # how many layers (0.5 m) an item fills

## [id, name, icon sprite, team color index or -1]
const OBJECTS := [
	["spawn", "Spawn (any team)", "char", 2],
	["spawn:1", "Spawn team 1", "char", 1],
	["spawn:2", "Spawn team 2", "char", 0],
	["pickup:health", "Health", "health", -1],
	["pickup:ammo", "Ammo", "ammo", -1],
	["pickup:grenade", "Grenade", "grenade", -1],
	["pickup:weapon:rocket", "Rocket launcher", "pickup_rocket", -1],
	["pickup:weapon:saw", "Saw launcher", "pickup_saw", -1],
	["pad", "Jump pad", "surface_pad", -1],
	["teleporter", "Teleporter", "teleporter", -1],
	["dummy", "Target dummy", "char", 8],
	["sign", "Sign", "", -1],
	["waypoint", "Bot waypoint", "", -1],
]

static var _icons := {}       # key -> Texture2D
static var _icon_rev := -1    # Tiles.revision the block icons were made for


## The whole catalog, in inventory order (sections: blocks, slabs, ramps, models, objects).
static func all() -> Array:
	var out := []
	for kind in ["block", "slab", "ramp"]:
		for s in Tiles.surface_names():
			if s == "pad":   # the jump pad's plate, not a building block
				continue
			out.append(by_id(kind + ":" + s))
	for m in BBModel.list():
		out.append(by_id("model:" + m))
	for o in OBJECTS:
		out.append(by_id(o[0]))
	return out


static func by_id(id: String) -> Dictionary:
	var kind := id.get_slice(":", 0)
	var rest := id.substr(kind.length() + 1)
	match kind:
		"block", "slab", "ramp":
			return {"id": id, "kind": kind, "surface": rest, "name": "%s %s" % [rest.capitalize(), kind]}
		"model":
			return {"id": id, "kind": "model", "file": rest, "name": rest.get_basename().capitalize()}
	for o in OBJECTS:
		if o[0] == id:
			return {"id": id, "kind": "object", "object": id, "name": o[1]}
	return {}


static func section_of(item: Dictionary) -> String:
	match item.kind:
		"block": return "Blocks"
		"slab": return "Slabs"
		"ramp": return "Ramps"
		"model": return "Models"
	return "Objects"


## The item that makes this cell (middle click picks it): ramps give the ramp, full cells the block.
static func for_cell(d: LevelData, c: Vector3i) -> Dictionary:
	var ch := d.get_cell(c.x, c.y, c.z)
	if ch == LevelData.AIR:
		return {}
	var s := d.surface_of(ch)
	return by_id(("ramp:" if d.shape_of(ch).begins_with("ramp") else "block:") + s)


## The item that makes this object.
static func for_object(o: Dictionary) -> Dictionary:
	match o.kind:
		"model": return by_id("model:" + o.file)
		"spawn": return by_id("spawn" if int(o.get("team", 0)) == 0 else "spawn:%d" % o.team)
		"pickup": return by_id("pickup:" + o.item)
		"pad", "teleporter", "dummy", "sign", "waypoint": return by_id(o.kind)
	return {}


# --------------------------------------------------------------------------- icons

## The item's icon (models: a rendered thumbnail once EditorThumbs has made it, until then null).
static func icon(item: Dictionary) -> Texture2D:
	if item.is_empty():
		return null
	if _icon_rev != Tiles.revision:   # a surface PNG changed: make the block icons again
		_icon_rev = Tiles.revision
		_icons.clear()
	if _icons.has(item.id):
		return _icons[item.id]
	var tex: Texture2D = null
	match item.kind:
		"block", "slab", "ramp":
			tex = _block_icon(item.surface, item.kind)
		"model":
			return EditorThumbs.get_thumb(item.file)   # cached there (and redrawn when the file changes)
		"object":
			tex = _object_icon(item.object)
	_icons[item.id] = tex
	return tex


static func _block_icon(surface: String, kind: String) -> Texture2D:
	var src := Tiles.image("surface_" + surface)
	if src == null:
		return null
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	for y in 16:
		for x in 16:
			var keep := true
			if kind == "slab":
				keep = y >= 8
			elif kind == "ramp":
				keep = x + y >= 15   # the lower right triangle: rises to the right
			if keep:
				var c := src.get_pixel(x * w / 16, y * h / 16)
				if kind == "ramp" and x + y == 15 or kind == "slab" and y == 8:
					c = c.lightened(0.25)   # a light edge on the top face
				img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _object_icon(id: String) -> Texture2D:
	for o in OBJECTS:
		if o[0] != id:
			continue
		var sprite: String = o[2]
		if sprite == "char":
			var src := Tiles.image("char_front")
			if src == null:
				return null
			var img := src.get_region(Rect2i(0, 0, 8, 16))   # the standing frame
			var tint: Color = Tiles.TEAM_COLORS[o[3]]
			for y in img.get_height():
				for x in img.get_width():
					var c := img.get_pixel(x, y)
					if c.a > 0.0:
						img.set_pixel(x, y, Color(c.lerp(tint, 0.6), c.a))
			return ImageTexture.create_from_image(img)
		if sprite != "":
			return Tiles.texture(sprite)
		return _symbol_icon(id)
	return null


## Small drawn icons for things without a sprite: a sign (a yellow board), a waypoint (a white dot).
static func _symbol_icon(id: String) -> Texture2D:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	if id == "sign":
		img.fill_rect(Rect2i(1, 3, 14, 8), Color("ffec27"))
		img.fill_rect(Rect2i(3, 5, 10, 1), Color("5f574f"))
		img.fill_rect(Rect2i(3, 8, 7, 1), Color("5f574f"))
		img.fill_rect(Rect2i(7, 11, 2, 5), Color("ab5236"))
	else:
		for y in 16:
			for x in 16:
				var d := Vector2(x - 7.5, y - 7.5).length()
				if d < 4.5:
					img.set_pixel(x, y, Color.WHITE if d < 3.5 else Color("5f574f"))
	return ImageTexture.create_from_image(img)
