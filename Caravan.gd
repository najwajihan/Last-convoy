class_name Caravan
extends AnimatableBody2D

signal arrived
signal destroyed

@export var speed := 40.0
@export var destination_x := 6000.0
@export var max_oil := 100.0
@export var max_hp := 200.0
@export var drain_rate := 4.0
@export var fill_rate := 30.0
@export var min_light_radius := 70.0
@export var max_light_radius := 280.0
@export var slow_multiplier := 0.5      # 0.5 = kecepatan jadi separuh saat melambat
@export var slow_duration := 1.5        # lama melambat sejak serangan terakhir (detik)

var oil := 100.0
var hp := 200.0
var has_arrived := false
var slow_time_left := 0.0
var charge_time_left := 0.0   # >0 = Saint sedang charge (Spasi ditahan)

@onready var body: AnimatedSprite2D = $Body
@onready var saint: AnimatedSprite2D = $saint_idle   # satu node, isinya animasi saint_idle & saint_charge
@onready var collision_shape: CollisionShape2D = $CollisionShape2D

func _ready():
	oil = max_oil
	hp = max_hp
	add_to_group("caravan")
	_play_walk()
	saint.play(&"saint_idle")

# Gerak karavan HARUS di _physics_process (bukan _process). Karavan adalah AnimatableBody2D
# yang disinkronkan ke fisika; kalau digerakkan di _process, pengawal dan musuh yang
# mengikutinya terlihat bergetar karena frame gambar dan frame fisika tidak selaras.
func _physics_process(delta):
	slow_time_left = maxf(slow_time_left - delta, 0.0)
	var is_slowed := slow_time_left > 0.0

	if not has_arrived and hp > 0.0:
		var speed_factor := slow_multiplier if is_slowed else 1.0
		position.x = move_toward(position.x, destination_x, speed * speed_factor * delta)
		body.speed_scale = speed_factor     # animasi roda ikut melambat
		saint.speed_scale = speed_factor
		oil = maxf(oil - drain_rate * delta, 0.0)
		if is_equal_approx(position.x, destination_x):
			has_arrived = true
			arrived.emit()
	else:
		body.pause()            # karavan berhenti, animasi ikut berhenti
		saint.pause()

# Tampilan saja (warna, animasi Saint, lingkaran cahaya)
func _process(delta):
	var is_slowed := slow_time_left > 0.0
	# Karavan memerah sedikit selama melambat, sebagai tanda bagi pemain
	body.modulate = Color(0.876, 0.959, 1.0, 1.0) if is_slowed else Color(1, 1, 1)
	saint.modulate = body.modulate

	# Ganti animasi Saint: charge saat minyak sedang diisi, selain itu idle
	charge_time_left = maxf(charge_time_left - delta, 0.0)
	var want := &"saint_charge" if charge_time_left > 0.0 else &"saint_idle"
	if saint.animation != want:
		saint.play(want)
	queue_redraw()

# Memutar animasi jalan karavan (walk_side, atau walk kalau namamu polos)
func _play_walk():
	var frames := body.sprite_frames
	if frames == null:
		return
	for anim in [&"walk_side", &"walk"]:
		if frames.has_animation(anim) and frames.get_frame_count(anim) > 0:
			frames.set_animation_loop(anim, true)
			body.play(anim)
			return

func add_oil(delta):
	charge_time_left = 0.15   # dipanggil tiap frame saat Spasi ditahan
	oil = minf(oil + fill_rate * delta, max_oil)

func take_damage(amount: float):
	if hp <= 0.0 or has_arrived:
		return
	hp = maxf(hp - amount, 0.0)
	slow_time_left = slow_duration     # baris baru: mulai (atau perpanjang) efek melambat
	if hp <= 0.0:
		destroyed.emit()

func get_light_radius() -> float:
	return lerpf(min_light_radius, max_light_radius, oil / max_oil)

func _draw():
	var radius := get_light_radius()
	draw_circle(Vector2.ZERO, radius, Color(0.875, 0.961, 1.0, 0.337))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, Color(0.876, 0.959, 1.0, 1.0), 2.0)
	
# Semua bentuk tabrakan karavan (badan, kuda, dst.) sebagai daftar kotak dunia.
# Membaca SEMUA CollisionShape2D / CollisionPolygon2D anak karavan, jadi kalau kuda
# punya collision sendiri, pengawal dan musuh ikut memperhitungkannya.
func get_body_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for child in get_children():
		if child is CollisionShape2D:
			var cs := child as CollisionShape2D
			if cs.shape != null and not cs.disabled:
				rects.append(cs.global_transform * cs.shape.get_rect())
		elif child is CollisionPolygon2D:
			var cp := child as CollisionPolygon2D
			if cp.polygon.size() > 0 and not cp.disabled:
				var pts := cp.global_transform * cp.polygon
				var r := Rect2(pts[0], Vector2.ZERO)
				for p in pts:
					r = r.expand(p)
				rects.append(r)
	return rects

# Kotak pembatas gabungan semua collision, dalam koordinat dunia
func get_body_rect() -> Rect2:
	var rects := get_body_rects()
	if rects.is_empty():
		return Rect2(global_position, Vector2.ZERO)
	var merged := rects[0]
	for i in range(1, rects.size()):
		merged = merged.merge(rects[i])
	return merged

# Setengah panjang diagonal kotak: dipakai pengawal untuk jarak berkeliling
func get_body_radius() -> float:
	return get_body_rect().size.length() / 2.0

# Jarak sebuah titik ke TEPI karavan terdekat (0 kalau titik di dalam salah satu kotak)
func edge_distance(point: Vector2) -> float:
	var best := INF
	for rect in get_body_rects():
		var dx := maxf(maxf(rect.position.x - point.x, point.x - rect.end.x), 0.0)
		var dy := maxf(maxf(rect.position.y - point.y, point.y - rect.end.y), 0.0)
		best = minf(best, Vector2(dx, dy).length())
	return best

# Titik terdekat di tepi karavan (dilebarkan "margin"). Dipakai musuh untuk mendekat.
# Garis lurus ke titik ini tidak pernah menembus kotak mana pun.
func closest_edge_point(point: Vector2, margin: float) -> Vector2:
	var best := point
	var best_d := INF
	for rect in get_body_rects():
		var g := rect.grow(margin)
		var q := Vector2(clampf(point.x, g.position.x, g.end.x), clampf(point.y, g.position.y, g.end.y))
		var d := point.distance_to(q)
		if d < best_d:
			best_d = d
			best = q
	return best
