class_name NavGraph
extends RefCounted
## Bot navigation graph: standing points + links that a fighter has actually made in a test run
## (see NavBaker). Loaded from `levels/<name>.nav` (docs/level_format.md).

var points: PackedVector3Array = []
var ids: PackedInt32Array = []
var links: Array = []       # per node index: Array of [to_index, kind, time]
var _index_of := {}         # file id -> index


static func nav_path_for(level_path: String) -> String:
	return level_path.get_basename() + ".nav"


static func load_for_level(level_path: String) -> NavGraph:
	var path := nav_path_for(level_path)
	if not FileAccess.file_exists(path):
		return null
	var g := NavGraph.new()
	for line in FileAccess.get_file_as_string(path).split("\n"):
		var t := LevelData.tokenize(line)
		if t.size() >= 5 and t[0] == "node":
			g.add_node(int(t[1]), Vector3(float(t[2]), float(t[3]), float(t[4])))
		elif t.size() >= 4 and t[0] == "link":
			g.add_link(int(t[1]), int(t[2]), t[3], float(t[4]) if t.size() > 4 else 1.0)
	return g if g.points.size() > 0 else null


func add_node(id: int, p: Vector3) -> void:
	_index_of[id] = points.size()
	points.append(p)
	ids.append(id)
	links.append([])


func add_link(from_id: int, to_id: int, kind: String, time: float) -> void:
	if not _index_of.has(from_id) or not _index_of.has(to_id):
		return
	links[_index_of[from_id]].append([_index_of[to_id], kind, time])


func save(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_line("paper_nav 1")
	for i in points.size():
		var p := points[i]
		f.store_line("node %d %s %s %s" % [ids[i], _n(p.x), _n(p.y), _n(p.z)])
	for i in points.size():
		for l in links[i]:
			f.store_line("link %d %d %s %s" % [ids[i], ids[l[0]], l[1], _n(l[2])])


static func _n(v: float) -> String:
	var t := ("%.2f" % v).rstrip("0").rstrip(".")
	return "0" if t == "-0" or t == "" else t


func link_count() -> int:
	var n := 0
	for l in links:
		n += l.size()
	return n


## Closest node to a position, preferring nodes at about the same height (feet position).
func nearest(pos: Vector3, max_dist := 12.0) -> int:
	var best := -1
	var best_d := max_dist
	for i in points.size():
		var d := points[i] - pos
		var score := Vector2(d.x, d.z).length() + absf(d.y) * 3.0
		if score < best_d:
			best_d = score
			best = i
	return best


## A* over link times. Returns node indices from start to goal (both included), or [] if unreachable.
func find_path(start: int, goal: int) -> PackedInt32Array:
	if start < 0 or goal < 0:
		return PackedInt32Array()
	if start == goal:
		return PackedInt32Array([start])
	var n := points.size()
	var g := PackedFloat32Array()
	g.resize(n)
	g.fill(INF)
	var came := PackedInt32Array()
	came.resize(n)
	came.fill(-1)
	var closed := PackedByteArray()
	closed.resize(n)
	g[start] = 0.0
	var heap: Array = [[_h(start, goal), start]]   # binary min-heap of [f, node]
	while not heap.is_empty():
		var cur: int = _pop(heap)[1]
		if closed[cur]:
			continue
		if cur == goal:
			var path := PackedInt32Array([cur])
			while came[cur] >= 0:
				cur = came[cur]
				path.append(cur)
			path.reverse()
			return path
		closed[cur] = 1
		for l in links[cur]:
			var nb: int = l[0]
			if closed[nb]:
				continue
			var cost: float = g[cur] + maxf(0.05, l[2]) + (0.4 if l[1] == "duck" else 0.0)
			if cost < g[nb]:
				g[nb] = cost
				came[nb] = cur
				_push(heap, [cost + _h(nb, goal), nb])
	return PackedInt32Array()


static func _push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var parent := (i - 1) >> 1
		if heap[parent][0] <= heap[i][0]:
			break
		var t: Array = heap[parent]
		heap[parent] = heap[i]
		heap[i] = t
		i = parent


static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i := 0
	var n := heap.size()
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < n and heap[l][0] < heap[m][0]:
			m = l
		if r < n and heap[r][0] < heap[m][0]:
			m = r
		if m == i:
			break
		var t: Array = heap[m]
		heap[m] = heap[i]
		heap[i] = t
		i = m
	return top


func _h(a: int, b: int) -> float:
	return points[a].distance_to(points[b]) / 12.0   # optimistic: faster than running


func link_kind(from: int, to: int) -> String:
	for l in links[from]:
		if l[0] == to:
			return l[1]
	return "walk"


## A jump pad's node (its links out are "pad" launches): stepping onto it already counts as arriving.
func is_pad(i: int) -> bool:
	for l in links[i]:
		if l[1] == "pad":
			return true
	return false
