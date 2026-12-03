class_name Guard
extends CharacterBody2D

@export var max_hp := 40.0
@export var move_speed := 100.0
@export var attack_damage := 8.0
@export var attack_range := 30.0
@export var attack_cooldown := 0.8
@export var detect_range := 260.0
@export var engage_margin := 60.0
@export var wander_speed := 50.0
@export var wander_pause_max := 1.5      # (tidak dipakai lagi: pengawal tidak berhenti saat berkeliling, dibiarkan agar scene lama tetap valid)
@export var edge_margin := 25.0
@export var edge_trigger := 8.0
@export var edge_visit_chance := 0.4     # (tidak dipakai lagi, dibiarkan agar scene lama tetap valid)
@export var wander_min_run := 70.0       # jalan lurus minimal segini sebelum boleh berbelok (arah baru dipilih yang punya ruang segini)
@export var wander_turn_min := 1.5       # selang acak (detik) untuk belok pelan di tengah cahaya
@export var wander_turn_max := 3.5
@export var keep_out_radius := 90.0      # jarak minimal berkeliling dari pusat karavan (otomatis diperbesar kalau karavan besar)
@export var is_taunter := false
@export var taunt_radius := 350.0
@export var show_taunt_ring := true
@export var hp_bar_width := 24.0
@export var accel := 900.0              # percepatan: makin besar makin tajam belokannya (kecil = halus)
@export var protect_range := 160.0      # musuh sedekat ini dari TEPI karavan selalu dilawan, sekecil apa pun cahayanya
@export var lock_leash := 80.0          # musuh yang sudah dikunci tetap diburu sampai sejauh ini di luar batas deteksi

var hp := 0.0
var time_since_attack := 0.0
var caravan: Caravan = null
var last_caravan_pos := Vector2.ZERO
var wander_dir := Vector2.ZERO       # arah jalan berkeliling sekarang (vektor satuan)
var wander_turn_left := 0.0          # sisa waktu sebelum belok pelan berikutnya
var wander_stuck := 0.0              # berapa lama berkeliling tapi tidak bergeser
var returning := false               # cahaya mengecil / terdorong keluar: sedang kembali ke area cahaya
var route_state := {"corner": -1}   # ingatan sudut karavan yang sedang dituju (lihat Pathing.gd)
var locked_target: Node2D = null     # musuh yang sedang diburu (dikunci supaya tidak ganti-ganti)
var retarget_left := 0.0
var stuck_time := 0.0                # berapa lama ingin jalan tapi tidak bergeser
var ban_left := 0.0                  # sisa waktu larangan sudut karavan yang bikin macet
var engaged := false                 # sedang dalam jarak serang (dipakai sebagai histeresis)
var avoid_margin := 30.0             # jarak aman dari kotak karavan, dihitung dari ukuran collision

var dying := false          # true saat pengawal sedang mati
var facing := &"down"       # arah hadap sekarang: right, left, up, atau down

@onready var hp_fill: ColorRect = $HpFill
@onready var body: AnimatedSprite2D = $Body

func _ready():
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING   # tampak atas, tanpa gravitasi
	hp = max_hp
	add_to_group("guards")
	var shape := ($CollisionShape2D as CollisionShape2D).shape
	if shape != null:
		var r := shape.get_rect()
		avoid_margin = maxf(r.size.x, r.size.y) * 0.5 * absf(scale.x) + 4.0
	_setup_animation()
	if is_taunter:
		add_to_group("taunters")
		queue_redraw()
	caravan = get_tree().get_first_node_in_group("caravan") as Caravan
	if caravan != null:
		last_caravan_pos = caravan.global_position
	wander_dir = Vector2.RIGHT.rotated(randf() * TAU)
	_update_hp_bar()

func _draw():
	if is_taunter and show_taunt_ring:
		draw_arc(Vector2.ZERO, taunt_radius, 0.0, TAU, 64, Color(1.0, 0.6, 0.2, 0.25), 1.5)

func _physics_process(delta):
	if dying:
		return
	time_since_attack += delta
	if caravan == null:
		return
	var caravan_move := caravan.global_position - last_caravan_pos
	last_caravan_pos = caravan.global_position
	var target := _get_target(delta)
	if target != null:
		_fight(target)
	else:
		engaged = false
		_wander(delta, caravan_move)

# ---------- Gerak ----------

# Tiap kotak tabrakan karavan (badan, kuda, ...) dilebarkan sendiri-sendiri, bukan digabung,
# supaya celah di antaranya tetap bisa dilewati dan musuh di sana bisa didekati.
func _caravan_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for r in caravan.get_body_rects():
		out.append(r.grow(avoid_margin))
	return out

# Bergerak ke sebuah titik. Kalau jalurnya tertutup karavan, otomatis memutar lewat sudutnya.
# Kecepatan dinaikkan/diturunkan bertahap (accel) supaya tidak tersentak-sentak.
func _move_toward(point: Vector2, speed: float):
	var delta := get_physics_process_delta_time()
	var waypoint := Pathing.waypoint_multi(global_position, point, _caravan_rects(), route_state)
	var to_waypoint := waypoint - global_position
	var desired := to_waypoint.normalized() * minf(speed, to_waypoint.length() / delta)
	velocity = velocity.move_toward(desired, accel * delta)
	move_and_slide()

	# Anti-macet: kalau ingin jalan tapi hampir tidak bergeser selama 0,5 detik,
	# larang sudut karavan yang sedang dituju selama 2 detik -> memutar lewat sisi sebaliknya.
	if ban_left > 0.0:
		ban_left -= delta
		if ban_left <= 0.0:
			route_state["ban"] = -1
	if desired.length() > 30.0 and get_real_velocity().length() < desired.length() * 0.25:
		stuck_time += delta
	else:
		stuck_time = 0.0
	if stuck_time > 0.5:
		stuck_time = 0.0
		route_state["ban"] = route_state.get("corner", -1)   # posisi sudut (Vector2) atau -1
		ban_left = 2.0
	_face(velocity)      # menghadap arah gerak yang sebenarnya
	_play_walk()

# Diam (melambat dulu), tapi tetap memanggil move_and_slide supaya tubuh terdorong keluar
# kalau ditindih karavan. Animasi jalan tetap berputar (tidak ada animasi idle).
func _stop():
	velocity = velocity.move_toward(Vector2.ZERO, accel * get_physics_process_delta_time())
	move_and_slide()
	_play_walk()

# ---------- Bertarung ----------

# Apakah titik ini cukup dekat untuk dilawan? Ya kalau berada di area cahaya (+ margin),
# ATAU dekat dengan karavan. Syarat kedua penting saat cahaya redup: lingkaran cahaya bisa
# lebih kecil dari badan karavan, jadi musuh yang menyerang dari sisi samping/belakang
# dulu berada di luar jangkauan dan pengawal hanya berputar tanpa melawan.
func _can_engage(pos: Vector2, extra := 0.0) -> bool:
	if pos.distance_to(caravan.global_position) <= caravan.get_light_radius() + engage_margin + extra:
		return true
	return caravan.edge_distance(pos) <= protect_range + extra

func _find_nearest_enemy() -> Node2D:
	var best: Node2D = null
	var best_distance := detect_range
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node2D
		if enemy == null or enemy.is_queued_for_deletion():
			continue
		if not _can_engage(enemy.global_position):
			continue
		var distance := global_position.distance_to(enemy.global_position)
		if distance < best_distance:
			best_distance = distance
			best = enemy
	return best

# Memilih musuh yang diburu. Musuh dikunci: tidak ganti target tiap frame, dan tidak dilepas
# hanya karena sedikit melewati batas cahaya (lock_leash). Pengawal boleh keluar dari cahaya
# selama masih ada musuh yang diburu; kalau musuhnya mati / terlalu jauh, ia kembali berkeliling.
func _is_valid_enemy(n) -> bool:
	return is_instance_valid(n) and not n.is_queued_for_deletion() and n.is_in_group("enemies")

func _get_target(delta: float) -> Node2D:
	retarget_left -= delta
	var keep := _is_valid_enemy(locked_target) and _can_engage(locked_target.global_position, lock_leash)
	# Target lama dipertahankan; cari ulang hanya tiap 0,5 detik dan tidak saat sudah menyerang
	if keep and (retarget_left > 0.0 or engaged):
		return locked_target
	retarget_left = 0.5
	var nearest := _find_nearest_enemy()
	if nearest != null:
		# Ganti target hanya kalau yang baru jelas lebih dekat (mencegah bolak-balik)
		if not keep or nearest == locked_target \
				or global_position.distance_to(nearest.global_position) \
				< global_position.distance_to(locked_target.global_position) - 40.0:
			locked_target = nearest
	elif not keep:
		locked_target = null
	return locked_target

func _fight(target: Node2D):
	var rects := _caravan_rects()
	# Musuh menempel / berdiri di kotak karavan: titik itu tidak bisa didatangi (ada margin aman,
	# dan tubuh pengawal memang tertahan collision), jadi pengawal cukup sampai titik bebas
	# terdekat dari musuh itu, lalu menyerang dari sana.
	var pinned := Pathing.inside_any(target.global_position, rects)
	var slack := 10.0 if engaged else 0.0     # histeresis: tidak berkedip di batas jarak
	var in_reach := global_position.distance_to(target.global_position) <= attack_range + slack
	if pinned and not in_reach:
		var spot := Pathing.nearest_free_point(target.global_position, rects)
		in_reach = global_position.distance_to(spot) <= 14.0 + slack
	if not in_reach:
		engaged = false
		_move_toward(target.global_position, move_speed)
	else:
		engaged = true
		_face(target.global_position - global_position)   # hadap musuh
		_stop()
		if time_since_attack >= attack_cooldown:
			time_since_attack = 0.0
			_play(&"attack")
			if target.has_method("take_damage"):
				target.take_damage(attack_damage)

# ---------- Berkeliling ----------
#
# Saat tidak ada musuh, pengawal terus berjalan (tidak berhenti / mondar-mandir di tempat).
# Ia berjalan lurus ke satu arah di dalam cahaya. Begitu sampai di ujung cahaya (atau akan
# menabrak karavan / macet), ia memilih arah LAIN yang punya ruang untuk jalan, ke mana pun
# di dalam cahaya -- bukan hanya memutari karavan. Sesekali ia juga belok pelan di tengah
# cahaya supaya jejaknya tidak kaku.

func _inner_radius() -> float:
	return maxf(keep_out_radius, caravan.get_body_radius() + 20.0)

func _wander_limit() -> float:
	return maxf(caravan.get_light_radius() - edge_margin, _inner_radius() + 15.0)

# Seberapa jauh bisa berjalan lurus dari 'from' ke arah 'dir' sebelum keluar cahaya
# atau menembus karavan (dibatasi max_len).
func _free_run(from: Vector2, dir: Vector2, max_len: float) -> float:
	var center := caravan.global_position
	var limit := _wander_limit()
	var rects := _caravan_rects()
	var step := 10.0
	var run := 0.0
	while run < max_len:
		var p := from + dir * (run + step)
		if p.distance_to(center) >= limit or Pathing.inside_any(p, rects):
			break
		run += step
	return run

# Pilih arah jalan baru: acak, berbeda jelas dari arah sekarang, dan punya ruang lurus
# minimal wander_min_run. Kalau tidak ada yang cukup, ambil yang ruangnya terpanjang.
func _pick_wander_dir():
	wander_turn_left = randf_range(wander_turn_min, wander_turn_max)
	wander_stuck = 0.0
	var best_dir := wander_dir
	var best_run := -1.0
	var good: Array[Vector2] = []
	var start := randf() * TAU
	const SAMPLES := 16
	for i in SAMPLES:
		var d := Vector2.RIGHT.rotated(start + TAU * float(i) / SAMPLES)
		var run := _free_run(global_position, d, wander_min_run * 2.0)
		if run > best_run:
			best_run = run
			best_dir = d
		var different := wander_dir == Vector2.ZERO or absf(wander_dir.angle_to(d)) > deg_to_rad(40.0)
		if run >= wander_min_run and different:
			good.append(d)
	wander_dir = good[randi() % good.size()] if not good.is_empty() else best_dir

# Berjalan ke arah 'dir' dengan percepatan halus; mengembalikan true kalau tampak macet.
func _steer(dir: Vector2, speed: float, delta: float) -> bool:
	velocity = velocity.move_toward(dir * speed, accel * delta)
	move_and_slide()
	_face(velocity)
	_play_walk()
	if get_real_velocity().length() < speed * 0.25:
		wander_stuck += delta
	else:
		wander_stuck = 0.0
	return wander_stuck > 0.4

func _wander(delta: float, caravan_move: Vector2):
	move_and_collide(caravan_move)    # ikut terbawa gerak karavan

	var center := caravan.global_position
	var limit := _wander_limit()
	var rects := _caravan_rects()
	var pos := global_position
	var dist := pos.distance_to(center)

	if wander_dir == Vector2.ZERO:
		_pick_wander_dir()

	# Terlanjur di dalam kotak karavan: keluar lewat sisi terdekat
	if Pathing.inside_any(pos, rects):
		var out := (Pathing.nearest_free_point(pos, rects) - pos).normalized()
		_steer(out, wander_speed, delta)
		return

	# Cahaya mengecil / terdorong jauh keluar cahaya: kembali masuk dulu
	if dist > limit + 40.0:
		returning = true
	if returning:
		if dist <= limit - edge_margin:
			returning = false
			_pick_wander_dir()
		else:
			var goal := center + (pos - center).normalized() * (limit * 0.6)
			goal = Pathing.nearest_free_point(goal, rects)
			_move_toward(goal, move_speed)
			return

	# Sampai di ujung cahaya, atau jalur lurus di depan menembus karavan: cari arah lain
	var ahead := pos + wander_dir * maxf(edge_trigger, 6.0)
	var blocked := ahead.distance_to(center) >= limit \
			or Pathing.segment_hits_any(pos, ahead, rects)

	# Belok pelan acak di tengah cahaya (hanya kalau arah baru itu aman)
	wander_turn_left -= delta
	if not blocked and wander_turn_left <= 0.0:
		wander_turn_left = randf_range(wander_turn_min, wander_turn_max)
		var turned := wander_dir.rotated(randf_range(-PI / 3.0, PI / 3.0))
		if _free_run(pos, turned, wander_min_run) >= wander_min_run:
			wander_dir = turned

	if blocked:
		_pick_wander_dir()

	if _steer(wander_dir, wander_speed, delta):
		_pick_wander_dir()    # macet -> ganti arah

func take_damage(amount: float):
	if is_queued_for_deletion() or dying:
		return
	hp -= amount
	_update_hp_bar()
	if hp <= 0.0:
		_die()

func _update_hp_bar():
	hp_fill.size.x = hp_bar_width * clampf(hp / max_hp, 0.0, 1.0)

# ================== ANIMASI ==================
#
# Animasi di SpriteFrames node Body:
#   walk_right, walk_up, walk_down            (jalan, terus berputar, tidak ada idle)
#   attack_right, attack_up, attack_down      (serang, boleh belum ada)
#   death_right, death_up, death_down         (mati, boleh belum ada)
# Menghadap KIRI memakai animasi _right yang dibalik. Jadi tidak perlu animasi _left.

# Gambar dibalik hanya saat menghadap kiri.
# (Kalau ternyata terbalik di game, ganti &"left" di bawah ini menjadi &"right".)
func _should_flip() -> bool:
	return facing == &"left"

# Menentukan arah hadap (right, left, up, down) dari sebuah arah gerak.
func _face(direction: Vector2):
	if direction.length() < 1.0:
		return
	var x := absf(direction.x)
	var y := absf(direction.y)
	var horizontal: bool
	# Saat gerak diagonal, pertahankan sumbu yang sedang dipakai supaya tidak berkedip
	if facing == &"left" or facing == &"right":
		horizontal = x * 1.25 > y
	else:
		horizontal = x > y * 1.25
	if horizontal:
		facing = &"right" if direction.x > 0.0 else &"left"
	else:
		facing = &"down" if direction.y > 0.0 else &"up"

# Apakah animasi ini ada dan sudah berisi gambar?
func _has_anim(anim_name: StringName) -> bool:
	var frames := body.sprite_frames
	return frames != null and frames.has_animation(anim_name) and frames.get_frame_count(anim_name) > 0

# Mencari nama animasi untuk arah hadap sekarang, misalnya base "walk" + arah up = walk_up.
# Hadap kiri memakai versi right. Kalau arah itu belum digambar, pakai versi right sebagai
# cadangan. Mengembalikan kosong kalau tidak ada sama sekali.
func _find_anim(base: StringName) -> StringName:
	var direction := &"right" if facing == &"left" else facing
	var wanted := StringName(str(base) + "_" + str(direction))
	if _has_anim(wanted):
		return wanted
	var fallback := StringName(str(base) + "_right")
	if _has_anim(fallback):
		return fallback
	return &""

# Memutar animasi (base = walk atau attack) sesuai arah hadap. Tidak diulang dari awal kalau sudah berputar.
func _play(base: StringName):
	if dying:
		return
	var anim_name := _find_anim(base)
	if anim_name == &"":
		return
	body.flip_h = _should_flip()
	if body.animation != anim_name or not body.is_playing():
		body.play(anim_name)

# Sedang memutar animasi serang?
func _is_attacking() -> bool:
	return str(body.animation).begins_with("attack") and body.is_playing()

# Jalan: putar animasi walk, kecuali animasi serang belum selesai.
# Dipanggil juga saat pengawal berhenti sejenak, supaya animasinya tidak pernah berhenti.
func _play_walk():
	if _is_attacking():
		return
	_play(&"walk")

# Pengaturan Loop: jalan berulang terus, serang dan mati hanya sekali putar.
# (Mati yang berulang membuat pengawal tidak pernah hilang.)
func _setup_animation():
	var frames := body.sprite_frames
	if frames == null:
		return
	for anim in frames.get_animation_names():
		var anim_text := str(anim)
		if anim_text.begins_with("walk"):
			frames.set_animation_loop(anim, true)
		elif anim_text.begins_with("attack") or anim_text.begins_with("death"):
			frames.set_animation_loop(anim, false)
	_play_walk()

func _die():
	dying = true
	remove_from_group("guards")
	remove_from_group("taunters")
	is_taunter = false      # cincin taunt ikut hilang
	queue_redraw()
	$CollisionShape2D.set_deferred("disabled", true)
	$HpBack.hide()
	$HpFill.hide()
	var death_anim := _find_anim(&"death")
	if death_anim != &"":
		body.flip_h = _should_flip()
		body.play(death_anim)
		await body.animation_finished
	queue_free()
