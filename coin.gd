class_name Coin
extends Node2D

signal collected(amount: int)

@export var value := 5
@export var magnet_speed := 260.0     # kecepatan terhisap otomatis (koin di dalam cahaya)
@export var lifetime := 25.0
@export var pickup_distance := 30.0

@export_group("Ambil manual")
@export var click_radius := 22.0      # sedekat ini pointer dari koin dianggap mengenai koin
@export var grab_speed := 700.0       # kecepatan koin terbang ke karavan setelah diambil
@export var hover_to_collect := false # true = cukup arahkan pointer ke koin, tanpa klik
@export var highlight_scale := 1.5    # koin membesar saat pointer berada di atasnya

var caravan: Caravan = null
var grabbed := false

func _ready():
	caravan = get_tree().get_first_node_in_group("caravan") as Caravan

func _process(delta):
	if caravan == null:
		return

	lifetime -= delta
	if lifetime <= 0.0 and not grabbed:
		queue_free()
		return

	var distance := global_position.distance_to(caravan.global_position)

	# Koin membesar saat pointer di atasnya, tanda bahwa koin bisa diambil
	var over := _pointer_over()
	scale = Vector2.ONE * (highlight_scale if over and not grabbed else 1.0)
	if over and hover_to_collect:
		grabbed = true

	if grabbed:
		# Diambil manual: terbang ke karavan walau di luar cahaya
		global_position = global_position.move_toward(caravan.global_position, grab_speed * delta)
	elif distance <= caravan.get_light_radius():
		# Terhisap otomatis kalau berada di dalam cahaya
		global_position = global_position.move_toward(caravan.global_position, magnet_speed * delta)

	if distance <= pickup_distance:
		collected.emit(value)
		queue_free()

func _unhandled_input(event):
	if grabbed:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _pointer_over():
			grabbed = true
			get_viewport().set_input_as_handled()   # satu klik hanya mengambil satu koin

func _pointer_over() -> bool:
	return get_global_mouse_position().distance_to(global_position) <= click_radius
