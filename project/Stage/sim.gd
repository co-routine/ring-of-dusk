extends RefCounted
## 「宵の環」の 60Hz 固定シミュレーション本体。描画と入力取得から独立させる。

const Rhythm = preload("res://Stage/rhythm.gd")

const SCREEN_W: float = 640.0
const SCREEN_H: float = 360.0
const HERO_RECT: Rect2 = Rect2(78.0, 175.0, 484.0, 128.0)
const ENEMY_RECT: Rect2 = Rect2(112.0, 190.0, 416.0, 95.0)
const HERO_START: Vector2 = Vector2(180.0, 236.0)
const ENEMY_START: Vector2 = Vector2(396.0, 236.0)
const CORE_OFFSET: Vector2 = Vector2(0.0, -35.0)
const SHIELD_VFX_OFFSET_PX: float = 26.0
const CHEST_VFX_OFFSET: Vector2 = Vector2(0.0, -14.0)
const STRIDE_TO_PX: float = 2.45
const SIN_27: float = 0.45399049973954675
const INV_SQRT2: float = 0.7071067811865476
const COS_HALF_CONE: float = 0.5

const CLIP_FRAMES: Dictionary = {"Vigil": 54, "March": 18, "Riposte": 27, "Breakwater": 36, "Jade": 16}
const INT_SPECS: Dictionary = {
	"hit_frame": [0, 26], "guard_start": [0, 35], "guard_end": [0, 35],
	"ink": [0, 2], "tone": [0, 2], "tempo": [0, 1], "view_shift": [-7, 7],
}
# index = (move.y + 1) * 3 + (move.x + 1) -> dir (0=右, 1=右下, 2=下, 4=左, 6=上)
const DIR_FROM_MOVE: Array = [5, 6, 7, 4, -1, 0, 3, 2, 1]
const DIR_UNITS: Array = [
	Vector2(1.0, 0.0), Vector2(INV_SQRT2, INV_SQRT2), Vector2(0.0, 1.0), Vector2(-INV_SQRT2, INV_SQRT2),
	Vector2(-1.0, 0.0), Vector2(-INV_SQRT2, -INV_SQRT2), Vector2(0.0, -1.0), Vector2(INV_SQRT2, -INV_SQRT2),
]

const EFFECT_MAX_AGE: int = 60
const SETTING_AGE_IDLE: int = 999
const BUFFER_TICKS: int = 20
const WATCH_TICKS: Array = [108, 96]
const OPEN_TICKS: Array = [330, 360]
const REPOSITION_TICKS: int = 72
const REPOSITION_ARC_Y: float = 42.0
const REPOSITION_MIN_DIST: float = 120.0
const REPOSITION_SPAN_X: float = 216.0
const AIM_TICKS: int = 66
const AIM_LOCK_TICK: int = 54
const FIRE_RECOVERY_TICKS: int = 30
const FADE_TICKS: int = 60
const SHOT_SPEED_G: float = 3.2
const SHOT_RADIUS_G: float = 10.0
const SHIELD_RADIUS_G: float = 28.0
const HERO_RADIUS_G: float = 18.0
const SWORD_RANGE_G: float = 82.0
const CHEST_OPEN_RANGE_G: float = 48.0
const SHOT_EXIT_MARGIN: float = 24.0
const MOVE_EPSILON_SQ: float = 0.000001

# 攻撃 27 コマ / 54 tick、防御 36 コマ / 72 tick の強弱版保持表
const RIPOSTE_TEMPO1_RAW: Array = [
	2, 3, 4, 4, 3, 2, 1, 1, 1, 1, 1, 1, 5, 3,
	2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1,
]
const BREAKWATER_TEMPO1_RAW: Array = [
	2, 2, 1, 1, 1, 1, 1, 1, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 2,
	2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1,
]

# 設定値（ゲーム開始前のみ configure で原子的に更新可能）
var _stride_cells: float = 14.25
var _cfg: Dictionary = {"hit_frame": 12, "guard_start": 8, "guard_end": 21, "ink": 1, "tone": 0, "tempo": 1}
var _setting_age: int = SETTING_AGE_IDLE
var _base_t0: Dictionary = {}
var _base_t1: Dictionary = {}
var _custom_holds: Dictionary = {}

# 対戦状態
var _t: int = 0
var _hero_pos: Vector2 = HERO_START
var _facing: int = 0
var _act: String = "Vigil"
var _act_holds: Array[int] = []
var _act_tick: int = 0
var _frame: int = 0
var _hp: int = 3
var _swing_resolved: bool = false
var _buffered_action: String = ""
var _buffer_timer: int = 0
var _enemy_pos: Vector2 = ENEMY_START
var _life: int = 2
var _enemy_phase: String = "watch"
var _enemy_timer: int = 0
var _enemy_charge: float = 0.0
var _aim_dir_g: Vector2 = Vector2(-1.0, 0.0)
var _reposition_tick: int = -1
var _reposition_start: Vector2 = ENEMY_START
var _reposition_target: Vector2 = ENEMY_START
var _shot_pos: Vector2 = ENEMY_START + CORE_OFFSET
var _shot_vel_screen: Vector2 = Vector2.ZERO
var _shot_flying: bool = false
var _chest_pos: Vector2 = ENEMY_START
var _chest_opening: bool = false
var _chest_holds: Array[int] = []
var _chest_tick: int = 0
var _lid: int = 0
var _result: String = "play"
var _effects: Array = []

func _init() -> void:
	for raw_name: Variant in CLIP_FRAMES.keys():
		var cname: String = str(raw_name)
		_base_t0[cname] = Rhythm.uniform_holds(int(CLIP_FRAMES[cname]), 3 if cname == "Jade" else 2)
	_set_base_t1("Riposte", RIPOSTE_TEMPO1_RAW, 54)
	_set_base_t1("Breakwater", BREAKWATER_TEMPO1_RAW, 72)
	_reset_match()

func _set_base_t1(clip_name: String, raw_holds: Array, expected_total: int) -> void:
	var check: Dictionary = Rhythm.validate_holds(raw_holds, int(CLIP_FRAMES[clip_name]), expected_total)
	if bool(check["ok"]):
		_base_t1[clip_name] = check["holds"]
	else:
		push_error("invalid built-in %s tempo1 holds: %s" % [clip_name, str(check["error"])])

## ゲーム開始前（_t == 0）のみ設定を原子的に検証・適用する。
## view_shift は表示配線側へ渡すため範囲検証（-7..7）のみ行う。
func configure(config: Dictionary) -> bool:
	if _t != 0:
		push_error("configure is only allowed before the match starts")
		return false
	for raw_key: Variant in config.keys():
		if typeof(raw_key) != TYPE_STRING:
			push_error("config key must be a String")
			return false
		var key: String = str(raw_key)
		if key != "stride_cells" and key != "holds" and not INT_SPECS.has(key):
			push_error("unknown config key: %s" % key)
			return false

	var next_stride: float = _stride_cells
	if config.has("stride_cells"):
		var raw_stride: Variant = config["stride_cells"]
		if typeof(raw_stride) != TYPE_FLOAT and typeof(raw_stride) != TYPE_INT:
			push_error("config.stride_cells must be numeric")
			return false
		next_stride = float(raw_stride)
		if next_stride <= 0.0 or is_nan(next_stride) or is_inf(next_stride):
			push_error("config.stride_cells must be positive and finite")
			return false

	var next_cfg: Dictionary = _cfg.duplicate()
	for raw_key: Variant in INT_SPECS.keys():
		var k: String = str(raw_key)
		if not config.has(k):
			continue
		var parsed: Dictionary = Rhythm.parse_int(config[k])
		var bounds: Array = INT_SPECS[k] as Array
		var v: int = int(parsed["value"])
		if not bool(parsed["ok"]) or v < int(bounds[0]) or v > int(bounds[1]):
			push_error("invalid config.%s" % k)
			return false
		if k != "view_shift":
			next_cfg[k] = v
	if int(next_cfg["guard_start"]) > int(next_cfg["guard_end"]):
		push_error("invalid guard window")
		return false

	var next_custom: Dictionary = _custom_holds
	if config.has("holds"):
		var check: Dictionary = Rhythm.validate_clip_holds(config["holds"], CLIP_FRAMES)
		if not bool(check["ok"]):
			push_error("invalid config.holds: %s" % str(check["error"]))
			return false
		next_custom = check["clips"] as Dictionary

	_stride_cells = next_stride
	_cfg = next_cfg
	_custom_holds = next_custom
	_enter_act(_act)
	return true

## 固定 60Hz で 1 tick 進める。move は各軸 -1/0/1、button は単発入力文字列。
func step(move: Vector2i, button: String, started := true) -> Dictionary:
	var move_clamped: Vector2i = Vector2i(clampi(move.x, -1, 1), clampi(move.y, -1, 1))
	_t += 1
	if _setting_age < SETTING_AGE_IDLE:
		_setting_age += 1
	_age_effects()
	if button == "reset":
		_reset_match()
		return snapshot()
	if button == "ink" or button == "tone":
		_cfg[button] = (int(_cfg[button]) + 1) % 3
		_setting_age = 0
	elif button == "tempo":
		# 実行中の 1 回 / 周回 / 開封は同じ保持配列のまま完走させ、次回から反映する。
		_cfg["tempo"] = 1 - int(_cfg["tempo"])
		_setting_age = 0
	# 初回操作前は待機演技と外見の比較だけを動かし、照準や被弾の時計を進めない。
	if not started or _result != "play":
		_advance_idle()
		return snapshot()
	# 宝箱の開錠演出中は方向移動と行動入力を止め、その場で待機する。
	if _chest_opening:
		_clear_buffer()
		_advance_idle()
		_update_chest()
		return snapshot()
	_update_hero(move_clamped, button)
	var enemy_transitioned: bool = _check_sword_hit()
	_update_enemy_and_shot(enemy_transitioned)
	_update_chest()
	return snapshot()

## 現在の読み取り専用スナップショットを返す。
func snapshot() -> Dictionary:
	var copied_effects: Array = []
	for raw_ef: Variant in _effects:
		var ef: Dictionary = raw_ef as Dictionary
		copied_effects.append({"kind": str(ef["kind"]), "pos": ef["pos"] as Vector2, "age": int(ef["age"]), "dir": int(ef["dir"])})
	return {
		"t": _t, "pos": _hero_pos, "dir": _facing, "act": _act, "frame": _frame,
		"hp": _hp, "enemy": _enemy_pos, "life": _life, "phase": _enemy_phase,
		"charge": _enemy_charge, "shot": _shot_pos, "flying": _shot_flying,
		"chest": _chest_pos, "lid": _lid, "result": _result, "effects": copied_effects,
		"ink": int(_cfg["ink"]), "tone": int(_cfg["tone"]), "tempo": int(_cfg["tempo"]),
		"setting_age": _setting_age, "act_tick": _act_tick, "vulnerable": _enemy_phase == "open",
		"active": _is_sword_active() or _is_guard_active(), "holds": Rhythm.copy_ints(_act_holds),
	}

func _reset_match() -> void:
	_t = 0
	_setting_age = SETTING_AGE_IDLE
	_hero_pos = HERO_START
	_facing = 0
	_hp = 3
	_swing_resolved = false
	_clear_buffer()
	_enter_act("Vigil")
	_enemy_pos = ENEMY_START
	_life = 2
	_set_phase("watch")
	_aim_dir_g = Vector2(-1.0, 0.0)
	_reposition_tick = -1
	_reposition_start = ENEMY_START
	_reposition_target = ENEMY_START
	_shot_pos = ENEMY_START + CORE_OFFSET
	_shot_vel_screen = Vector2.ZERO
	_shot_flying = false
	_chest_pos = ENEMY_START
	_chest_opening = false
	_chest_holds.clear()
	_chest_tick = 0
	_lid = 0
	_result = "play"
	_effects.clear()

func _clear_buffer() -> void:
	_buffered_action = ""
	_buffer_timer = 0

func _set_phase(next_phase: String) -> void:
	_enemy_phase = next_phase
	_enemy_timer = 0
	_enemy_charge = 0.0

func _finish_match(outcome: String) -> void:
	_result = outcome
	_clear_buffer()
	_enter_act("Vigil")

func _resolve_holds(clip_name: String) -> Array[int]:
	var chosen: Variant = _base_t0.get(clip_name, _base_t0["Vigil"])
	if int(_cfg["tempo"]) == 1:
		if _custom_holds.has(clip_name):
			chosen = _custom_holds[clip_name]
		elif _base_t1.has(clip_name):
			chosen = _base_t1[clip_name]
	return Rhythm.copy_ints(chosen as Array)

func _enter_act(clip_name: String) -> void:
	_act = clip_name
	_act_tick = 0
	_frame = 0
	_act_holds = _resolve_holds(clip_name)

func _advance_loop_tick() -> void:
	_act_tick += 1
	if _act_tick >= Rhythm.total_ticks(_act_holds):
		_act_tick = 0
		_act_holds = _resolve_holds(_act)
	_frame = Rhythm.sample_tick(_act_holds, _act_tick, true)

func _age_effects() -> void:
	var kept: Array = []
	for raw_ef: Variant in _effects:
		var ef: Dictionary = raw_ef as Dictionary
		var next_age: int = int(ef["age"]) + 1
		if next_age < EFFECT_MAX_AGE:
			ef["age"] = next_age
			kept.append(ef)
	_effects = kept

func _spawn_effect(kind: String, vfx_pos: Vector2, vfx_dir: int) -> void:
	_effects.append({"kind": kind, "pos": vfx_pos, "age": 0, "dir": vfx_dir})

func _advance_idle() -> void:
	if _act != "Vigil":
		_enter_act("Vigil")
	else:
		_advance_loop_tick()

func _update_hero(move_vec: Vector2i, button: String) -> void:
	var is_action_btn: bool = button == "attack" or button == "guard"
	if _buffer_timer > 0:
		_buffer_timer -= 1
		if _buffer_timer <= 0:
			_buffered_action = ""
	# 攻撃・防御中は向きと保持配列を固定し、追加入力のみ短時間予約する。
	if _act == "Riposte" or _act == "Breakwater":
		if is_action_btn:
			_buffered_action = button
			_buffer_timer = BUFFER_TICKS
		_act_tick += 1
		if _act_tick >= Rhythm.total_ticks(_act_holds):
			var next_btn: String = button if is_action_btn else _buffered_action
			_clear_buffer()
			if next_btn == "attack" or next_btn == "guard":
				_start_action(next_btn, move_vec)
			else:
				_update_locomotion(move_vec)
		else:
			_frame = Rhythm.sample_tick(_act_holds, _act_tick, false)
		return
	if is_action_btn:
		_clear_buffer()
		_start_action(button, move_vec)
		return
	_update_locomotion(move_vec)

func _start_action(action_btn: String, move_vec: Vector2i) -> void:
	if move_vec != Vector2i.ZERO:
		_facing = _dir_from_move(move_vec)
	_enter_act("Riposte" if action_btn == "attack" else "Breakwater")
	_swing_resolved = false

func _update_locomotion(move_vec: Vector2i) -> void:
	if move_vec == Vector2i.ZERO:
		_advance_idle()
		return
	_facing = _dir_from_move(move_vec)
	var unit_g: Vector2 = _dir_unit_ground(_facing)
	var probe_pos: Vector2 = _clamp_hero_pos(_hero_pos + Vector2(unit_g.x, unit_g.y * SIN_27))
	if _hero_pos.distance_squared_to(probe_pos) <= MOVE_EPSILON_SQ:
		_advance_idle()
		return
	if _act != "March":
		_enter_act("March")
		_apply_march_step(unit_g)
		return
	_advance_loop_tick()
	# コマの先頭 tick のみ一律歩幅で進め、不均一な保持でも足滑りを防ぐ。
	if Rhythm.is_frame_start(_act_holds, _act_tick, true):
		_apply_march_step(unit_g)

func _apply_march_step(unit_g: Vector2) -> void:
	var step_g: float = (_stride_cells * STRIDE_TO_PX) / float(CLIP_FRAMES["March"])
	_hero_pos = _clamp_hero_pos(_hero_pos + Vector2(unit_g.x * step_g, unit_g.y * step_g * SIN_27))

func _check_sword_hit() -> bool:
	if _act != "Riposte" or _swing_resolved or not _is_sword_active():
		return false
	if _enemy_phase == "fade" or _enemy_phase == "gone":
		return false
	var to_enemy_g: Vector2 = _screen_to_ground(_enemy_pos - _hero_pos)
	var dist_g: float = to_enemy_g.length()
	if dist_g > SWORD_RANGE_G or dist_g <= 0.001 or _dir_unit_ground(_facing).dot(to_enemy_g / dist_g) < COS_HALF_CONE:
		return false
	_swing_resolved = true
	var hit_vfx_pos: Vector2 = _enemy_pos + CORE_OFFSET
	if _enemy_phase != "open":
		_spawn_effect("armor", hit_vfx_pos, _facing)
		return false
	_life = maxi(_life - 1, 0)
	_spawn_effect("hit", hit_vfx_pos, _facing)
	if _life == 0:
		_chest_pos = _enemy_pos
		_set_phase("fade")
		_shot_flying = false
		_spawn_effect("death", hit_vfx_pos, _facing)
		return true
	_set_phase("watch")
	_reposition_tick = 0
	_reposition_start = _enemy_pos
	var side: float = -1.0 if _enemy_pos.x >= _hero_pos.x else 1.0
	var target_x: float = clampf(_hero_pos.x + side * REPOSITION_SPAN_X, ENEMY_RECT.position.x, ENEMY_RECT.end.x)
	if absf(target_x - _hero_pos.x) < REPOSITION_MIN_DIST:
		target_x = clampf(_hero_pos.x - side * REPOSITION_SPAN_X, ENEMY_RECT.position.x, ENEMY_RECT.end.x)
	_reposition_target = Vector2(target_x, clampf(_hero_pos.y, ENEMY_RECT.position.y, ENEMY_RECT.end.y))
	return true

func _update_enemy_and_shot(skip_phase_tick: bool) -> void:
	var blocked_this_tick: bool = _advance_shot() if _shot_flying else false
	if _result != "play" or skip_phase_tick or blocked_this_tick:
		return
	_enemy_charge = 0.0
	match _enemy_phase:
		"watch":
			if _reposition_tick >= 0:
				_reposition_tick += 1
				var u: float = clampf(float(_reposition_tick) / float(REPOSITION_TICKS), 0.0, 1.0)
				var base_pos: Vector2 = _reposition_start.lerp(_reposition_target, u * u * (3.0 - 2.0 * u))
				_enemy_pos = Vector2(base_pos.x, maxf(HERO_RECT.position.y, base_pos.y - sin(u * PI) * REPOSITION_ARC_Y))
				if _reposition_tick >= REPOSITION_TICKS:
					_enemy_pos = _reposition_target
					_reposition_tick = -1
			_enemy_timer += 1
			if _reposition_tick < 0 and _enemy_timer >= int(WATCH_TICKS[1 if _life >= 2 else 0]):
				_set_phase("aim")
		"aim":
			_enemy_timer += 1
			_enemy_charge = clampf(float(_enemy_timer) / float(AIM_TICKS), 0.0, 1.0)
			if _enemy_timer == AIM_LOCK_TICK:
				var aim_vec_g: Vector2 = _screen_to_ground(_hero_pos - _enemy_pos)
				_aim_dir_g = aim_vec_g.normalized() if aim_vec_g.length_squared() > 0.0001 else Vector2(-1.0 if _enemy_pos.x >= SCREEN_W * 0.5 else 1.0, 0.0)
			if _enemy_timer >= AIM_TICKS:
				_shot_pos = _enemy_pos + CORE_OFFSET
				_shot_vel_screen = Vector2(_aim_dir_g.x * SHOT_SPEED_G, _aim_dir_g.y * SHOT_SPEED_G * SIN_27)
				_shot_flying = true
				_set_phase("fire")
		"fire", "open", "fade":
			if _enemy_phase == "fire" and _shot_flying:
				return
			_enemy_timer += 1
			var limit: int = FIRE_RECOVERY_TICKS if _enemy_phase == "fire" else (FADE_TICKS if _enemy_phase == "fade" else int(OPEN_TICKS[1 if _life >= 2 else 0]))
			if _enemy_timer >= limit:
				_set_phase("gone" if _enemy_phase == "fade" else "watch")

func _advance_shot() -> bool:
	_shot_pos += _shot_vel_screen
	var to_shot_g: Vector2 = _screen_to_ground(_shot_pos - CORE_OFFSET - _hero_pos)
	var dist_g: float = to_shot_g.length()
	var face_g: Vector2 = _dir_unit_ground(_facing)
	var shot_dir_g: Vector2 = _screen_to_ground(_shot_vel_screen).normalized()
	# 正面からの有効な盾受けを被弾判定より先に処理する。
	if _is_guard_active() and dist_g <= SHIELD_RADIUS_G + SHOT_RADIUS_G:
		if (dist_g <= 0.001 or face_g.dot(to_shot_g / dist_g) >= COS_HALF_CONE) and face_g.dot(shot_dir_g) <= -COS_HALF_CONE:
			_shot_flying = false
			_set_phase("open")
			var shield_dir: Vector2 = Vector2(face_g.x, face_g.y * SIN_27).normalized()
			_spawn_effect("block", _hero_pos + CORE_OFFSET + shield_dir * SHIELD_VFX_OFFSET_PX, _facing)
			return true
	if dist_g <= HERO_RADIUS_G + SHOT_RADIUS_G:
		_shot_flying = false
		_hp = maxi(_hp - 1, 0)
		_spawn_effect("hurt", _hero_pos + CORE_OFFSET, _facing)
		if _hp == 0:
			_finish_match("lose")
		return false
	if _shot_pos.x < -SHOT_EXIT_MARGIN or _shot_pos.x > SCREEN_W + SHOT_EXIT_MARGIN or _shot_pos.y < -SHOT_EXIT_MARGIN or _shot_pos.y > SCREEN_H + SHOT_EXIT_MARGIN:
		_shot_flying = false
		_spawn_effect("miss", Vector2(clampf(_shot_pos.x, 8.0, SCREEN_W - 8.0), clampf(_shot_pos.y, 46.0, SCREEN_H - 8.0)), _facing)
	return false

func _update_chest() -> void:
	if _life > 0 or _enemy_phase != "gone" or _result != "play":
		return
	if not _chest_opening:
		if _screen_to_ground(_hero_pos - _chest_pos).length() <= CHEST_OPEN_RANGE_G:
			_chest_opening = true
			_chest_tick = 0
			_chest_holds = _resolve_holds("Jade")
			_lid = Rhythm.sample_tick(_chest_holds, 0, false)
			_clear_buffer()
			if _act != "Vigil":
				_enter_act("Vigil")
		return
	_chest_tick += 1
	_lid = Rhythm.sample_tick(_chest_holds, _chest_tick, false)
	if _lid == int(CLIP_FRAMES["Jade"]) - 1:
		_finish_match("win")
		_spawn_effect("loot", _chest_pos + CHEST_VFX_OFFSET, _facing)

func _is_sword_active() -> bool:
	var max_f: int = int(CLIP_FRAMES["Riposte"]) - 1
	var hf: int = int(_cfg["hit_frame"])
	return _act == "Riposte" and _frame >= clampi(hf - 1, 0, max_f) and _frame <= clampi(hf + 1, 0, max_f)

func _is_guard_active() -> bool:
	return _act == "Breakwater" and _frame >= int(_cfg["guard_start"]) and _frame <= int(_cfg["guard_end"])

func _clamp_hero_pos(raw_pos: Vector2) -> Vector2:
	return Vector2(clampf(raw_pos.x, HERO_RECT.position.x, HERO_RECT.end.x), clampf(raw_pos.y, HERO_RECT.position.y, HERO_RECT.end.y))

func _screen_to_ground(screen_delta: Vector2) -> Vector2:
	return Vector2(screen_delta.x, screen_delta.y / SIN_27)

func _dir_from_move(move_vec: Vector2i) -> int:
	return int(DIR_FROM_MOVE[(move_vec.y + 1) * 3 + (move_vec.x + 1)])

func _dir_unit_ground(facing_dir: int) -> Vector2:
	return DIR_UNITS[posmod(facing_dir, 8)] as Vector2
