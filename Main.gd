extends Node2D

enum Mode { GUARD, LANTERN }

const COIN_SCENE = preload("res://coin.tscn")
const CARD_SCENE = preload("res://card.tscn")

var enemy_scenes := {
	"goblin": preload("res://goblin.tscn"),
	"kobold": preload("res://kobold.tscn"),
	"ogre": preload("res://ogre.tscn")
}

# ===================== PENGATURAN DI INSPECTOR =====================

@export_group("Umum")
@export var start_coins := 30
@export var spawn_distance := 700.0              # musuh muncul sejauh ini dari karavan
@export_range(0, 3, 1) var debug_start_phase := 0   # untuk tes: langsung mulai dari fase ini

# MANA: pengaturan mana lentera
@export_group("Mana lentera", "mana_")
@export var mana_max := 100.0
@export var mana_use_rate := 25.0        # mana terpakai per detik saat menuang minyak
@export var mana_regen_rate := 8.0       # mana terisi sendiri per detik
@export_range(0.0, 1.0, 0.05) var mana_resume_ratio := 0.3   # setelah habis, lentera aktif lagi saat mana mencapai segini (0.3 = 30%)

@export_group("Checkpoint dan hadiah")
@export var checkpoint_fractions: Array[float] = [0.25, 0.5, 0.75]   # isi elemen pertama 0.21 untuk fase 0 sekitar 30 detik
@export var choices_per_checkpoint := 3
@export var strengthen_bonus := 0.25             # hadiah Perkuat: +25% HP dan damage
@export var speed_bonus := 10.0                  # hadiah Roda: +10 kecepatan karavan
@export var first_checkpoint_roles: Array[String] = ["heavy_knight", "assassin"]   # kartu yang dijamin muncul di checkpoint 1

@export_group("Kartu hadiah: Heavy Knight", "knight_")
@export var knight_cost := 7
@export var knight_cooldown := 1.5
@export var knight_sound: AudioStream

@export_group("Kartu hadiah: Assassin", "assassin_")
@export var assassin_cost := 10
@export var assassin_cooldown := 0.8
@export var assassin_sound: AudioStream

# Pengali kekuatan musuh per fase. Urutan elemen = fase 0, 1, 2, 3.
# 1.0 = kekuatan dasar dari scene musuh. Kalau elemen kurang dari jumlah fase, elemen terakhir dipakai.
@export_group("Kekuatan musuh per wave")
@export var wave_hp_mult: Array[float] = [1.0, 1.25, 1.6, 2.0]
@export var wave_damage_mult: Array[float] = [1.0, 1.15, 1.35, 1.6]
@export var wave_speed_mult: Array[float] = [1.0, 1.05, 1.1, 1.2]
@export var wave_coin_mult: Array[float] = [1.0, 1.25, 1.6, 2.0]   # koin yang dijatuhkan ikut naik
@export var wave_scale_step := 0.05              # musuh makin besar sekian per fase (0 = ukuran tetap)

# Setiap fase: interval (jeda spawn, detik), bobot peluang tiap musuh (0 = tidak muncul),
# goblin_pack (goblin per sekali spawn), max_enemies (batas musuh di layar),
# arrive_* (musuh yang masuk sekali saat fase dimulai), message (pengumuman, boleh kosong)

@export_group("Fase 0: awal sampai checkpoint 1", "p0_")
@export var p0_interval := 2.0
@export var p0_goblin_weight := 8.0
@export var p0_kobold_weight := 2.0
@export var p0_ogre_weight := 0.0
@export var p0_goblin_pack := 3
@export var p0_max_enemies := 40
@export var p0_arrive_goblin := 0
@export var p0_arrive_kobold := 0
@export var p0_arrive_ogre := 0
@export var p0_message := ""

@export_group("Fase 1: setelah checkpoint 1", "p1_")
@export var p1_interval := 1.7
@export var p1_goblin_weight := 6.0
@export var p1_kobold_weight := 4.0
@export var p1_ogre_weight := 0.0
@export var p1_goblin_pack := 3
@export var p1_max_enemies := 50
@export var p1_arrive_goblin := 0
@export var p1_arrive_kobold := 0
@export var p1_arrive_ogre := 1
@export var p1_message := "Wave 2: Ogre datang!"

@export_group("Fase 2: setelah checkpoint 2", "p2_")
@export var p2_interval := 1.4
@export var p2_goblin_weight := 5.0
@export var p2_kobold_weight := 4.0
@export var p2_ogre_weight := 1.0
@export var p2_goblin_pack := 4
@export var p2_max_enemies := 65
@export var p2_arrive_goblin := 0
@export var p2_arrive_kobold := 3
@export var p2_arrive_ogre := 1
@export var p2_message := "Wave 3: Ogre dan kobold menyerbu!"

@export_group("Fase 3: setelah checkpoint 3 sampai tujuan", "p3_")
@export var p3_interval := 1.1
@export var p3_goblin_weight := 5.0
@export var p3_kobold_weight := 5.0
@export var p3_ogre_weight := 2.0
@export var p3_goblin_pack := 4
@export var p3_max_enemies := 80
@export var p3_arrive_goblin := 0
@export var p3_arrive_kobold := 0
@export var p3_arrive_ogre := 2
@export var p3_message := "Wave terakhir: dua ogre!"

# ===================== DATA INTERNAL =====================

var role_data := {}
var phases: Array = []
var phase_index := 0
var current_phase: Dictionary = {}

var current_mode: Mode = Mode.GUARD
var coins := 0
var game_over := false
var message_time_left := 0.0
var start_x := 0.0
var total_distance := 1.0
var next_checkpoint := 0
var unlocked_roles: Array[String] = []

# MANA: data mana
var mana := 100.0
var mana_locked := false     # true = mana habis, lentera mati sampai mana terisi lagi

@onready var caravan: Caravan = $Caravan
@onready var units: Node2D = $Units
@onready var enemy_timer: Timer = $EnemyTimer
@onready var card_row: BoxContainer = $HUD/CardRow
@onready var oil_bar = $HUD/OilBar
@onready var travel_bar = $HUD/TravelBar
@onready var hp_bar: ProgressBar = $HUD/HpBar
@onready var mana_bar: ProgressBar = $HUD/ManaBar          # MANA
@onready var coin_label: Label = $HUD/CoinLabel
@onready var mode_label: Label = $HUD/ModeLabel
@onready var message_label: Label = $HUD/MessageLabel
@onready var checkpoint_panel: Control = $HUD/CheckpointPanel
@onready var choices_box: HBoxContainer = $HUD/CheckpointPanel/Choices
@onready var book_button = $HUD/BookButton
@onready var book_panel = $HUD/MemeBookPanel

func _ready():
	get_tree().paused = false
	coins = start_coins
	_build_role_data()
	_build_phases()
	for card in _all_cards():
		card.dropped.connect(_on_card_dropped)
	caravan.arrived.connect(_on_caravan_arrived)
	caravan.destroyed.connect(_on_caravan_destroyed)
	enemy_timer.timeout.connect(_spawn_enemy)
	_make_world_ignore_mouse()
	book_button.pressed.connect(book_panel.open)
	book_panel.opened.connect(_on_book_opened)
	book_panel.closed.connect(_on_book_closed)
	oil_bar.max_value = caravan.max_oil
	hp_bar.max_value = caravan.max_hp
	# MANA: siapkan bar mana
	mana = mana_max
	mana_bar.max_value = mana_max
	mana_bar.value = mana
	mana_bar.show_percentage = false
	start_x = caravan.position.x
	total_distance = maxf(caravan.destination_x - start_x, 1.0)
	travel_bar.max_value = total_distance
	_build_checkpoint_ticks()
	next_checkpoint = debug_start_phase
	_enter_phase(debug_start_phase)
	checkpoint_panel.hide()
	message_label.text = ""
	_apply_mode()

func _process(delta):
	#if Input.is_action_just_pressed("restart"):
		#get_tree().reload_current_scene()

	if game_over:
		return

	if message_time_left > 0.0:
		message_time_left -= delta
		if message_time_left <= 0.0:
			message_label.text = ""

	if Input.is_action_just_pressed("switch_role"):
		if current_mode == Mode.GUARD:
			current_mode = Mode.LANTERN
		else:
			current_mode = Mode.GUARD
		_apply_mode()

	# MANA: baris lama "caravan.add_oil(delta)" diganti fungsi ini
	_update_mana(delta)

	for card in _all_cards():
		card.affordable = coins >= card.cost
	oil_bar.set_value(caravan.oil)
	hp_bar.value = caravan.hp
	mana_bar.value = mana                                     # MANA
	# MANA: bar abu-abu kemerahan saat terkunci, biru saat normal
	mana_bar.modulate = Color(1.0, 0.45, 0.45) if mana_locked else Color(0.45, 0.7, 1.0)
	coin_label.text = "Koin: " + str(coins)
	travel_bar.set_value(caravan.position.x - start_x)
	_check_checkpoint()

# ---------- MANA lentera ----------

func _update_mana(delta: float):
	var wants_pour := current_mode == Mode.LANTERN and Input.is_action_pressed("pour_oil")
	var can_pour := wants_pour and not mana_locked and caravan.oil < caravan.max_oil

	# Pemain menekan Spasi saat lentera terkunci: beri tahu
	if mana_locked and current_mode == Mode.LANTERN and Input.is_action_just_pressed("pour_oil"):
		_show_message("Mana habis, tunggu terisi!")

	if can_pour:
		caravan.add_oil(delta)
		mana = maxf(mana - mana_use_rate * delta, 0.0)
		if mana <= 0.0:
			mana_locked = true
			_show_message("Mana habis!")
	else:
		# Tidak menuang: mana terisi sendiri pelan-pelan
		mana = minf(mana + mana_regen_rate * delta, mana_max)
		if mana_locked and mana >= mana_max * mana_resume_ratio:
			mana_locked = false

# ---------- Membangun data dari nilai Inspector ----------

func _build_role_data():
	role_data = {
		"heavy_knight": {
			"name": "Heavy Knight",
			"scene": preload("res://heavy_knight.tscn"),
			"cost": knight_cost,
			"cooldown": knight_cooldown,
				"sound": knight_sound,
			"color": Color(0.85, 0.65, 0.13),
			"ghost": Color(0.85, 0.65, 0.13, 0.6),
			"desc": "HP sangat tebal, lambat. Taunt: menarik musuh agar menyerangnya."
		},
		"assassin": {
			"name": "Assassin",
			"scene": preload("res://assassin.tscn"),
			"cost": assassin_cost,
			"cooldown": assassin_cooldown,
				"sound": assassin_sound,
			"color": Color(0.37, 0.88, 0.54),
			"ghost": Color(0.37, 0.88, 0.54, 0.6),
			"desc": "Cepat dan damage sakit, tapi HP sangat rendah."
		}
	}

func _build_phases():
	phases = [
		_make_phase(p0_interval, p0_goblin_weight, p0_kobold_weight, p0_ogre_weight,
			p0_goblin_pack, p0_max_enemies, p0_arrive_goblin, p0_arrive_kobold, p0_arrive_ogre, p0_message),
		_make_phase(p1_interval, p1_goblin_weight, p1_kobold_weight, p1_ogre_weight,
			p1_goblin_pack, p1_max_enemies, p1_arrive_goblin, p1_arrive_kobold, p1_arrive_ogre, p1_message),
		_make_phase(p2_interval, p2_goblin_weight, p2_kobold_weight, p2_ogre_weight,
			p2_goblin_pack, p2_max_enemies, p2_arrive_goblin, p2_arrive_kobold, p2_arrive_ogre, p2_message),
		_make_phase(p3_interval, p3_goblin_weight, p3_kobold_weight, p3_ogre_weight,
			p3_goblin_pack, p3_max_enemies, p3_arrive_goblin, p3_arrive_kobold, p3_arrive_ogre, p3_message)
	]

func _make_phase(interval: float, weight_goblin: float, weight_kobold: float, weight_ogre: float,
		pack: int, cap: int, arrive_goblin: int, arrive_kobold: int, arrive_ogre: int, msg: String) -> Dictionary:
	var weights := {}
	if weight_goblin > 0.0:
		weights["goblin"] = weight_goblin
	if weight_kobold > 0.0:
		weights["kobold"] = weight_kobold
	if weight_ogre > 0.0:
		weights["ogre"] = weight_ogre
	var arrivals: Array = []
	if arrive_goblin > 0:
		arrivals.append(["goblin", arrive_goblin])
	if arrive_kobold > 0:
		arrivals.append(["kobold", arrive_kobold])
	if arrive_ogre > 0:
		arrivals.append(["ogre", arrive_ogre])
	return {
		"interval": interval,
		"weights": weights,
		"goblin_pack": pack,
		"max_enemies": cap,
		"arrivals": arrivals,
		"message": msg
	}

# Mengambil pengali untuk fase yang sedang berjalan dari daftar di Inspector
func _wave_value(values: Array[float]) -> float:
	if values.is_empty():
		return 1.0
	return values[mini(phase_index, values.size() - 1)]

# ---------- Kartu dan peran ----------

func _all_cards() -> Array[Card]:
	var result: Array[Card] = []
	for child in card_row.get_children():
		if child is Card:
			result.append(child)
	return result

func _apply_mode():
	var is_guard := current_mode == Mode.GUARD
	if is_guard:
		mode_label.text = "Peran: PENGAWAL (tarik kartu) | E untuk ganti"
	else:
		mode_label.text = "Peran: PENJAGA LENTERA (tahan Spasi) | E untuk ganti"
	for card in _all_cards():
		card.enabled = is_guard

func _show_message(text: String):
	message_label.text = text
	message_time_left = 1.5
	
# Node Control di dunia game (Background, tubuh unit, dan lain-lain) tidak boleh menelan klik,
# supaya klik pada koin sampai ke script Coin. Node di dalam HUD tidak disentuh.
func _make_world_ignore_mouse():
	for node in find_children("*", "Control", true, false):
		_ignore_if_world(node)
	get_tree().node_added.connect(_ignore_if_world)

func _ignore_if_world(node: Node):
	if node is Control and not $HUD.is_ancestor_of(node):
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
func _on_book_opened():
	for card in _all_cards():
		card.enabled = false

func _on_book_closed():
	_apply_mode()
	
func on_pause(is_paused: bool):
	if is_paused:
		for card in _all_cards():
			card.enabled = false
		message_label.text = "PAUSE (tekan P untuk lanjut)"
	else:
		message_label.text = ""
		message_time_left = 0.0
		_apply_mode()

# ---------- Wave, musuh, dan koin (koin hanya dari musuh) ----------

func _enter_phase(index: int):
	if phases.is_empty():
		return
	phase_index = mini(index, phases.size() - 1)
	current_phase = phases[phase_index]
	enemy_timer.wait_time = maxf(float(current_phase["interval"]), 0.1)
	# Musuh khusus yang masuk sekali (mis. ogre di checkpoint), tidak terkena batas jumlah
	for arrival in current_phase["arrivals"]:
		_spawn_group(str(arrival[0]), int(arrival[1]), true)
	if current_phase["message"] != "":
		_show_message(current_phase["message"])

func _spawn_enemy():
	if game_over or current_phase.is_empty():
		return
	var kind := _pick_enemy_kind()
	if kind == "":
		return
	var count := int(current_phase["goblin_pack"]) if kind == "goblin" else 1
	_spawn_group(kind, count)

func _pick_enemy_kind() -> String:
	var weights: Dictionary = current_phase["weights"]
	var total := 0.0
	for kind in weights:
		total += float(weights[kind])
	if total <= 0.0:
		return ""
	var roll := randf() * total
	for kind in weights:
		roll -= float(weights[kind])
		if roll <= 0.0:
			return str(kind)
	return ""

func _spawn_group(kind: String, count: int, ignore_cap := false):
	var angle := randf() * TAU
	var base_pos := caravan.global_position + Vector2.RIGHT.rotated(angle) * spawn_distance
	for i in count:
		if not ignore_cap and get_tree().get_nodes_in_group("enemies").size() >= int(current_phase["max_enemies"]):
			break
		var jitter := Vector2(randf_range(-30.0, 30.0), randf_range(-30.0, 30.0))
		_spawn_one(kind, base_pos + jitter)

func _spawn_one(kind: String, pos: Vector2):
	var scene: PackedScene = enemy_scenes[kind]
	var enemy := scene.instantiate() as Enemy
	# Kekuatan dasar dikalikan pengali wave. Diatur SEBELUM add_child karena Enemy mengisi hp di _ready
	enemy.max_hp *= _wave_value(wave_hp_mult)
	enemy.attack_damage *= _wave_value(wave_damage_mult)
	enemy.move_speed *= _wave_value(wave_speed_mult)
	enemy.coin_value = int(round(enemy.coin_value * _wave_value(wave_coin_mult)))
	enemy.scale = Vector2.ONE * (1.0 + wave_scale_step * phase_index)
	units.add_child(enemy)
	enemy.global_position = pos
	enemy.died.connect(_on_enemy_died)

func _on_enemy_died(world_position: Vector2, coin_value: int):
	var coin := COIN_SCENE.instantiate() as Coin
	coin.value = coin_value
	units.add_child(coin)
	coin.global_position = world_position
	coin.collected.connect(_on_coin_collected)

func _on_coin_collected(amount: int):
	coins += amount

# ---------- Menjatuhkan kartu menjadi pengawal ----------

func _on_card_dropped(card: Card):
	if game_over:
		return
	var spawn_pos := get_global_mouse_position()
	if spawn_pos.distance_to(caravan.global_position) > caravan.get_light_radius():
		_show_message("Di luar cahaya!")
		return
		
	if caravan.get_body_rect().grow(14.0).has_point(spawn_pos):
		_show_message("Terlalu dekat Karavan")
		return
		
	if coins < card.cost:
		_show_message("Koin tidak cukup")
		return
	coins -= card.cost
	var guard := card.guard_scene.instantiate() as Guard
	# Atur kekuatan SEBELUM add_child, karena Guard mengisi hp di _ready
	guard.max_hp *= card.hp_mult
	guard.attack_damage *= card.damage_mult
	units.add_child(guard)
	guard.global_position = spawn_pos
	card.start_cooldown()

# ---------- Progress dan checkpoint ----------

func _build_checkpoint_ticks():
	for fraction in checkpoint_fractions:
		var tick := ColorRect.new()
		tick.color = Color(1, 1, 1)
		tick.size = Vector2(4, 24)
		tick.position = Vector2(travel_bar.bar_width * fraction - 2.0, 0.0)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		travel_bar.add_child(tick)
		travel_bar.move_child(tick, 2)   # di atas Track dan Fill, di bawah Marker

func _check_checkpoint():
	if next_checkpoint >= checkpoint_fractions.size():
		return
	var progress := (caravan.position.x - start_x) / total_distance
	if progress >= checkpoint_fractions[next_checkpoint]:
		next_checkpoint += 1
		_open_checkpoint()

func _open_checkpoint():
	var options := _roll_options()
	get_tree().paused = true
	for card in _all_cards():
		card.enabled = false
	for option in options:
		var button := Button.new()
		button.custom_minimum_size = Vector2(240, 200)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.text = option["title"] + "\n\n" + option["desc"]
		button.pressed.connect(_on_option_chosen.bind(option))
		choices_box.add_child(button)
	checkpoint_panel.show()

func _roll_options() -> Array:
	var options: Array = []

	# A) Kartu karakter yang dijamin muncul di checkpoint pertama
	if next_checkpoint <= 2:
		for role_id in first_checkpoint_roles:
			if options.size() >= choices_per_checkpoint:
				break
			if role_data.has(role_id) and not unlocked_roles.has(role_id):
				options.append(_role_option(role_id))

	# B) Sisa slot diisi acak dari semua kemungkinan
	var pool: Array = []
	for role_id in role_data:
		if not unlocked_roles.has(role_id) and not _has_role_option(options, role_id):
			pool.append(_role_option(role_id))
	for card in _all_cards():
		pool.append({"kind": "strengthen", "card": card,
			"title": "PERKUAT: " + card.card_name,
			"desc": "HP dan damage pengawal kartu ini +" + str(int(strengthen_bonus * 100)) + "%."})
	pool.append({"kind": "speed", "title": "RODA LEBIH CEPAT",
		"desc": "Kecepatan karavan +" + str(int(speed_bonus)) + ". Sampai tujuan lebih cepat."})
	pool.shuffle()

	var slots := choices_per_checkpoint - options.size()
	for i in mini(slots, pool.size()):
		options.append(pool[i])
	return options

func _role_option(role_id: String) -> Dictionary:
	var data: Dictionary = role_data[role_id]
	return {"kind": "new_card", "id": role_id,
		"title": "KARTU BARU: " + data["name"], "desc": data["desc"]}

func _has_role_option(options: Array, role_id: String) -> bool:
	for option in options:
		if option["kind"] == "new_card" and option["id"] == role_id:
			return true
	return false

func _on_option_chosen(option: Dictionary):
	_apply_option(option)
	for child in choices_box.get_children():
		child.queue_free()
	checkpoint_panel.hide()
	get_tree().paused = false
	_apply_mode()
	_enter_phase(next_checkpoint)           # fase wave berikutnya dimulai

func _apply_option(option: Dictionary):
	match option["kind"]:
		"new_card":
			_unlock_role(option["id"])
		"strengthen":
			var card: Card = option["card"]
			card.level += 1
			card.hp_mult += strengthen_bonus
			card.damage_mult += strengthen_bonus
			card.refresh_labels()
		"speed":
			caravan.speed += speed_bonus
	_show_message(option["title"])

func _unlock_role(role_id: String):
	unlocked_roles.append(role_id)
	var data: Dictionary = role_data[role_id]
	var card := CARD_SCENE.instantiate() as Card
	card.card_name = data["name"]
	card.guard_scene = data["scene"]
	card.cost = data["cost"]
	card.cooldown_time = data["cooldown"]
	card.pick_stream = data["sound"]
	card.card_color = data["color"]
	card.ghost_color = data["ghost"]
	card_row.add_child(card)     # container menaruhnya di samping kartu lama
	card.dropped.connect(_on_card_dropped)

# ---------- Menang dan kalah ----------

func _on_caravan_arrived():
	if game_over:
		return
	game_over = true
	enemy_timer.stop()
	MemeBook.record_win()
	get_tree().change_scene_to_file("res://WinScreen.tscn")

func _on_caravan_destroyed():
	if game_over:
		return
	game_over = true
	enemy_timer.stop()
	MemeBook.record_lose()
	get_tree().change_scene_to_file("res://game_over_screen.tscn")
