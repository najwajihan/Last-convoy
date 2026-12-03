extends Node

var paused_by_me := false

func _input(event):
	if event.is_action_pressed("pause") and not event.is_echo():
		_toggle()
		get_viewport().set_input_as_handled()

func _toggle():
	if paused_by_me:
		_resume()
	else:
		_pause()
		
func _pause():
	if get_tree().paused:
		return
	paused_by_me = true
	get_tree().paused = true
	_notify(true)
	
func _resume():
	paused_by_me = false
	get_tree().paused = false
	_notify(false)
	
func _notify(is_paused: bool):
	var main := get_parent()
	if main.has_method("on_pause"):
		main.on_pause(is_paused)		
		
