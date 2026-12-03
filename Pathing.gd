class_name Pathing
extends RefCounted

# Bantu unit (guard / musuh) memutari kotak karavan secara natural.
# Dipakai oleh Guard.gd dan Enemy.gd. Tidak perlu dipasang ke node mana pun.
#
# Cara kerja singkat:
#   - Kalau garis lurus ke tujuan tidak menembus kotak karavan -> jalan lurus.
#   - Kalau menembus -> menuju salah satu SUDUT kotak (yang terdekat dan terlihat),
#     lalu sudut berikutnya, sampai jalur ke tujuan bebas.
#   - Kalau unit terlanjur berada DI DALAM kotak -> keluar lewat sisi terdekat dulu.
# Sudut yang dipilih diingat di "state" supaya unit tidak bolak-balik.

static func corners(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])

# Apakah ruas a-b menembus bagian DALAM kotak? (menyusuri tepi tidak dihitung)
static func segment_hits_rect(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	var inner := rect.grow(-1.0)
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return false
	if inner.has_point(a) or inner.has_point(b):
		return true
	var c := corners(inner)
	for i in 4:
		if Geometry2D.segment_intersects_segment(a, b, c[i], c[(i + 1) % 4]) != null:
			return true
	return false

# Titik tepat di luar sisi kotak yang paling dekat dengan p
static func exit_point(p: Vector2, rect: Rect2) -> Vector2:
	var to_left := p.x - rect.position.x
	var to_right := rect.end.x - p.x
	var to_top := p.y - rect.position.y
	var to_bottom := rect.end.y - p.y
	var m := minf(minf(to_left, to_right), minf(to_top, to_bottom))
	if m == to_left:
		return Vector2(rect.position.x - 3.0, p.y)
	if m == to_right:
		return Vector2(rect.end.x + 3.0, p.y)
	if m == to_top:
		return Vector2(p.x, rect.position.y - 3.0)
	return Vector2(p.x, rect.end.y + 3.0)

# Kalau titik berada di dalam kotak, geser ke luar. Kalau tidak, biarkan.
static func keep_outside(p: Vector2, rect: Rect2) -> Vector2:
	return exit_point(p, rect) if rect.has_point(p) else p

# Titik berikutnya yang harus dituju agar sampai ke goal tanpa menabrak kotak.
# state: Dictionary milik unit, cukup dibuat sekali: {"corner": -1}
static func waypoint(from: Vector2, goal: Vector2, rect: Rect2, state: Dictionary) -> Vector2:
	goal = keep_outside(goal, rect)

	# Terlanjur di dalam kotak: keluar dulu lewat sisi terdekat
	if rect.has_point(from):
		state["corner"] = -1
		return exit_point(from, rect)

	# Jalur lurus bebas
	if not segment_hits_rect(from, goal, rect):
		state["corner"] = -1
		return goal

	# Jalur terhalang: pilih sudut yang terlihat dan paling hemat jarak
	var cs := corners(rect)
	var last: int = state.get("corner", -1)
	var best := -1
	var best_cost := INF
	for i in 4:
		var c := cs[i]
		if from.distance_to(c) < 6.0:
			continue                      # sudut ini baru saja dicapai
		if segment_hits_rect(from, c, rect):
			continue                      # sudut tidak terlihat dari sini
		var cost := from.distance_to(c) + c.distance_to(goal)
		if i == last:
			cost -= 60.0                  # cenderung bertahan di pilihan sebelumnya
		if cost < best_cost:
			best_cost = cost
			best = i
	if best == -1:
		return goal
	state["corner"] = best
	return cs[best]


# ================== Versi banyak kotak ==================
#
# Karavan punya beberapa kotak tabrakan (badan, kuda, dst.). Dengan satu kotak gabungan,
# celah di antara kotak-kotak itu dianggap padat dan pengawal tidak bisa lewat / mendekati
# musuh yang berdiri di sana. Fungsi di bawah memperlakukan tiap kotak sendiri-sendiri.

static func inside_any(p: Vector2, rects: Array[Rect2]) -> bool:
	for r in rects:
		if r.has_point(p):
			return true
	return false

static func segment_hits_any(a: Vector2, b: Vector2, rects: Array[Rect2]) -> bool:
	for r in rects:
		if segment_hits_rect(a, b, r):
			return true
	return false

# Titik bebas (di luar SEMUA kotak) yang paling dekat dengan p. Kalau p sudah bebas, p sendiri.
static func nearest_free_point(p: Vector2, rects: Array[Rect2]) -> Vector2:
	if not inside_any(p, rects):
		return p
	var best := p
	var best_d := INF
	for r in rects:
		if not r.has_point(p):
			continue
		for q: Vector2 in [Vector2(r.position.x - 3.0, p.y), Vector2(r.end.x + 3.0, p.y),
				Vector2(p.x, r.position.y - 3.0), Vector2(p.x, r.end.y + 3.0)]:
			if inside_any(q, rects):
				continue
			var d := p.distance_to(q)
			if d < best_d:
				best_d = d
				best = q
	if best_d == INF:
		return exit_point(p, rects[0])
	return best

# Seperti waypoint(), tapi untuk banyak kotak. Mencari jalur TERPENDEK lewat sudut-sudut kotak
# (graf keterlihatan + Dijkstra), jadi tidak bolak-balik di antara dua sudut dan bisa memutar
# jauh kalau tujuannya ada di sisi seberang karavan.
# state: {"corner": -1} (diisi posisi sudut yang sedang dituju, hanya untuk info)
static func waypoint_multi(from: Vector2, goal: Vector2, rects: Array[Rect2], state: Dictionary) -> Vector2:
	goal = nearest_free_point(goal, rects)
	if inside_any(from, rects):
		state["corner"] = -1
		return nearest_free_point(from, rects)
	if not segment_hits_any(from, goal, rects):
		state["corner"] = -1
		return goal

	# Simpul: 0 = posisi sekarang, 1 = tujuan, sisanya sudut kotak yang tidak tertutup kotak lain
	var nodes: Array[Vector2] = [from, goal]
	for r in rects:
		for c: Vector2 in corners(r):
			var covered := false
			for other in rects:
				if other.grow(-1.0).has_point(c):
					covered = true
					break
			if not covered:
				nodes.append(c)

	var n := nodes.size()
	var dist: Array[float] = []
	var prev: Array[int] = []
	var done: Array[bool] = []
	for i in n:
		dist.append(INF)
		prev.append(-1)
		done.append(false)
	dist[0] = 0.0
	for _step in n:
		var u := -1
		var best := INF
		for i in n:
			if not done[i] and dist[i] < best:
				best = dist[i]
				u = i
		if u == -1 or u == 1:
			break
		done[u] = true
		for v in n:
			if done[v]:
				continue
			var nd := dist[u] + nodes[u].distance_to(nodes[v])
			if nd >= dist[v]:
				continue
			if segment_hits_any(nodes[u], nodes[v], rects):
				continue
			dist[v] = nd
			prev[v] = u

	if prev[1] == -1:
		return goal                      # tidak ada jalur (terkurung): coba lurus saja

	var path: Array[int] = []
	var cur := 1
	while cur != -1:
		path.push_front(cur)
		cur = prev[cur]
	for k in range(1, path.size()):
		var point := nodes[path[k]]
		if k == path.size() - 1 or from.distance_to(point) > 4.0:
			state["corner"] = point
			return point
	return goal
