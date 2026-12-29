extends SceneTree

# 方向・入力・押した長さだけで戦闘を最後まで進める。状態は変更しない。
const STEPS := [
	[84, 0, 0, ""],
	[36, 1, -1, ""],
	[36, 1, 1, ""],
	[40, 1, 0, ""],
	[55, 0, 0, ""],
	[72, 1, 0, "guard"],
	[51, 1, 0, ""],
	[16, 0, 0, ""],
	[54, 0, 0, "attack"],
	[48, 0, 0, ""],
	[88, -1, 0, ""],
	[10, 0, 0, ""],
	[72, -1, 0, "guard"],
	[56, -1, 0, ""],
	[54, 0, 0, "attack"],
	[45, 0, 0, ""],
	[23, -1, 0, ""],
	[146, 0, 0, ""]
]

func _initialize() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	scene.set_physics_process(false)
	await process_frame
	for row in STEPS:
		var direction := Vector2i(row[1], row[2])
		for tick in row[0]:
			scene.advance(direction, row[3] if tick == 0 else "")
	if scene.state.result != "win":
		push_error("盾から反撃、宝箱まで進めない")
		quit(1)
		return
	scene.advance(Vector2i.ZERO, "reset")
	if scene.started or scene.state.result != "play":
		push_error("再開時の状態が不正")
		quit(1)
		return
	for i in 2400:
		scene.advance(Vector2i.RIGHT if i == 0 else Vector2i.ZERO, "")
		if scene.state.result == "lose":
			print("PASS: guard, riposte, treasure, restart and defeat")
			quit(0)
			return
	push_error("防御しない状態で敗北に到達しない")
	quit(1)
