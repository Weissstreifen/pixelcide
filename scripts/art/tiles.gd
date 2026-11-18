class_name Tiles
## All art in the game is authored here as text grids on an 8x8 tile grid.
## One char = one pixel, '.' = transparent. Every sprite's width and height must be
## a multiple of 8 (= made of 8x8 tiles). Textures are generated at runtime.

const PALETTE := {
	"0": Color("000000"), "1": Color("1d2b53"), "2": Color("7e2553"), "3": Color("008751"),
	"4": Color("ab5236"), "5": Color("5f574f"), "6": Color("c2c3c7"), "7": Color("fff1e8"),
	"8": Color("ff004d"), "9": Color("ffa300"), "a": Color("ffec27"), "b": Color("00e436"),
	"c": Color("29adff"), "d": Color("83769c"), "e": Color("ff77a8"), "f": Color("ffccaa"),
}

## Team / bot shirt colors (replace palette key "c").
const TEAM_COLORS := [
	Color("29adff"), Color("ff004d"), Color("00e436"), Color("ffa300"),
	Color("ff77a8"), Color("ffec27"), Color("83769c"), Color("7e2553"),
	Color("c2c3c7"), Color("008751"), Color("ab5236"), Color("1d2b53"),
]

# ----------------------------------------------------------------- character (8 x 16 = 2 tiles)
# Upper tile = head + torso, lower tile = legs. The bottom N rows of the lower tile flap.

const CHAR_FRONT := [
	"..5555..",
	".5ffff5.",
	".f0ff0f.",
	"..ffff..",
	".cccccc.",
	"cccccccc",
	"f.cccc.f",
	"..cccc..",
	# --- lower tile
	"..1111..",
	"..1111..",
	"..1..1..",
	"..1..1..",
	"..1..1..",
	"..1..1..",
	".00..00.",
	".00..00.",
]

const CHAR_BACK := [
	"..5555..",
	".555555.",
	".555555.",
	"..5555..",
	".cccccc.",
	"cccccccc",
	"f.cccc.f",
	"..cccc..",
	# --- lower tile
	"..1111..",
	"..1111..",
	"..1..1..",
	"..1..1..",
	"..1..1..",
	"..1..1..",
	".00..00.",
	".00..00.",
]

# ----------------------------------------------------------------- weapons: viewmodel (16x16, seen from behind)

const VM := {
	"pistol": [
		"................",
		"................",
		"................",
		"................",
		".......55.......",
		".......55.......",
		"......5665......",
		"......5665......",
		"......5555......",
		".....f5555f.....",
		"....ff5445ff....",
		"....fff44fff....",
		"....ffff4fff....",
		".....ffffff.....",
		".....ffffff.....",
		".....ffffff.....",
	],
	"mg": [
		".......00.......",
		".......55.......",
		".......55.......",
		".......55.......",
		"......5555......",
		"......5665......",
		".....556655.....",
		".....555555.....",
		".....555555.....",
		"....f555555f....",
		"...ff554455ff...",
		"...fff5445fff...",
		"...ffff44ffff...",
		"....ffffffff....",
		"....ffffffff....",
		"....ffffffff....",
	],
	"shotgun": [
		"................",
		"................",
		"................",
		"......0..0......",
		"......5..5......",
		"......5555......",
		"......5665......",
		"......5665......",
		".....445544.....",
		".....444444.....",
		"....f444444f....",
		"...ff444444ff...",
		"...fff4444fff...",
		"...ffff44ffff...",
		"....ffffffff....",
		"....ffffffff....",
	],
	"sniper": [
		".......0........",
		".......5........",
		".......5........",
		".......5........",
		".......5........",
		"......000.......",
		"......0c0.......",
		"......000.......",
		"......5555......",
		"......5445......",
		".....f5445f.....",
		"....ff4444ff....",
		"....fff44fff....",
		"....ffffffff....",
		".....ffffff.....",
		".....ffffff.....",
	],
	"hand": [
		"................",
		"................",
		"................",
		"................",
		"................",
		"................",
		"................",
		"................",
		"................",
		"......ff........",
		".....ffff.......",
		"....fffff.......",
		"....ffffff......",
		".....fffff......",
		".....ffff.......",
		".....ffff.......",
	],
}

# ----------------------------------------------------------------- weapons: pickups (16x8, side view)

const PICKUP := {
	"pistol": [
		"................",
		"..555555........",
		"..56666555......",
		"..5555555.......",
		".....44.........",
		".....44.........",
		".....4..........",
		"................",
	],
	"mg": [
		"................",
		"0555555555555...",
		"..566666665555..",
		"..55555555555...",
		"......44..5.....",
		"......44..5.....",
		"......4.........",
		"................",
	],
	"shotgun": [
		"................",
		"05555555554444..",
		"05555555554444..",
		".........444444.",
		"...........444..",
		"................",
		"................",
		"................",
	],
	"sniper": [
		".....000........",
		".....0c0........",
		"0555555555544444",
		".........4444444",
		"............444.",
		"................",
		"................",
		"................",
	],
}

# ----------------------------------------------------------------- misc 8x8 tiles

const MISC := {
	"health": [
		"........",
		"..7777..",
		".778877.",
		".788887.",
		".788887.",
		".778877.",
		"..7777..",
		"........",
	],
	"ammo": [
		"........",
		".444444.",
		".4aaaa4.",
		".4a44a4.",
		".444444.",
		".455554.",
		".444444.",
		"........",
	],
	"grenade": [
		"....55..",
		"...5..5.",
		"..3333..",
		".33b333.",
		".333333.",
		".333333.",
		"..3333..",
		"........",
	],
	"boom1": [
		"........",
		"...aa...",
		"..a77a..",
		".a7777a.",
		".a7777a.",
		"..a77a..",
		"...aa...",
		"........",
	],
	"boom2": [
		".9.a..9.",
		"..9aa9..",
		"9aa77aa.",
		".a7777a9",
		"9a7777a.",
		".aa77aa9",
		"..9aa9..",
		".9..a.9.",
	],
	"boom3": [
		"5.9..9.5",
		".9.55.9.",
		"9.5..5.9",
		".5....5.",
		".5....5.",
		"9.5..5.9",
		".9.55.9.",
		"5.9..9.5",
	],
	"hole": [
		"........",
		"........",
		"...00...",
		"..0500..",
		"..0050..",
		"...00...",
		"........",
		"........",
	],
	"flash": [
		"...a....",
		".a.a.a..",
		"..a7a...",
		"aa777aa.",
		"..a7a...",
		".a.a.a..",
		"...a....",
		"........",
	],
	"spark": [
		"........",
		"........",
		"...7....",
		"..777...",
		"...7....",
		"........",
		"........",
		"........",
	],
}

# ----------------------------------------------------------------- level surfaces (8x8, 1 tile = 1 m)

const SURFACE := {
	"floor": [
		"dddddd51",
		"d5555551",
		"d5555551",
		"d5555551",
		"d5555551",
		"d5555551",
		"55555551",
		"11111111",
	],
	"brick": [
		"55555555",
		"49444445",
		"44444445",
		"44444445",
		"55555555",
		"44459444",
		"44454444",
		"44454444",
	],
	"metal": [
		"11111110",
		"1dddddd0",
		"1d5dd5d0",
		"1dddddd0",
		"1dddddd0",
		"1d5dd5d0",
		"1dddddd0",
		"00000000",
	],
	"pad": [
		"99999999",
		"9aaaaaa9",
		"9a9aa9a9",
		"9aa99aa9",
		"9a9aa9a9",
		"9aa99aa9",
		"9aaaaaa9",
		"99999999",
	],
	"hazard": [
		"aa11aa11",
		"a11aa11a",
		"11aa11aa",
		"1aa11aa1",
		"aa11aa11",
		"a11aa11a",
		"11aa11aa",
		"1aa11aa1",
	],
	"grass": [
		"33333333",
		"333b3333",
		"33333333",
		"3333333b",
		"33333333",
		"3b333333",
		"33333b33",
		"33333333",
	],
	"dark": [
		"11111110",
		"1d111110",
		"11111110",
		"11111110",
		"11111110",
		"11111d10",
		"11111110",
		"00000000",
	],
	"wood": [
		"44444444",
		"99494944",
		"44444444",
		"44449444",
		"44444444",
		"94944444",
		"44444444",
		"44444494",
	],
}

static var _tex_cache: Dictionary = {}
static var _img_cache: Dictionary = {}


## Build an Image from a text grid. `swaps` maps palette key -> Color.
static func image(rows: Array, swaps: Dictionary = {}) -> Image:
	var h := rows.size()
	var w: int = rows[0].length()
	if w % 8 != 0 or h % 8 != 0:
		push_error("Sprite is not on the 8x8 tile grid: %dx%d" % [w, h])
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		var row: String = rows[y]
		if row.length() != w:
			push_error("Sprite row %d has length %d, expected %d" % [y, row.length(), w])
		for x in mini(w, row.length()):
			var ch := row[x]
			if ch == ".":
				continue
			var c: Color = swaps.get(ch, PALETTE.get(ch, Color.MAGENTA))
			img.set_pixel(x, y, c)
	return img


static func texture(id: String, rows: Array, swaps: Dictionary = {}) -> ImageTexture:
	var key := id + str(swaps)
	if _tex_cache.has(key):
		return _tex_cache[key]
	var t := ImageTexture.create_from_image(cached_image(id, rows, swaps))
	_tex_cache[key] = t
	return t


static func cached_image(id: String, rows: Array, swaps: Dictionary = {}) -> Image:
	var key := id + str(swaps)
	if not _img_cache.has(key):
		_img_cache[key] = image(rows, swaps)
	return _img_cache[key]


static func team_swap(team_index: int) -> Dictionary:
	return {"c": TEAM_COLORS[team_index % TEAM_COLORS.size()]}


static func surface_material(id: String) -> StandardMaterial3D:
	var key := "mat_" + id
	if _tex_cache.has(key):
		return _tex_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = texture("surf_" + id, SURFACE[id])
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_tex_cache[key] = m
	return m


## Billboard sprite material (pickups, explosions, decals).
static func sprite_material(tex: Texture2D, billboard := true, unshaded := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if billboard:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
