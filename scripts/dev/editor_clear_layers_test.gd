extends Node
## Dev: clearing several layers at once in the editor (Shift / Ctrl + click in the layer list, then Clear),
## one undo step brings them all back.
## godot --path . -- --edit levels/castle.level --mute --dev-script res://scripts/dev/editor_clear_layers_test.gd
func _ready() -> void:
	_run.call_deferred()

func _count(d: LevelData, y: int) -> int:
	var n := 0
	for z in d.sz:
		for x in d.sx:
			if d.get_cell(x, y, z) != LevelData.AIR:
				n += 1
	return n

func _run() -> void:
	await get_tree().process_frame
	var ed: LevelEditor = get_parent()
	var d := ed.data
	ed.set_layer(2)
	var rows: ItemList = ed._layers
	rows.select(d.sy - 1 - 3, false)   # as Ctrl + click on layers 3 and 4
	rows.select(d.sy - 1 - 4, false)
	print("[clear] selected %s, cells before: 1:%d 2:%d 3:%d 4:%d 5:%d" % [ed.selected_layers(),
		_count(d, 1), _count(d, 2), _count(d, 3), _count(d, 4), _count(d, 5)])
	ed.clear_layer()
	print("[clear] after Clear:        1:%d 2:%d 3:%d 4:%d 5:%d  (2-4 empty, 1 and 5 kept)" % [
		_count(d, 1), _count(d, 2), _count(d, 3), _count(d, 4), _count(d, 5)])
	print("[clear] selection kept: %s" % [ed.selected_layers()])
	ed.undo()
	d = ed.data
	print("[clear] after one undo:     1:%d 2:%d 3:%d 4:%d 5:%d" % [
		_count(d, 1), _count(d, 2), _count(d, 3), _count(d, 4), _count(d, 5)])
	ed.set_layer(6)   # a plain click: just that layer
	print("[clear] single selection again: %s" % [ed.selected_layers()])
	get_tree().quit()
