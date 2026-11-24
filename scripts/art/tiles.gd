class_name Tiles
## All art comes from PNG files in `assets/sprites/` (one file per sprite, drawn in Aseprite or anything
## else). Width and height of every sprite must be multiples of 8 (= made of 8x8 tiles).
##
## Files are watched while the game runs: save a PNG and the game picks it up within half a second
## (textures are updated in place, so everything that uses them changes at once).
##
## Team color: pixels of exactly TEAM_KEY (#29adff) in the character sprites become the team color.

const DIR := "res://assets/sprites/"
const TEAM_KEY := Color("29adff")
const TEAM_COLORS := [
	Color("29adff"), Color("ff004d"), Color("00e436"), Color("ffa300"),
	Color("ff77a8"), Color("ffec27"), Color("83769c"), Color("7e2553"),
	Color("c2c3c7"), Color("008751"), Color("ab5236"), Color("1d2b53"),
]

static var revision := 0                 # goes up whenever a sprite file changed
static var _raw: Dictionary = {}         # name -> Image (as in the file)
static var _mtime: Dictionary = {}       # name -> modified time
static var _img_cache: Dictionary = {}   # key -> Image (with swaps)
static var _tex_cache: Dictionary = {}   # key -> ImageTexture
static var _mat_cache: Dictionary = {}   # surface -> material
static var _poll_t := 0.0
static var _failed: Dictionary = {}      # names that could not be loaded (magenta), retried by poll()


static func path_of(sprite_name: String) -> String:
	return DIR + sprite_name + ".png"


static func exists(sprite_name: String) -> bool:
	return FileAccess.file_exists(path_of(sprite_name)) or ResourceLoader.exists(path_of(sprite_name))


static func _load_file(sprite_name: String) -> Image:
	var path := path_of(sprite_name)
	var img: Image = null
	if FileAccess.file_exists(path):
		# read the raw file (works for files the editor has not imported yet and for hot reload)
		var bytes := FileAccess.get_file_as_bytes(path)
		img = Image.new()
		if img.load_png_from_buffer(bytes) != OK:
			img = null
	if img == null and ResourceLoader.exists(path):
		# exported builds: the sprites are imported as Images (importer "image"), read straight from the
		# pack. A texture import would need a read back from the GPU, which can fail (magenta walls).
		var res: Resource = load(path)
		if res is Image:
			img = (res as Image).duplicate()
		elif res is Texture2D:
			img = (res as Texture2D).get_image()
	if img == null:
		push_warning("missing sprite: " + path)
		if exists(sprite_name):
			_failed[sprite_name] = true   # there but failed to load: poll() tries again
		img = Image.create(8, 8, false, Image.FORMAT_RGBA8)
		img.fill(Color.MAGENTA)
	else:
		_failed.erase(sprite_name)
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	if img.get_width() % 8 != 0 or img.get_height() % 8 != 0:
		push_warning("%s is %dx%d, not on the 8x8 tile grid" % [path, img.get_width(), img.get_height()])
	return img


static func raw(sprite_name: String) -> Image:
	if not _raw.has(sprite_name):
		_raw[sprite_name] = _load_file(sprite_name)
		_mtime[sprite_name] = FileAccess.get_modified_time(path_of(sprite_name))
	return _raw[sprite_name]


static func _key(sprite_name: String, swaps: Dictionary) -> String:
	if swaps.is_empty():
		return sprite_name
	var parts := PackedStringArray()
	for k in swaps:
		parts.append(Color(k).to_html() + ">" + Color(swaps[k]).to_html())
	return sprite_name + "|" + ",".join(parts)


static func _apply_swaps(src: Image, swaps: Dictionary) -> Image:
	var img := src.duplicate() as Image
	if swaps.is_empty():
		return img
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			for k in swaps:
				var key: Color = k
				if absf(c.r - key.r) < 0.01 and absf(c.g - key.g) < 0.01 and absf(c.b - key.b) < 0.01:
					img.set_pixel(x, y, swaps[k])
					break
	return img


## The sprite as an Image (with color swaps: {Color from: Color to}). Cached; replaced on hot reload.
static func image(sprite_name: String, swaps: Dictionary = {}) -> Image:
	var key := _key(sprite_name, swaps)
	if not _img_cache.has(key):
		_img_cache[key] = _apply_swaps(raw(sprite_name), swaps)
	return _img_cache[key]


## The sprite as a texture. The same object is returned every time and updated in place on hot reload.
static func texture(sprite_name: String, swaps: Dictionary = {}) -> ImageTexture:
	var key := _key(sprite_name, swaps)
	if not _tex_cache.has(key):
		_tex_cache[key] = ImageTexture.create_from_image(image(sprite_name, swaps))
	return _tex_cache[key]


static func team_swap(team_index: int) -> Dictionary:
	return {TEAM_KEY: TEAM_COLORS[team_index % TEAM_COLORS.size()]}


## Names of all surfaces (assets/sprites/surface_<name>.png).
static func surface_names() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(DIR):
		f = f.trim_suffix(".import")
		if f.begins_with("surface_") and f.ends_with(".png"):
			var n := f.trim_prefix("surface_").trim_suffix(".png")
			if not n in out:
				out.append(n)
	return out


static func surface_material(id: String) -> StandardMaterial3D:
	if _mat_cache.has(id):
		return _mat_cache[id]
	var sprite := "surface_" + id
	if not exists(sprite):
		push_warning("unknown surface '%s', using stone" % id)
		sprite = "surface_stone"
	var m := StandardMaterial3D.new()
	m.albedo_texture = texture(sprite)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * (8.0 / maxf(8.0, raw(sprite).get_width()))
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_mat_cache[id] = m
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


## Call every frame: checks the sprite files twice a second and reloads changed ones.
static func poll(delta: float) -> void:
	_poll_t -= delta
	if _poll_t > 0.0:
		return
	_poll_t = 0.5
	var changed := []
	for sprite_name in _raw:
		var t := FileAccess.get_modified_time(path_of(sprite_name))
		if t != _mtime[sprite_name] or _failed.has(sprite_name):
			_mtime[sprite_name] = t
			changed.append(sprite_name)
	if changed.is_empty():
		return
	for sprite_name in changed:
		_raw[sprite_name] = _load_file(sprite_name)
		for key: String in _img_cache.keys():
			if key == sprite_name or key.begins_with(sprite_name + "|"):
				_img_cache.erase(key)
		for key: String in _tex_cache.keys():
			if key == sprite_name or key.begins_with(sprite_name + "|"):
				var swaps := {}
				var bar := key.find("|")
				if bar >= 0:
					for pair in key.substr(bar + 1).split(","):
						var ab := pair.split(">")
						swaps[Color(ab[0])] = Color(ab[1])
				(_tex_cache[key] as ImageTexture).set_image(image(sprite_name, swaps))
		print("sprite reloaded: ", path_of(sprite_name))
	revision += 1


## Drops every cached image, texture and material (on exit, so nothing leaks).
static func clear() -> void:
	_raw.clear()
	_mtime.clear()
	_failed.clear()
	_img_cache.clear()
	_tex_cache.clear()
	_mat_cache.clear()
