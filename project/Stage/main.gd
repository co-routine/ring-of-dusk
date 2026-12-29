extends Node2D

const Sim = preload("res://Stage/sim.gd")
const Actor = preload("res://Stage/actor.gd")
const Theatre = preload("res://Stage/theatre.gd")
const BUTTONS = {KEY_Z: "guard", KEY_X: "attack", KEY_R: "reset",
		KEY_1: "ink", KEY_2: "tone", KEY_3: "tempo"}

var sim := Sim.new()
var actor := Actor.new()
var layers: Array[Node2D] = []
var state: Dictionary
var profile: Dictionary
var started := false
var _pending: Array[String] = []
var _in_focus := true


func _ready() -> void:
	if profile.is_empty():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://profile.json"))
		if not data is Dictionary:
			push_error("Invalid profile.json")
			set_physics_process(false)
			return
		profile = data
	if not sim.configure(profile):
		push_error("Invalid duel profile")
		set_physics_process(false)
		return
	for i in range(4):
		var plane := Theatre.new()
		plane.layer = i
		layers.append(plane)
		add_child(plane)
		if i == 1:
			add_child(actor)
	_present(sim.snapshot())


func _present(next: Dictionary) -> void:
	state = next
	state.ready_to_play = not started
	actor.present(state, int(profile.get("view_shift", 0)))
	for plane in layers:
		if plane.layer != 0:
			plane.state = state
			plane.queue_redraw()


func advance(direction: Vector2i, command: String) -> void:
	if command == "reset":
		started = false
	elif direction != Vector2i.ZERO or command in ["attack", "guard"]:
		started = true
	_present(sim.step(direction, command, started))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_pending.clear()
		_in_focus = false
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_in_focus = true


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := int(event.physical_keycode)
		if BUTTONS.has(key):
			if key == KEY_R:
				_pending.clear()
			if _pending.size() < 4:
				_pending.append(BUTTONS[key])
			get_viewport().set_input_as_handled()


func _held(arrow: Key, letter: Key) -> int:
	return int(Input.is_physical_key_pressed(arrow) or Input.is_physical_key_pressed(letter))


func _physics_process(_delta: float) -> void:
	if not _in_focus:
		return
	var move := Vector2i(_held(KEY_RIGHT, KEY_D) - _held(KEY_LEFT, KEY_A),
			_held(KEY_DOWN, KEY_S) - _held(KEY_UP, KEY_W))
	var button: String = "" if _pending.is_empty() else _pending.pop_front()
	advance(move, button)
