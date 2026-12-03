class_name Enemy
extends CharacterBody2D

signal died(world_position: Vector2, coin_value: int)

enum Focus { CARAVAN, GUARD, RANDOM }

@export var focus: Focus = Focus.CARAVAN
@export var max_hp := 30.0
@export var move_speed := 60.0
@export var attack_damage := 6.0
@export var attack_range := 30.0            # jarak serang ke pengawal (pusat ke pusat)
@export var caravan_reach := 30.0           # jarak serang ke karavan, diukur dari TEPI karavan
@export var attack_cooldown := 1.0
@export var guard_seek_range := 600.0       # Focus GUARD: sejauh ini mencari pengawal
@export var self_defense_range := 45.0      # Focus CARAVAN: pengawal dilawan hanya kalau sedekat ini
@export var retarget_time := 4.0            # Focus RANDOM: ganti target tiap sekian detik
@export var random_nearest_count := 3       # Focus RANDOM: acak di antara sekian target TERDEKAT
@export var ignore_taunt := false
@export var despawn_distance := 1100.0
@export var crowd_radius := 18.0
@export var crowd_push := 60.0
@export var coin_value := 5
@export var hp_bar_width := 24.0
@export var accel := 1000.0             # percepatan: makin besar makin tajam belokannya (kecil = halus)

@export_group("Menguat saat cahaya mengecil")
@export var dark_speed_bonus := 0.4
@export var dark_damage_bonus := 0.6
@export var dark_hp_bonus := 0.5
@export var tint_when_strong := true

var hp := 0.0
var time_since_attack := 0.0
var caravan: Caravan = null
var random_target: Node2D = null
var retarget_left := 0.0
var darkness := 0.0
var route_state := {"corner": -1}   # ingatan sudut karavan yang sedang dituju (lihat Pathing.gd)
var engaged := false                 # sedang dalam jarak serang (dipakai sebagai histeresis)
var avoid_margin := 20.0             # jarak aman dari kotak karavan, dihitung dari ukuran collision

@onready var hp_fill: ColorRect = $HpFill
@onready var body: AnimatedSprite2D = $Body

func _ready():
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	add_to_group("enemies")
	var shape := ($CollisionShape2D as CollisionShape2D).shape
	if shape != null:
		var r := shape.get_rect()
		avoid_margin = maxf(r.size.x, r.size.y) * 0.5 * absf(scale.x) + 4.0
	_setup_animation()
	caravan = get_tree().get_first_node_in_group("caravan") as Caravan
	darkness = _get_darkness()
	max_hp *= 1.0 + dark_hp_bonus * darkness
	hp = max_hp
	_update_hp_bar()

func _physics_process(delta):
	if dying:
		return
	time_since_attack += delta
	if caravan == null:
		return

	if global_position.distance_to(caravan.global_position) > despawn_distance:
		queue_free()
		return

	darkness = _get_darkness()
	if tint_when_strong:
		body.modulate = Color(1.0, 1.0 - 0.5 * darkness, 1.0 - 0.5 * darkness)

	var target: Node2D = null
	if not ignore_taunt:
		target = _find_taunter()
	if target == null:
		match focus:
			Focus.CARAVAN:
				target = _target_caravan_focus()
			Focus.GUARD:
				target = _target_guard_focus()
			Focus.RANDOM:
				target = _target_random_focus(delta)
	_chase_or_attack(target)

func _get_darkness() -> float:
	if caravan == null:
		return 0.0
	var t := inverse_lerp(caravan.min_light_radius, caravan.max_light_radius, caravan.get_light_radius())
	return 1.0 - clampf(t, 0.0, 1.0)

# ---------- Memilih target ----------

func _target_caravan_focus() -> Node2D:
	var near_caravan := caravan.edge_distance(global_position) <= caravan_reach
	if not near_caravan:
		var blocker := _nearest_guard(self_defense_range)
		if blocker != null:
			return blocker
	return caravan

func _target_guard_focus() -> Node2D:
	var guard := _nearest_guard(guard_seek_range)
	if guard != null:
		return guard
	return caravan

func _target_random_focus(delta: float) -> Node2D:
	retarget_left -= delta
	var invalid := not is_instance_valid(random_target) or random_target.is_queued_for_deletion()
	# pengawal yang sedang sekarat sudah keluar dari grup guards: jangan lagi dijadikan target
	if not invalid and random_target != caravan and not random_target.is_in_group("guards"):
		invalid = true
	if invalid or retarget_left <= 0.0:
		random_target = _pick_random_target()
		retarget_left = retarget_time
	return random_target

func _pick_random_target() -> Node2D:
	var candidates: Array[Node2D] = [caravan]
	for node in get_tree().get_nodes_in_group("guards"):
		var guard := node as Node2D
		if guard != null and not guard.is_queued_for_deletion():
			candidates.append(guard)
	candidates.sort_custom(func(a, b): return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	var pool_size := mini(maxi(random_nearest_count, 1), candidates.size())
	return candidates[randi() % pool_size]

func _find_taunter() -> Node2D:
	var best: Node2D = null
	var best_distance := INF
	for node in get_tree().get_nodes_in_group("taunters"):
		var guard := node as Guard
		if guard == null or guard.is_queued_for_deletion():
			continue
		var distance := global_position.distance_to(guard.global_position)
		if distance <= guard.taunt_radius and distance < best_distance:
			best_distance = distance
			best = guard
	return best

func _nearest_guard(max_distance: float) -> Node2D:
	var best: Node2D = null
	var best_distance := max_distance
	for node in get_tree().get_nodes_in_group("guards"):
		var guard := node as Node2D
		if guard == null or guard.is_queued_for_deletion():
			continue
		var distance := global_position.distance_to(guard.global_position)
		if distance < best_distance:
			best_distance = distance
			best = guard
	return best

# ---------- Gerak dan serangan ----------

func _chase_or_attack(target: Node2D):
	var delta := get_physics_process_delta_time()
	# Histeresis: begitu sudah dalam jarak serang, baru "lepas" kalau jaraknya bertambah 8 piksel.
	# Tanpa ini unit berkedip antara jalan dan serang di batas jarak.
	var slack := 8.0 if engaged else 0.0
	var in_reach := false
	if target == caravan:
		in_reach = caravan.edge_distance(global_position) <= _caravan_reach() + slack
	else:
		in_reach = global_position.distance_to(target.global_position) <= attack_range + slack
	engaged = in_reach

	if not in_reach:
		var speed := move_speed * (1.0 + dark_speed_bonus * darkness)
		var waypoint := _next_point(target)
		var to_point := waypoint - global_position
		var desired := to_point.normalized() * minf(speed, to_point.length() / delta)
		# Kecepatan naik/turun bertahap supaya tidak bergetar
		velocity = velocity.move_toward(desired + _separation(), accel * delta)
		move_and_slide()
		_face(desired)
		_play_anim(&"walk")
	else:
		velocity = velocity.move_toward(Vector2.ZERO, accel * delta)
		_face(target.global_position - global_position)
		move_and_slide()      # tetap dipanggil agar terdorong keluar kalau ditindih karavan
		_play_idle()
		if time_since_attack >= attack_cooldown:
			time_since_attack = 0.0
			_play_anim(&"attack")
			if target.has_method("take_damage"):
				target.take_damage(attack_damage * (1.0 + dark_damage_bonus * darkness))

# Jangkauan serang ke karavan, minimal selebar tubuh sendiri. Musuh bertubuh besar tidak bisa
# mendekat lebih dari setengah ukuran collision-nya, jadi tanpa ini ia tidak pernah "sampai".
func _caravan_reach() -> float:
	return maxf(caravan_reach, avoid_margin + 2.0)

# Titik yang dituju sekarang.
# - Target karavan: titik terdekat di tepi karavan (jalur lurus tidak pernah menembus karavan).
# - Target pengawal: kalau terhalang karavan, memutar lewat sudutnya (Pathing.gd).
func _next_point(target: Node2D) -> Vector2:
	if target == caravan:
		return caravan.closest_edge_point(global_position, maxf(_caravan_reach() - 6.0, 0.0))
	var avoid := caravan.get_body_rect().grow(avoid_margin)
	return Pathing.waypoint(global_position, target.global_position, avoid, route_state)

# Dorongan kecil menjauhi musuh lain yang terlalu dekat
func _separation() -> Vector2:
	var push := Vector2.ZERO
	for node in get_tree().get_nodes_in_group("enemies"):
		var other := node as Node2D
		if other == null or other == self or other.is_queued_for_deletion():
			continue
		var offset := global_position - other.global_position
		var dist := offset.length()
		if dist < crowd_radius:
			var away := offset.normalized() if dist > 0.01 else Vector2.RIGHT.rotated(randf() * TAU)
			push += away * crowd_push
	return push

func take_damage(amount: float):
	if is_queued_for_deletion() or dying:
		return
	hp -= amount
	_update_hp_bar()
	if hp <= 0.0:
		died.emit(global_position, coin_value)
		_die()

func _update_hp_bar():
	hp_fill.size.x = hp_bar_width * clampf(hp / max_hp, 0.0, 1.0)

# ---------- Animasi (hanya sisi: walk_side, attack_side, death_side) ----------

var dying := false
var art_faces_left := false   # ubah jadi true kalau gambar sampingmu menghadap KIRI

# Aset sementara hanya punya animasi samping, jadi hanya arah kiri/kanan yang dibedakan.
# Kalau gerak hampir tegak lurus (atas/bawah), arah hadap terakhir dipertahankan.
func _face(direction: Vector2):
	if direction.length() < 1.0 or absf(direction.x) < absf(direction.y) * 0.3:
		return
	body.flip_h = (direction.x < 0.0) != art_faces_left

# Mencari nama animasi: walk_side kalau ada dan sudah berisi frame, kalau tidak walk polos, kalau tidak ada kosong.
func _anim_name(base: StringName) -> StringName:
	var frames := body.sprite_frames
	if frames == null:
		return &""
	var with_side := StringName(str(base) + "_side")
	if frames.has_animation(with_side) and frames.get_frame_count(with_side) > 0:
		return with_side
	if frames.has_animation(base) and frames.get_frame_count(base) > 0:
		return base
	return &""

# Pengaman: walk berulang, attack dan death sekali putar (death yang berulang
# membuat karakter tidak pernah hilang), jadi pengaturan Loop di editor tidak jadi masalah.
func _setup_animation():
	if body.sprite_frames == null:
		return
	for base in [&"walk", &"attack", &"death"]:
		var anim := _anim_name(base)
		if anim != &"":
			body.sprite_frames.set_animation_loop(anim, base == &"walk")

func _is_attacking() -> bool:
	return str(body.animation).begins_with("attack") and body.is_playing()

# Memutar animasi (base = walk atau attack). Animasi serang dibiarkan selesai dulu.
func _play_anim(base: StringName):
	if dying:
		return
	var anim := _anim_name(base)
	if anim == &"":
		return
	if _is_attacking() and base != &"attack":
		return
	if body.animation != anim or not body.is_playing():
		body.play(anim)

# Saat diam: berhenti di frame pertama animasi jalan (tidak perlu animasi idle)
func _play_idle():
	if dying or _is_attacking():
		return
	var anim := _anim_name(&"walk")
	if anim == &"":
		return
	body.animation = anim
	body.stop()
	body.frame = 0

func _die():
	dying = true
	remove_from_group("enemies")
	$CollisionShape2D.set_deferred("disabled", true)
	$HpBack.hide()
	$HpFill.hide()
	var death_anim := _anim_name(&"death")
	if death_anim != &"":
		body.play(death_anim)
		await body.animation_finished
	queue_free()
