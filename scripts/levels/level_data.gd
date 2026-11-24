class_name LevelData
extends RefCounted
## A level in memory: a grid of cells built in layers (docs/level_format.md, version 2) plus objects.
## Used by the game (LevelBuilder builds meshes and collision from it) and the level editor.

const SPAWN_NAMES := ["Spawn (any team)", "Spawn team 1", "Spawn team 2"]   # by spawn team (0 any, 1, 2)
const SPAWN_COLORS := [2, 1, 0]   # Tiles.TEAM_COLORS index per spawn team: green any, red team 1, blue team 2

const AIR := "."
const SHAPES := ["block", "ramp_n", "ramp_e", "ramp_s", "ramp_w"]
const PALETTE_CHARS := "BMWGDHPFabcdefghijklmnopqrstuvwxyzACEIJKLNOQRSTUVXYZ0123456789!$%&'()*+,-/:;<=>?@[\\]^_`{|}~"

var level_name := "Untitled"
var bots := -1                    # bots offline on this level (-1 = the Feel Studio's bots.count)
var cell_w := 1.0                 # x / z size of a cell
var cell_h := 0.5                 # layer height
var origin := Vector3.ZERO        # world position of the min corner of cell (0, 0, 0)
var sx := 0
var sy := 0
var sz := 0
var cells := PackedByteArray()    # sx * sy * sz palette characters (ASCII codes); '.' = air
var palette := {}                 # char (String) -> {"surface": String, "shape": String}
var objects: Array = []           # Dictionary: {"kind": ..., fields...}; unknown lines {"kind": "raw", "line": ...}
var extra_lines := PackedStringArray()   # unknown top-level statements, kept as they are


static func create(p_sx: int, p_sy: int, p_sz: int, p_origin := Vector3.ZERO) -> LevelData:
	var d := LevelData.new()
	d.origin = p_origin
	d.resize(p_sx, p_sy, p_sz)
	return d


func resize(nx: int, ny: int, nz: int, shift := Vector3i.ZERO) -> void:
	## New size; `shift` moves the old content by that many cells (and the origin the other way).
	var old := cells
	var ox := sx
	var oy := sy
	var oz := sz
	sx = maxi(1, nx)
	sy = maxi(1, ny)
	sz = maxi(1, nz)
	cells = PackedByteArray()
	cells.resize(sx * sy * sz)
	cells.fill(AIR.unicode_at(0))
	for y in oy:
		for z in oz:
			for x in ox:
				var c := old[(y * oz + z) * ox + x]
				var n := Vector3i(x, y, z) + shift
				if in_bounds(n):
					cells[(n.y * sz + n.z) * sx + n.x] = c
	origin -= Vector3(shift.x * cell_w, shift.y * cell_h, shift.z * cell_w)


func in_bounds(c: Vector3i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.z >= 0 and c.x < sx and c.y < sy and c.z < sz


func get_cell(x: int, y: int, z: int) -> String:
	if x < 0 or y < 0 or z < 0 or x >= sx or y >= sy or z >= sz:
		return AIR
	return char(cells[(y * sz + z) * sx + x])


func set_cell(x: int, y: int, z: int, ch: String) -> void:
	if x < 0 or y < 0 or z < 0 or x >= sx or y >= sy or z >= sz:
		return
	cells[(y * sz + z) * sx + x] = ch.unicode_at(0)


func is_solid(x: int, y: int, z: int) -> bool:
	return get_cell(x, y, z) != AIR


func shape_of(ch: String) -> String:
	return palette[ch].shape if palette.has(ch) else "block"


func surface_of(ch: String) -> String:
	return palette[ch].surface if palette.has(ch) else "stone"


## The palette character for a surface + shape, added to the palette if needed ("" if it is full).
func tile_char(surface: String, shape: String) -> String:
	for ch in palette:
		if palette[ch].surface == surface and palette[ch].shape == shape:
			return ch
	for k in PALETTE_CHARS.length():
		var ch := PALETTE_CHARS[k]
		if not palette.has(ch):
			palette[ch] = {"surface": surface, "shape": shape}
			return ch
	return ""


func cell_min(x: int, y: int, z: int) -> Vector3:
	return origin + Vector3(x * cell_w, y * cell_h, z * cell_w)


func cell_center(x: int, y: int, z: int) -> Vector3:
	return cell_min(x, y, z) + Vector3(cell_w * 0.5, cell_h * 0.5, cell_w * 0.5)


## Cell that contains a world point (may be out of bounds).
func cell_at(p: Vector3) -> Vector3i:
	var l := p - origin
	return Vector3i(floori(l.x / cell_w), floori(l.y / cell_h), floori(l.z / cell_w))


func layer_y(y: int) -> float:
	return origin.y + y * cell_h


## Drops palette entries no cell uses.
func compact_palette() -> void:
	var used := {}
	for b in cells:
		used[char(b)] = true
	for ch in palette.keys():
		if not used.has(ch):
			palette.erase(ch)


## Smallest box of cells that holds every solid cell: [Vector3i min, Vector3i max] (max inclusive), or [] if empty.
func used_bounds() -> Array:
	var lo := Vector3i(sx, sy, sz)
	var hi := Vector3i(-1, -1, -1)
	var air := AIR.unicode_at(0)
	for y in sy:
		for z in sz:
			var row := (y * sz + z) * sx
			for x in sx:
				if cells[row + x] != air:
					lo = Vector3i(mini(lo.x, x), mini(lo.y, y), mini(lo.z, z))
					hi = Vector3i(maxi(hi.x, x), maxi(hi.y, y), maxi(hi.z, z))
	return [] if hi.x < 0 else [lo, hi]


func duplicate_level() -> LevelData:
	var d := LevelData.new()
	d.level_name = level_name
	d.bots = bots
	d.cell_w = cell_w
	d.cell_h = cell_h
	d.origin = origin
	d.sx = sx
	d.sy = sy
	d.sz = sz
	d.cells = cells.duplicate()
	d.palette = palette.duplicate(true)
	d.objects = objects.duplicate(true)
	d.extra_lines = extra_lines.duplicate()
	return d


# =========================================================================== objects

func objects_of(kind: String) -> Array:
	return objects.filter(func(o: Dictionary) -> bool: return o.kind == kind)


# =========================================================================== text format

static func tokenize(line: String) -> PackedStringArray:
	var out := PackedStringArray()
	var i := 0
	var n := line.length()
	while i < n:
		var c := line[i]
		if c == " " or c == "\t" or c == "\r":
			i += 1
			continue
		if c == "#":
			break
		if c == '"':
			var j := line.find('"', i + 1)
			if j < 0:
				j = n
			out.append(line.substr(i + 1, j - i - 1))
			i = j + 1
			continue
		var k := i
		while k < n and line[k] != " " and line[k] != "\t" and line[k] != "\r":
			k += 1
		out.append(line.substr(i, k - i))
		i = k
	return out


## Parses a level file. Returns null (and pushes an error) if it is not a version 2 level.
static func parse(text: String) -> LevelData:
	var d := LevelData.new()
	var lines := text.split("\n")
	var i := 0
	var version := 0
	var size_set := false
	while i < lines.size():
		var t := tokenize(lines[i])
		i += 1
		if t.is_empty():
			continue
		var v3 := func(k: int) -> Vector3: return Vector3(float(t[k]), float(t[k + 1]), float(t[k + 2]))
		match t[0]:
			"paper_level":
				version = int(t[1]) if t.size() > 1 else 1
			"name":
				d.level_name = t[1] if t.size() > 1 else "Untitled"
			"bots":
				d.bots = int(t[1])
			"cell":
				d.cell_w = float(t[1])
				d.cell_h = float(t[2])
			"origin":
				d.origin = v3.call(1)
			"size":
				d.resize(int(t[1]), int(t[2]), int(t[3]))
				size_set = true
			"tile":
				if t.size() >= 4 and t[1].length() == 1:
					d.palette[t[1]] = {"surface": t[2], "shape": t[3] if t[3] in SHAPES else "block"}
			"layer":
				var y := int(t[1])
				for z in d.sz:
					if i >= lines.size():
						break
					var row := lines[i].strip_edges(false, true)
					i += 1
					if y < 0 or y >= d.sy:
						continue
					for x in mini(row.length(), d.sx):
						d.cells[(y * d.sz + z) * d.sx + x] = row.unicode_at(x)
			"spawn":
				# optional team: 0 any (free for all uses every spawn), 1 / 2 only that team in team modes
				d.objects.append({"kind": "spawn", "pos": v3.call(1), "yaw": float(t[4]),
					"team": int(t[5]) if t.size() > 5 and t[5].is_valid_int() else 0})
			"waypoint":
				d.objects.append({"kind": "waypoint", "pos": v3.call(1)})
			"pickup":
				d.objects.append({"kind": "pickup", "pos": v3.call(1), "item": t[4]})
			"pad":
				d.objects.append({"kind": "pad", "pos": v3.call(1), "vel": v3.call(4),
					"size": Vector2(float(t[7]), float(t[8]))})
			"dummy":
				d.objects.append({"kind": "dummy", "pos": v3.call(1), "yaw": float(t[4]),
					"mode": t[5] if t.size() > 5 else "normal"})
			"sign":
				d.objects.append({"kind": "sign", "pos": v3.call(1), "yaw": float(t[4]),
					"text": t[5] if t.size() > 5 else ""})
			"teleporter":
				d.objects.append({"kind": "teleporter", "pos": v3.call(1), "name": t[4],
					"target": t[5] if t.size() > 5 and t[5] != "-" else "", "yaw": float(t[6]) if t.size() > 6 else 0.0})
			"model":
				d.objects.append({"kind": "model", "file": t[1], "pos": v3.call(2), "yaw": float(t[5]),
					"scale": float(t[6]) if t.size() > 6 else 1.0, "ghost": t.size() > 7 and t[7] == "ghost"})
			_:
				d.objects.append({"kind": "raw", "line": lines[i - 1]})
	if version != 2 or not size_set:
		push_error("not a version 2 level file (paper_level 2 with a size line)")
		return null
	return d


static func load_file(path: String) -> LevelData:
	if not FileAccess.file_exists(path):
		push_error("level file not found: " + path)
		return null
	return parse(FileAccess.get_file_as_string(path))


static func _n(v: float) -> String:
	var t := ("%.3f" % v).rstrip("0").rstrip(".")
	return "0" if t == "-0" or t == "" else t


static func _v(p: Vector3) -> String:
	return "%s %s %s" % [_n(p.x), _n(p.y), _n(p.z)]


func to_text() -> String:
	compact_palette()
	var out := PackedStringArray()
	out.append("paper_level 2")
	out.append('name "%s"' % level_name)
	if bots >= 0:
		out.append("bots %d" % bots)
	out.append("cell %s %s" % [_n(cell_w), _n(cell_h)])
	out.append("origin " + _v(origin))
	out.append("size %d %d %d" % [sx, sy, sz])
	out.append("")
	var keys := palette.keys()
	keys.sort()
	for ch in keys:
		out.append("tile %s %s %s" % [ch, palette[ch].surface, palette[ch].shape])
	var air := AIR.unicode_at(0)
	for y in sy:
		var empty := true
		var start := y * sz * sx
		for k in sz * sx:
			if cells[start + k] != air:
				empty = false
				break
		if empty:
			continue
		out.append("")
		out.append("layer %d" % y)
		for z in sz:
			out.append(cells.slice(start + z * sx, start + (z + 1) * sx).get_string_from_ascii())
	out.append("")
	for o in objects:
		match o.kind:
			"spawn": out.append("spawn %s %s%s" % [_v(o.pos), _n(o.yaw), (" %d" % o.team) if int(o.get("team", 0)) != 0 else ""])
			"waypoint": out.append("waypoint " + _v(o.pos))
			"pickup": out.append("pickup %s %s" % [_v(o.pos), o.item])
			"pad": out.append("pad %s %s %s %s" % [_v(o.pos), _v(o.vel), _n(o.size.x), _n(o.size.y)])
			"dummy": out.append("dummy %s %s %s" % [_v(o.pos), _n(o.yaw), o.mode])
			"sign": out.append('sign %s %s "%s"' % [_v(o.pos), _n(o.yaw), o.text])
			"teleporter": out.append("teleporter %s %s %s %s" % [_v(o.pos), o.name, o.target if o.target != "" else "-", _n(o.yaw)])
			"model": out.append("model %s %s %s %s%s" % [o.file, _v(o.pos), _n(o.yaw), _n(o.scale), " ghost" if o.ghost else ""])
			"raw": out.append(o.line)
	return "\n".join(out) + "\n"


func save_file(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("can't write " + path)
		return false
	f.store_string(to_text())
	return true
