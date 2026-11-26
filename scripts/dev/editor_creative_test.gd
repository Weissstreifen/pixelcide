extends Node
## Dev: the first person level editor. Looks at the ground and builds (block, half block, ramp facing, model,
## spawn), breaks, picks, turns, undoes / redoes, builds past the edge (the level grows), saves and reloads.
## godot --path . -- --edit levels/movement_lab.level --mute --dev-script res://scripts/dev/editor_creative_test.gd [--out DIR]
var ed: LevelEditor
var fails := 0


func _ready() -> void:
	_run.call_deferred()


func check(what: String, ok: bool, info: Variant = "") -> void:
	print("[creative] %s %s %s" % ["ok  " if ok else "FAIL", what, info])
	if not ok:
		fails += 1


func settle() -> void:
	for k in 3:
		await get_tree().physics_frame
	await get_tree().process_frame


## Looks straight down from above (x, z): the target under the crosshair.
func look_down(x: float, z: float) -> Dictionary:
	ed.camera.position = Vector3(x, 30, z)
	ed.pitch = deg_to_rad(-89.9)
	ed._apply_look()
	await settle()
	return ed.ray_target(Vector3(x, 30, z), Vector3.DOWN)


## A spot with open ground: the ray down hits a cell, with 4 m of air above it.
func free_spot() -> Vector2:
	for k in 400:
		var x := -20.5 + (k % 20) * 2.0
		var z := -20.5 + (k / 20) * 2.0
		var t: Dictionary = await look_down(x, z)
		if t.get("type", "") == "cell" and t.point.y < 20.0:
			var c: Vector3i = t.cell
			var free := true
			for dy in range(1, 9):
				for dx in 4:
					if ed.data.is_solid(c.x + dx, c.y + dy, c.z):
						free = false
			if free:
				return Vector2(x, z)
	return Vector2(0.5, 0.5)


func _run() -> void:
	ed = get_parent()
	await settle()
	var d := ed.data
	var spot := await free_spot()
	print("[creative] building at ", spot)
	# --- a block on the ground: two layers above the hit cell
	var t: Dictionary = await look_down(spot.x, spot.y)
	check("looking down hits a cell", t.get("type", "") == "cell", t)
	var ground: Vector3i = t.cell
	ed.place(EditorItems.by_id("block:brick"), t)
	var a := ground + Vector3i(0, 1, 0)
	var b := ground + Vector3i(0, 2, 0)
	check("block = 2 layers of brick", d.surface_of(d.get_cell(a.x, a.y, a.z)) == "brick" and d.is_solid(b.x, b.y, b.z) \
		and not d.is_solid(b.x, b.y + 1, b.z))
	# the same aim again at once (the new block has no collision yet): no room, nothing happens, no error
	check("ramp into a full cell: nothing placed", not ed.place(EditorItems.by_id("ramp:brick"), t))
	ed._cells_for(EditorItems.by_id("ramp:brick"), t)   # the preview asks the same every frame
	# a ramp against the side of the block
	var side := {"type": "cell", "cell": a, "place": a + Vector3i(1, 0, 0), "point": d.cell_min(a.x + 1, a.y, a.z), "normal": Vector3.RIGHT}
	check("ramp on a side face", ed.place(EditorItems.by_id("ramp:brick"), side) and d.shape_of(d.get_cell(a.x + 1, a.y, a.z)).begins_with("ramp"))
	ed.undo()
	ed._process(0.0)
	t = await look_down(spot.x, spot.y)
	check("now the block's top is hit", t.get("cell", Vector3i.ZERO) == b, t.get("cell"))
	ed.toggle_half()
	ed.place(EditorItems.by_id("block:wood"), t)
	check("half block = 1 layer", d.surface_of(d.get_cell(b.x, b.y + 1, b.z)) == "wood" and not d.is_solid(b.x, b.y + 2, b.z))
	ed.toggle_half()
	# a whole block on top of the half block fills the rest of that metre (one layer), the next a full one
	var top3 := {"type": "cell", "cell": b + Vector3i(0, 1, 0), "place": b + Vector3i(0, 2, 0), "point": Vector3.ZERO, "normal": Vector3.UP}
	ed.place(EditorItems.by_id("block:stone"), top3)
	check("block on a half block fills up the metre", d.surface_of(d.get_cell(b.x, b.y + 2, b.z)) == "stone" and not d.is_solid(b.x, b.y + 3, b.z))
	# breaking takes the whole metre: the wood half and the stone half
	ed.break_target({"type": "cell", "cell": b + Vector3i(0, 2, 0)})
	check("break removes the whole 1 m block", not d.is_solid(b.x, b.y + 1, b.z) and not d.is_solid(b.x, b.y + 2, b.z) and d.is_solid(b.x, b.y, b.z))
	ed.undo()
	ed.undo()
	# --- a ramp rises away from you
	ed._process(0.0)
	t = await look_down(spot.x + 2.0, spot.y)
	ed.yaw = 0.0   # facing north (-z)
	ed.pitch = deg_to_rad(-60)
	ed._apply_look()
	ed.place(EditorItems.by_id("ramp:stone"), t)
	var rc: Vector3i = t.place
	check("ramp facing north", d.shape_of(d.get_cell(rc.x, rc.y, rc.z)) == "ramp_n", d.shape_of(d.get_cell(rc.x, rc.y, rc.z)))
	ed.rotate_target({"type": "cell", "cell": rc}, -90.0)
	check("R turns the ramp", d.shape_of(d.get_cell(rc.x, rc.y, rc.z)) == "ramp_e", d.shape_of(d.get_cell(rc.x, rc.y, rc.z)))
	# --- left click: places what you hold; with the eraser (E) it breaks
	ed.set_slot_item(ed.slot, EditorItems.by_id("block:stone"))
	ed.toggle_half()
	var lc: Dictionary = {"type": "cell", "cell": rc, "place": rc + Vector3i(0, 1, 0), "point": Vector3.ZERO, "normal": Vector3.UP}
	ed.target = lc
	ed._act(MOUSE_BUTTON_LEFT)
	check("left click places", d.surface_of(d.get_cell(rc.x, rc.y + 1, rc.z)) == "stone" and d.is_solid(rc.x, rc.y + 1, rc.z))
	ed.toggle_eraser()
	ed.target = {"type": "cell", "cell": rc + Vector3i(0, 1, 0), "place": rc + Vector3i(0, 2, 0), "point": Vector3.ZERO, "normal": Vector3.UP}
	ed._act(MOUSE_BUTTON_LEFT)
	check("eraser: left click breaks", not d.is_solid(rc.x, rc.y + 1, rc.z))
	ed.toggle_eraser()
	ed.toggle_half()
	# --- break, undo, redo
	ed.break_target({"type": "cell", "cell": rc})
	check("break empties the cell", not d.is_solid(rc.x, rc.y, rc.z))
	ed.undo()
	check("undo brings it back", d.shape_of(d.get_cell(rc.x, rc.y, rc.z)) == "ramp_e")
	ed.redo()
	check("redo breaks it again", not d.is_solid(rc.x, rc.y, rc.z))
	# --- a model and a spawn, looked at, picked, turned, removed
	ed._process(0.0)
	var n0 := d.objects.size()
	t = await look_down(6.5, 6.5)
	ed.place(EditorItems.by_id("model:crates.bbmodel"), t)
	check("model placed", d.objects.size() == n0 + 1 and d.objects[-1].kind == "model", d.objects[-1])
	var mi := d.objects.size() - 1
	t = await look_down(6.5, 6.5)
	check("looking at the model", t.get("type", "") == "object" and t.index == mi, t)
	var y0: float = d.objects[mi].yaw
	ed.rotate_target(t, -15.0)
	check("R turns a model by 15", is_equal_approx(wrapf(d.objects[mi].yaw - y0, -180, 180), -15.0), d.objects[mi].yaw)
	# drag the scale field to the right with real mouse events through the window (the panel needs a
	# visible mouse): the scale grows, the whole drag is one undo step; a click without dragging types
	if DisplayServer.get_name() != "headless":
		ed.ui.show_props(mi)
		await get_tree().process_frame
		await get_tree().process_frame
		var nums: Array = ed.ui._props_box.find_children("*", "EditorNumber", true, false)
		var field: EditorNumber = nums[-1]
		var at := field.get_global_rect().get_center()
		var undo_n: int = ed._undo.size()
		var vp := get_viewport()
		var press := func(down: bool) -> void:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = down
			ev.position = at
			ev.global_position = at
			vp.push_input(ev)
		press.call(true)
		for k in 10:
			var mv := InputEventMouseMotion.new()
			at += Vector2(2, 0)
			mv.position = at
			mv.global_position = at
			mv.relative = Vector2(2, 0)
			mv.button_mask = MOUSE_BUTTON_MASK_LEFT
			vp.push_input(mv)
		press.call(false)
		check("dragging the scale field", is_equal_approx(d.objects[mi].scale, 1.0 + 20 * 0.05) and ed._undo.size() == undo_n + 1,
			[d.objects[mi].scale, ed._undo.size() - undo_n])
		press.call(true)
		press.call(false)
		check("a click types instead", field.has_focus() and is_equal_approx(d.objects[mi].scale, 2.0))
		field.text = "3"
		field.text_submitted.emit("3")
		check("typed 3", is_equal_approx(d.objects[mi].scale, 3.0), d.objects[mi].scale)
		ed.undo()
		ed.undo()
		check("undo takes typing and drag back", is_equal_approx(d.objects[mi].scale, 1.0), d.objects[mi].scale)
		ed.ui._close_all()
	ed.change_object(mi, func(o: Dictionary) -> void: o.scale = 2.0)
	ed.pick(t)
	var held: Dictionary = ed.hotbar[ed.slot]
	check("middle click: a copy that keeps its scale", held.get("template", {}).get("scale", 0.0) == 2.0, held)
	ed.target = t   # still aimed at it when it goes (the next physics frame aims again)
	ed.remove_object(mi)
	check("model removed", d.objects.size() == n0)
	ed.target = t
	ed.ui._describe(ed.target)
	ed._show_target()
	ed.rotate_target(t, 90.0)
	ed.pick(t)
	ed.break_target(t)
	check("a stale aim at the removed model does nothing", d.objects.size() == n0 and ed.target.is_empty())
	ed.undo()
	check("undo puts it back", d.objects.size() == n0 + 1)
	ed.place(EditorItems.by_id("spawn:2"), await look_down(9.5, 9.5))
	check("team 2 spawn placed", d.objects[-1].kind == "spawn" and d.objects[-1].team == 2, d.objects[-1])
	# --- rectangle: a 4 x 3 floor of blocks (2 layers thick) on the ground, in two clicks
	ed._process(0.0)
	ed.slot = 0
	ed.set_slot_item(0, EditorItems.by_id("block:wood"))
	ed.set_mode("rectangle")
	var g := ground
	var top := {"type": "cell", "cell": g, "place": g + Vector3i(0, 1, 0), "point": d.cell_center(g.x, g.y, g.z), "normal": Vector3.UP}
	var g2 := g + Vector3i(3, 5, 2)   # the other corner aimed higher: the rectangle stays flat
	var top2 := {"type": "cell", "cell": g2, "place": g2 + Vector3i(0, 1, 0), "point": Vector3.ZERO, "normal": Vector3.UP}
	var nwood := func() -> int:
		var n := 0
		for y in range(g.y + 1, g.y + 8):
			for z in range(g.z, g.z + 3):
				for x in range(g.x, g.x + 4):
					if d.surface_of(d.get_cell(x, y, z)) == "wood" and d.is_solid(x, y, z):
						n += 1
		return n
	var before_rect: int = nwood.call()
	ed.region_click("place", top)
	check("first corner set", not ed.corner.is_empty())
	ed.region_click("place", top2)
	var made: int = nwood.call() - before_rect
	check("rectangle filled flat, block thick", made >= 4 * 3 * 2 - 3 and not d.is_solid(g.x + 2, g.y + 3, g.z + 1), made)
	# --- box erase: empties the cells and removes an object inside
	ed.set_mode("box")
	ed.add_object(ed.make_object(EditorItems.by_id("pickup:health"), d.cell_min(g.x + 1, g.y + 1, g.z + 1), 0.0))
	var nobj := d.objects.size()
	ed.region_click("erase", {"type": "cell", "cell": g + Vector3i(0, 1, 0), "place": g, "point": Vector3.ZERO, "normal": Vector3.UP})
	ed.region_click("erase", {"type": "cell", "cell": g + Vector3i(3, 1, 2), "place": g, "point": Vector3.ZERO, "normal": Vector3.UP})
	check("box: ground area set, now the height", ed.corner.has("base"), ed.corner.get("base"))
	# look level at the height of layer g.y + 2 from beside the far corner: the box reaches up to it
	var pil: Vector3 = ed.corner.pillar
	ed.camera.position = Vector3(pil.x + 6.0, d.cell_center(0, g.y + 2, 0).y, pil.z)
	ed.yaw = deg_to_rad(90)   # facing -x, toward the pillar
	ed.pitch = 0.0
	ed._apply_look()
	var rr: Array = ed.region({})
	check("box height follows the aim", rr[1].y == g.y + 2 and rr[0].y == g.y + 1, rr)
	ed.region_click("erase", {})
	check("box erase emptied the floor", nwood.call() == 0 or nwood.call() < made, nwood.call())
	check("box erase removed the pickup", d.objects.size() == nobj - 1, [nobj, d.objects.size()])
	ed.undo()
	check("one undo brings cells and pickup back", d.objects.size() == nobj and nwood.call() >= made, nwood.call())
	ed.set_mode("single")
	# --- ramp mode: run on flat ground, and up to a wall top
	var A := g + Vector3i(0, 1, 0)
	var rc1 := ed.ramp_cells(A, {"type": "cell", "place": A + Vector3i(3, 0, 1)})
	check("flat ramp: 4 steps east, 2 wide, solid below", rc1.size() == 20 and rc1.get(A) == "ramp_e" \
		and rc1.get(A + Vector3i(3, 3, 1)) == "ramp_e" and rc1.get(A + Vector3i(3, 0, 0)) == "block", rc1.size())
	var rc2 := ed.ramp_cells(A, {"type": "cell", "place": A + Vector3i(5, 3, 0)})
	check("ramp up to a wall top ends at it", rc2.size() == 6 and rc2.get(A + Vector3i(4, 2, 0)) == "ramp_e" \
		and rc2.get(A + Vector3i(2, 0, 0)) == "ramp_e" and rc2.get(A + Vector3i(4, 0, 0)) == "block", rc2.keys())
	ed.set_mode("ramp")
	ed.set_slot_item(ed.slot, EditorItems.by_id("block:stone"))
	var u0: int = ed._undo.size()
	ed.region_click("place", {"type": "cell", "cell": g, "place": A, "point": Vector3.ZERO, "normal": Vector3.UP})
	ed.region_click("place", {"type": "cell", "cell": g, "place": A + Vector3i(3, 0, 1), "point": Vector3.ZERO, "normal": Vector3.UP})
	check("ramp built, one undo step", d.shape_of(d.get_cell(A.x + 2, A.y + 2, A.z)) == "ramp_e" and ed._undo.size() == u0 + 1)
	ed.undo()
	check("undo removes the ramp", not d.is_solid(A.x + 2, A.y + 2, A.z))
	ed.set_mode("single")
	# --- build past the edge: the level grows, the block lands where it was aimed
	var sx0 := d.sx
	var edge := d.cell_min(d.sx - 1, 0, 0)
	var hit := {"type": "cell", "cell": Vector3i(d.sx - 1, ground.y, 3), "place": Vector3i(d.sx, ground.y, 3),
		"point": edge, "normal": Vector3.RIGHT}
	var want := d.cell_min(d.sx, ground.y, 3)
	ed.place(EditorItems.by_id("block:stone"), hit)
	var c2 := d.cell_at(want + Vector3(0.5, 0.1, 0.5))
	check("level grew east", d.sx > sx0 and d.surface_of(d.get_cell(c2.x, c2.y, c2.z)) == "stone", [sx0, d.sx])
	ed.undo()
	check("undo shrinks it again", d.sx == sx0, d.sx)
	ed.redo()
	# --- save + load
	var out_path := OS.get_user_data_dir() + "/creative_test.level"
	d.save_file(out_path)
	var back := LevelData.load_file(out_path)
	check("saved and loaded", back != null and back.sx == d.sx and back.cells == d.cells and back.objects.size() == d.objects.size())
	DirAccess.remove_absolute(out_path)
	# --- inventory: every surface is a block and a ramp, every model is there
	var all := EditorItems.all()
	var surf := Tiles.surface_names().size() - 1   # without the pad
	check("inventory", all.filter(func(i: Dictionary) -> bool: return i.kind == "ramp").size() == surf \
		and all.filter(func(i: Dictionary) -> bool: return i.kind == "model").size() == BBModel.list().size(), all.size())
	var outdir := Game._arg_value("--out")
	if outdir != "":
		ed._process(0.0)
		ed.camera.position = Vector3(-6, 8, 14)
		ed.yaw = deg_to_rad(-20)
		ed.pitch = deg_to_rad(-25)
		ed._apply_look()
		ed.slot = 0
		await settle()
		for k in 30:
			await get_tree().process_frame
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png(outdir + "/editor_build.png")
		ed.ui.toggle_inventory()
		for k in 150:
			await get_tree().process_frame
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png(outdir + "/editor_inventory.png")
		ed.ui.toggle_inventory()
	ed.dirty = false
	print("[creative] %s" % ("all ok" if fails == 0 else "%d failed" % fails))
	get_tree().quit(1 if fails > 0 else 0)
