extends Control

@onready var meme_image: TextureRect = $MemeImage
@onready var caption_label: Label = $CaptionLabel
@onready var new_label: Label = $NewLabel

func _ready():
	$RestartButton.pressed.connect(_restart)
	# Tombol kamus bersifat opsional, hanya aktif kalau kedua node-nya ada
	if has_node("BookButton") and has_node("MemeBookPanel"):
		$BookButton.pressed.connect($MemeBookPanel.open)
	_show_meme()

#func _process(_delta):
	## Tombol R juga bisa dipakai untuk restart
	#if Input.is_action_just_pressed("restart"):
		#_restart()

func _show_meme():
	var meme := MemeBook.get_meme(MemeBook.last_id)
	if meme.is_empty():
		caption_label.text = ""
		new_label.hide()
		return
	caption_label.text = meme["title"] + "\n" + meme["caption"]
	new_label.visible = MemeBook.last_is_new
	var texture := MemeBook.load_texture(meme)
	if texture != null:
		meme_image.texture = texture

func _restart():
	get_tree().paused = false
	get_tree().change_scene_to_file("res://main.tscn")

#extends Control
#
#
#func _ready():
	#$RestartButton.pressed.connect(_restart)
#
#func _restart():
	#get_tree().change_scene_to_file("res://main.tscn")
