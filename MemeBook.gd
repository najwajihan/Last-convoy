extends Node

const SAVE_PATH := "user://memes.cfg"

var mix_all := false      # true = kedelapan meme tercampur, bisa muncul di layar menang maupun kalah
var prefer_new := false   # true = utamakan meme yang belum kamu dapat (selama masih ada)

# Judul, keterangan, dan petunjuk silakan diganti sesuai gambar pilihanmu
var memes := [
	{"id": "lose_0", "kind": "lose", "title": "Meme Kalah 1", "caption": "Karavan hancur...",
		"hint": "Muncul secara acak saat kalah.", "image": "res://assets/memes/lose_0.jpg"},
	{"id": "lose_1", "kind": "lose", "title": "Meme Kalah 2", "caption": "Karavan hancur...",
		"hint": "Muncul secara acak saat kalah.", "image": "res://assets/memes/lose_1.jpg"},
	{"id": "lose_2", "kind": "lose", "title": "Meme Kalah 3", "caption": "Karavan hancur...",
		"hint": "Muncul secara acak saat kalah.", "image": "res://assets/memes/lose_2.jpg"},
	{"id": "lose_3", "kind": "lose", "title": "Meme Kalah 4", "caption": "Karavan hancur...",
		"hint": "Muncul secara acak saat kalah.", "image": "res://assets/memes/lose_3.jpg"},
	{"id": "win_0", "kind": "win", "title": "Meme Menang 1", "caption": "Karavan sampai tujuan!",
		"hint": "Muncul secara acak saat menang.", "image": "res://assets/memes/win_0.jpg"},
	{"id": "win_1", "kind": "win", "title": "Meme Menang 2", "caption": "Karavan sampai tujuan!",
		"hint": "Muncul secara acak saat menang.", "image": "res://assets/memes/win_1.jpg"},
	{"id": "win_2", "kind": "win", "title": "Meme Menang 3", "caption": "Karavan sampai tujuan!",
		"hint": "Muncul secara acak saat menang.", "image": "res://assets/memes/win_2.jpg"},
	{"id": "win_3", "kind": "win", "title": "Meme Menang 4", "caption": "Karavan sampai tujuan!",
		"hint": "Muncul secara acak saat menang.", "image": "res://assets/memes/win_3.jpg"}
]

var unlocked := {}          # id meme yang sudah didapat
var last_id := ""           # meme dari permainan yang baru selesai
var last_is_new := false    # true kalau meme itu baru pertama kali didapat

func _ready():
	_load()

# Parameternya tidak dipakai lagi, dibiarkan supaya panggilan lama dari Main tetap jalan
func record_lose(_checkpoints_passed := 0):
	_record(_pick_id("lose"))

func record_win(_hp_ratio := 1.0):
	_record(_pick_id("win"))

# Mengundi satu meme secara acak
func _pick_id(kind: String) -> String:
	var pool: Array[String] = []
	for meme in memes:
		if mix_all or meme["kind"] == kind:
			pool.append(str(meme["id"]))
	if prefer_new:
		var fresh: Array[String] = []
		for id in pool:
			if not unlocked.has(id):
				fresh.append(id)
		if not fresh.is_empty():
			pool = fresh
	return str(pool.pick_random())

func _record(id: String):
	last_id = id
	last_is_new = not unlocked.has(id)
	unlocked[id] = true
	_save()

func get_meme(id: String) -> Dictionary:
	for meme in memes:
		if meme["id"] == id:
			return meme
	return {}

func is_unlocked(id: String) -> bool:
	return unlocked.has(id)

func unlocked_count() -> int:
	return unlocked.size()

# Mengembalikan null kalau file gambarnya belum ada (game tetap jalan)
func load_texture(meme: Dictionary) -> Texture2D:
	var path: String = meme["image"]
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

func _save():
	var config := ConfigFile.new()
	config.set_value("memes", "unlocked", unlocked.keys())
	config.save(SAVE_PATH)

func _load():
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) != OK:
		return
	for id in config.get_value("memes", "unlocked", []):
		unlocked[str(id)] = true
