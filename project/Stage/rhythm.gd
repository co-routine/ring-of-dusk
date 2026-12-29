extends RefCounted
## 時間サンプリングと保持 tick 配列の検証・変換を行う純粋関数群。

const MIN_HOLD: int = 1
const MAX_HOLD: int = 120
const MAX_TOTAL_TICKS: int = 4096
const MAX_SAFE_INT_FLOAT: float = 9007199254740992.0

static func _fail_holds(msg: String) -> Dictionary:
	var empty_holds: Array[int] = []
	return {"ok": false, "error": msg, "holds": empty_holds, "total": 0}

## int または有限な整数値の float を整数として解釈する。
static func parse_int(raw_val: Variant) -> Dictionary:
	var t: int = typeof(raw_val)
	if t == TYPE_INT:
		return {"ok": true, "value": int(raw_val)}
	if t == TYPE_FLOAT:
		var f: float = float(raw_val)
		if not is_nan(f) and not is_inf(f) and floor(f) == f and absf(f) <= MAX_SAFE_INT_FLOAT:
			return {"ok": true, "value": int(f)}
	return {"ok": false, "value": 0}

## 整数配列の独立コピーを返す。
static func copy_ints(raw_arr: Array) -> Array[int]:
	var out: Array[int] = []
	for elem: Variant in raw_arr:
		out.append(int(elem))
	return out

## 各コマの保持 tick 配列を検証し、1..120 かつ合計 4096 以下の Array[int] へ正規化する。
static func validate_holds(raw_holds: Variant, expected_frames: int, expected_total: int = -1) -> Dictionary:
	if expected_frames <= 0 or typeof(raw_holds) != TYPE_ARRAY:
		return _fail_holds("holds must be an Array with positive expected_frames")
	var raw_arr: Array = raw_holds as Array
	if raw_arr.size() != expected_frames:
		return _fail_holds("holds length mismatch: %d != %d" % [raw_arr.size(), expected_frames])
	var normalized: Array[int] = []
	var sum_ticks: int = 0
	for i: int in range(raw_arr.size()):
		var parsed: Dictionary = parse_int(raw_arr[i])
		var hold_val: int = int(parsed["value"])
		if not bool(parsed["ok"]) or hold_val < MIN_HOLD or hold_val > MAX_HOLD:
			return _fail_holds("holds[%d] must be an integer in %d..%d" % [i, MIN_HOLD, MAX_HOLD])
		sum_ticks += hold_val
		if sum_ticks > MAX_TOTAL_TICKS:
			return _fail_holds("holds total exceeds %d" % MAX_TOTAL_TICKS)
		normalized.append(hold_val)
	if expected_total > 0 and sum_ticks != expected_total:
		return _fail_holds("holds total mismatch: %d != %d" % [sum_ticks, expected_total])
	return {"ok": true, "error": "", "holds": normalized, "total": sum_ticks}

## クリップ名をキーに持つ holds 辞書をまとめて検証する。
static func validate_clip_holds(raw_map: Variant, frame_counts: Dictionary, expected_totals: Dictionary = {}) -> Dictionary:
	if typeof(raw_map) != TYPE_DICTIONARY:
		return {"ok": false, "error": "config.holds must be a Dictionary", "clips": {}}
	var map_dict: Dictionary = raw_map as Dictionary
	var out_clips: Dictionary = {}
	for raw_key: Variant in map_dict.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "config.holds key must be a String", "clips": {}}
		var clip_name: String = str(raw_key)
		if not frame_counts.has(clip_name):
			return {"ok": false, "error": "unknown clip: %s" % clip_name, "clips": {}}
		var check: Dictionary = validate_holds(
			map_dict[raw_key],
			int(frame_counts[clip_name]),
			int(expected_totals.get(clip_name, -1))
		)
		if not bool(check["ok"]):
			return {"ok": false, "error": "%s: %s" % [clip_name, str(check["error"])], "clips": {}}
		out_clips[clip_name] = check["holds"]
	return {"ok": true, "error": "", "clips": out_clips}

## 全コマを同じ tick 数で保持する標準配列を作る。
static func uniform_holds(frame_count: int, ticks_per_frame: int) -> Array[int]:
	var out: Array[int] = []
	if frame_count <= 0 or ticks_per_frame < MIN_HOLD or ticks_per_frame > MAX_HOLD:
		push_error("uniform_holds received invalid arguments")
		return out
	for _i: int in range(frame_count):
		out.append(ticks_per_frame)
	return out

## 保持配列の合計 tick 数を返す。不正な値があれば 0 を返す。
static func total_ticks(holds: Array[int]) -> int:
	var sum_ticks: int = 0
	for h: int in holds:
		if h <= 0:
			return 0
		sum_ticks += h
	return sum_ticks

## 0 始まりの実 tick を、保持配列に対応する 0 始まりの元コマ番号へ変換する。
static func sample_tick(holds: Array[int], act_tick: int, loop: bool) -> int:
	var sum_ticks: int = total_ticks(holds)
	if sum_ticks <= 0:
		push_error("sample_tick received invalid holds array")
		return -1
	var local_tick: int = posmod(act_tick, sum_ticks) if loop else clampi(act_tick, 0, sum_ticks - 1)
	var acc: int = 0
	for i: int in range(holds.size()):
		if local_tick < acc + holds[i]:
			return i
		acc += holds[i]
	return holds.size() - 1

## 指定 tick がそのコマの先頭 tick かどうかを返す。非ループの終端保持中は false。
static func is_frame_start(holds: Array[int], act_tick: int, loop: bool) -> bool:
	var sum_ticks: int = total_ticks(holds)
	if sum_ticks <= 0:
		push_error("is_frame_start received invalid holds array")
		return false
	if not loop and (act_tick < 0 or act_tick >= sum_ticks):
		return false
	var local_tick: int = posmod(act_tick, sum_ticks) if loop else act_tick
	var acc: int = 0
	for h: int in holds:
		if local_tick == acc:
			return true
		if local_tick < acc + h:
			return false
		acc += h
	return false
