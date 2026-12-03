extends Control

signal opened
signal closed

@onready var grid: GridContainer = $Book/Grid
@onready var preview: TextureRect = $Book/Preview
@onready var preview_title: Label = $Book/PreviewTitle
@onready var preview_caption: Label = $Book/PreviewCaption
@onready var count_label: Label = $Book/CountLabel
@onready var close_button: Button = $Book/CloseButton

func _ready():
	hide()
	close_button.pressed.connect(close)

func open():
	# Kalau game sudah berhenti (checkpoint atau pause), jangan ditumpuk
	if get_tree().paused:
		return
	_refresh()
	show()
	get_tree().paused = true
	opened.emit()

func close():
	hide()
	get_tree().paused = false
	closed.emit()

func _refresh():
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	for meme in MemeBook.memes:
		var slot := Button.new()
		slot.custom_minimum_size = Vector2(110, 110)
		slot.expand_icon = true
		slot.clip_text = true
		if MemeBook.is_unlocked(meme["id"]):
			var texture := MemeBook.load_texture(meme)
			if texture != null:
				slot.icon = texture
			else:
				slot.text = meme["title"]     # gambar belum ada: tampilkan judulnya
		else:
			slot.text = "?"
		slot.pressed.connect(_show_preview.bind(meme))
		grid.add_child(slot)
	count_label.text = str(MemeBook.unlocked_count()) + " / " + str(MemeBook.memes.size())
	_clear_preview()

func _show_preview(meme: Dictionary):
	if MemeBook.is_unlocked(meme["id"]):
		preview.texture = MemeBook.load_texture(meme)
		preview_title.text = meme["title"]
		preview_caption.text = meme["caption"]
	else:
		preview.texture = null
		preview_title.text = "???"
		preview_caption.text = "Petunjuk: " + meme["hint"]

func _clear_preview():
	preview.texture = null
	preview_title.text = "Pilih satu kotak"
	preview_caption.text = ""
