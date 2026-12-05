class_name Pathfinder
extends RefCounted

## Deterministic 8-direction A* on a blocked grid.
## walk[i] == 0 is open. Costs are 10 cardinal / 14 diagonal. Ties break on f, then g, then x, then y.

const DX := [1, -1, 0, 0, 1, 1, -1, -1]
const DY := [0, 0, 1, -1, 1, -1, 1, -1]
const DC := [10, 10, 10, 10, 14, 14, 14, 14]
const G_BIAS := 200000
const INF := 2147483647

var _gscore: PackedInt32Array = PackedInt32Array()
var _parent: PackedInt32Array = PackedInt32Array()
var _cap: int = 0


func find(walk: PackedByteArray, width: int, height: int, start: Vector2i, goal: Vector2i) -> Array:
	if start == goal:
		return []
	if not _inside(start, width, height) or not _inside(goal, width, height):
		return []
	if walk[goal.y * width + goal.x] != 0:
		return []
	var n = width * height
	_ensure(n)
	var heap: Array = []
	var start_i = start.y * width + start.x
	var goal_i = goal.y * width + goal.x
	_gscore[start_i] = 0
	_push(heap, _pack(MathU.octile(start.x, start.y, goal.x, goal.y), 0, start.x, start.y))
	var guard = 0
	var limit = n * 8
	while heap.size() > 0 and guard < limit:
		guard += 1
		var packed: int = _pop(heap)
		var y = packed & 511
		var x = (packed >> 9) & 511
		var ginv = (packed >> 18) & 262143
		var g = G_BIAS - ginv
		var i = y * width + x
		if g != _gscore[i]:
			continue
		if i == goal_i:
			return _rebuild(width, start_i, goal_i)
		for d in 8:
			var nx: int = x + DX[d]
			var ny: int = y + DY[d]
			if nx < 0 or ny < 0 or nx >= width or ny >= height:
				continue
			if walk[ny * width + nx] != 0:
				continue
			if DX[d] != 0 and DY[d] != 0:
				if walk[y * width + nx] != 0 or walk[ny * width + x] != 0:
					continue
			var ng: int = g + DC[d]
			var ni: int = ny * width + nx
			if ng >= _gscore[ni]:
				continue
			_gscore[ni] = ng
			_parent[ni] = i
			var hf: int = ng + MathU.octile(nx, ny, goal.x, goal.y)
			_push(heap, _pack(hf, ng, nx, ny))
	return []


func _rebuild(width: int, start_i: int, goal_i: int) -> Array:
	var out: Array = []
	var i = goal_i
	var guard = 0
	while i != start_i and i != -1 and guard < _cap:
		out.append(Vector2i(i % width, i / width))
		i = _parent[i]
		guard += 1
	if i != start_i:
		return []
	out.reverse()
	return out


func _ensure(n: int) -> void:
	if _cap != n:
		_gscore.resize(n)
		_parent.resize(n)
		_cap = n
	_gscore.fill(INF)
	_parent.fill(-1)


func _pack(f: int, g: int, x: int, y: int) -> int:
	var ginv = G_BIAS - g
	if ginv < 0:
		ginv = 0
	return (f << 36) | (ginv << 18) | (x << 9) | y


func _push(heap: Array, value: int) -> void:
	heap.append(value)
	var i = heap.size() - 1
	while i > 0:
		var p = (i - 1) >> 1
		if int(heap[i]) >= int(heap[p]):
			break
		var tmp = heap[p]
		heap[p] = heap[i]
		heap[i] = tmp
		i = p


func _pop(heap: Array) -> int:
	var n: int = heap.size()
	var top: int = int(heap[0])
	if n == 1:
		heap.remove_at(0)
		return top
	heap[0] = heap[n - 1]
	heap.resize(n - 1)
	var i = 0
	while true:
		var l = i * 2 + 1
		var r = l + 1
		var smallest = i
		var hs = heap.size()
		if l < hs and int(heap[l]) < int(heap[smallest]):
			smallest = l
		if r < hs and int(heap[r]) < int(heap[smallest]):
			smallest = r
		if smallest == i:
			break
		var tmp = heap[i]
		heap[i] = heap[smallest]
		heap[smallest] = tmp
		i = smallest
	return top


func _inside(p: Vector2i, width: int, height: int) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height
