extends Node2D

# 主人公と宝箱のスプライト、投影影、接地影、斬撃残光を描画する。
# layer=1 と layer=2 の間に配置し、子ノード順序だけで前後を管理する。

const SHEETS_ROOT := "res://Sheets"
const FEET_JSON_PATH := "res://Sheets/feet.json"
const TONE_SHADER_PATH := "res://Stage/tone.gdshader"
const HERO_CLIPS: Array[String] = ["March", "Vigil", "Riposte", "Breakwater"]
const INK_PREFIXES: Array[String] = ["clear", "view", "bold"]
const CHEST_CLIP := "Jade"
const MAX_CACHE_ENTRIES := 12
const SHADE_ALPHA := 0.52
const VIEW_COUNT := 8

class ContactShadows extends Node2D:
	var _chest_on := false
	var _chest_pos := Vector2.ZERO
	var _hero_on := false
	var _hero_pos := Vector2.ZERO
	var _feet: Array[Vector3] = []

	func set_state(chest_on: bool, chest_at: Vector2, hero_on: bool, hero_at: Vector2, foot_marks: Array[Vector3]) -> void:
		if _chest_on == chest_on and _chest_pos == chest_at and _hero_on == hero_on and _hero_pos == hero_at and _feet == foot_marks:
			return
		_chest_on = chest_on
		_chest_pos = chest_at
		_hero_on = hero_on
		_hero_pos = hero_at
		_feet = foot_marks.duplicate()
		queue_redraw()

	func _draw() -> void:
		if _chest_on:
			_draw_ellipse(_chest_pos, 24.0, 8.0, Color(17.0 / 255.0, 15.0 / 255.0, 40.0 / 255.0, 162.0 / 255.0))
		if _hero_on:
			for mark: Vector3 in _feet:
				_draw_ellipse(_hero_pos + Vector2(mark.x, mark.y), 8.0, 3.0, Color(16.0 / 255.0, 16.0 / 255.0, 36.0 / 255.0, 0.68 * maxf(0.13, 1.0 - mark.z * 0.4)))

	func _draw_ellipse(center: Vector2, rx: float, ry: float, color: Color) -> void:
		var cx := roundi(center.x)
		var cy := roundi(center.y)
		var ry2 := ry * ry + 0.5
		for r in range(-roundi(ry), roundi(ry) + 1):
			var span := roundi(rx * sqrt(maxf(0.0, 1.0 - float(r * r) / ry2)))
			draw_rect(Rect2(cx - span, cy + r, span * 2 + 1, 1), color)

var _initialized := false
var _isolated := false
var _manifests: Dictionary = {}
var _feet_data: Dictionary = {}
var _tex_cache: Dictionary = {}
var _cache_order: Array[String] = []
var _reported_errors: Dictionary = {}
var _chest_shade: Sprite2D
var _hero_shade: Sprite2D
var _shadows: ContactShadows
var _chest_sprite: Sprite2D
var _hero_sprite: Sprite2D
var _trail_sprite: Sprite2D
var _tone_material: ShaderMaterial
var _last_tone := -1
var _hero_front := true

func _ready() -> void:
	_ensure_initialized()

func present(state: Dictionary, view_shift: int = 0) -> void:
	_ensure_initialized()
	if state.is_empty():
		_clear_sprites([_hero_sprite, _hero_shade, _trail_sprite, _chest_sprite, _chest_shade])
		_shadows.set_state(false, Vector2.ZERO, false, Vector2.ZERO, [])
		_sync_visibility()
		return
	var hero_pos := (state["pos"] as Vector2).round()
	var clip_name: String = state["act"]
	var hero_view := posmod(int(state["dir"]) + view_shift, VIEW_COUNT)
	var hero_frame := _update_hero(clip_name, hero_view, int(state["frame"]), hero_pos, clampi(int(state.get("ink", 1)), 0, 2), clampi(int(state.get("tone", 0)), 0, 2))
	var hero_ok := hero_frame >= 0
	var foot_marks: Array[Vector3] = _lookup_feet(clip_name, hero_view, hero_frame) if hero_ok else ([] as Array[Vector3])
	if not hero_ok:
		_clear_sprites([_hero_sprite, _hero_shade, _trail_sprite])
	# 撃破直後に番人と報酬を重ねない。敵の消滅が完了してから出現させる。
	var revealed: bool = int(state.life) == 0 and state.phase == "gone"
	var chest_pos := (state.chest as Vector2).round() if revealed else Vector2.ZERO
	var chest_ok := revealed and not _apply_body(_chest_sprite, _chest_shade, CHEST_CLIP, "view", 0, int(state["lid"]), chest_pos).is_empty()
	if not chest_ok:
		_clear_sprites([_chest_sprite, _chest_shade])
	var want_front := (not chest_ok) or (hero_pos.y >= chest_pos.y)
	if _hero_front != want_front:
		_hero_front = want_front
		move_child(_chest_sprite, 3 if want_front else 5)
	_shadows.set_state(chest_ok, chest_pos, hero_ok, hero_pos, foot_marks)
	_sync_visibility()

func observation() -> Dictionary:
	if _hero_sprite == null or not _hero_sprite.visible or _hero_sprite.texture == null:
		return {"view": -1, "frame": -1, "pivot": _hero_sprite.position if _hero_sprite != null else Vector2.ZERO, "file": "", "region": Rect2(), "bake_id": ""}
	var file := _hero_sprite.texture.resource_path
	var region := _hero_sprite.region_rect
	var parsed := _parse_sheet_path(file)
	var meta: Dictionary = _manifests.get(parsed["key"], {})
	var frame_idx := -1
	var pivot := _hero_sprite.position
	var bake_id := ""
	if not meta.is_empty():
		bake_id = meta["bake_id"]
		var cw := float(meta["width"])
		var ch := float(meta["height"])
		var cols: int = meta["columns"]
		var col_f := region.position.x / cw
		var row_f := region.position.y / ch
		var col := roundi(col_f)
		var row := roundi(row_f)
		# 足の実画面位置を辿り、offset や region のずれを pivot に反映する。
		var foot: Vector2 = _hero_sprite.offset + (meta["pivot_px"] as Vector2) - (region.position - Vector2(float(col) * cw, float(row) * ch))
		if _hero_sprite.centered:
			foot -= region.size * 0.5
		pivot = _hero_sprite.position + foot * _hero_sprite.scale
		if is_equal_approx(region.size.x, cw) and is_equal_approx(region.size.y, ch) and is_equal_approx(col_f, float(col)) and is_equal_approx(row_f, float(row)):
			var idx := row * cols + col
			if col >= 0 and col < cols and row >= 0 and row < int(meta["rows"]) and idx >= 0 and idx < int(meta["frames_per_view"]):
				frame_idx = idx
	return {"view": parsed["view"], "frame": frame_idx, "pivot": pivot, "file": file, "region": region, "bake_id": bake_id}

func isolate(value: bool) -> void:
	_ensure_initialized()
	_isolated = value
	_sync_visibility()

func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_chest_shade = _make_sprite("ChestShade", SHADE_ALPHA)
	_hero_shade = _make_sprite("HeroShade", SHADE_ALPHA)
	_shadows = ContactShadows.new()
	_shadows.name = "ContactShadows"
	_shadows.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_shadows)
	_chest_sprite = _make_sprite("ChestSprite", 1.0)
	_hero_sprite = _make_sprite("HeroSprite", 1.0)
	_trail_sprite = _make_sprite("TrailSprite", 1.0)
	var shader: Shader = load(TONE_SHADER_PATH) as Shader if ResourceLoader.exists(TONE_SHADER_PATH) else null
	if shader == null:
		_err("shader:load", "missing or invalid shader %s" % TONE_SHADER_PATH)
	else:
		_tone_material = ShaderMaterial.new()
		_tone_material.shader = shader
		_tone_material.set_shader_parameter("tone", 0)
		_last_tone = 0
		_hero_sprite.material = _tone_material
	for clip_name in HERO_CLIPS:
		_get_manifest(clip_name, "view")
	_get_manifest(CHEST_CLIP, "view")
	var parsed: Variant = _read_json(FEET_JSON_PATH, false)
	if parsed is Dictionary:
		_feet_data = parsed

func _make_sprite(node_name: String, alpha: float) -> Sprite2D:
	var s := Sprite2D.new()
	s.name = node_name
	s.centered = false
	s.region_enabled = true
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.visible = false
	s.modulate = Color(1.0, 1.0, 1.0, alpha)
	add_child(s)
	return s

func _update_hero(clip_name: String, view_idx: int, raw_frame: int, hero_pos: Vector2, ink_mode: int, tone_mode: int) -> int:
	if not HERO_CLIPS.has(clip_name):
		_err("clip:%s" % clip_name, "unknown hero clip %s" % clip_name)
		return -1
	var res := _apply_body(_hero_sprite, _hero_shade, clip_name, INK_PREFIXES[ink_mode], view_idx, raw_frame, hero_pos)
	if res.is_empty():
		return -1
	if _tone_material != null and _last_tone != tone_mode:
		_tone_material.set_shader_parameter("tone", tone_mode)
		_last_tone = tone_mode
	var trail_path := "%s/Riposte/trail%d.png" % [SHEETS_ROOT, view_idx] if clip_name == "Riposte" else ""
	_set_aux(_trail_sprite, trail_path, res["aux"], res["region"], -(res["pivot"] as Vector2), hero_pos)
	return int(res["frame"])

func _apply_body(sprite: Sprite2D, shade: Sprite2D, clip: String, prefix: String, view_idx: int, raw_frame: int, pos: Vector2) -> Dictionary:
	var meta := _get_manifest(clip, prefix)
	if meta.is_empty():
		return {}
	var count: int = meta["frames_per_view"]
	if raw_frame < 0 or raw_frame >= count:
		_err("frame_range:%s:%d" % [clip, raw_frame], "frame %d out of range for %s (0..%d)" % [raw_frame, clip, count - 1])
	var frame_idx := clampi(raw_frame, 0, count - 1)
	var body_tex := _get_texture("%s/%s/%s-%02d.png" % [SHEETS_ROOT, clip, prefix, view_idx], meta, "view-%02d.png" % view_idx)
	if body_tex == null:
		return {}
	_set_sprite(sprite, body_tex, _frame_region(meta, frame_idx), -(meta["pivot_px"] as Vector2), pos)
	# shade/trail は標準 motion.json の格子で検証する。
	var std_meta := _get_manifest(clip, "view") if prefix != "view" else meta
	var aux := std_meta if not std_meta.is_empty() else meta
	var aux_region := _frame_region(aux, frame_idx)
	var aux_pivot: Vector2 = aux["pivot_px"]
	_set_aux(shade, "%s/%s/shade%d.png" % [SHEETS_ROOT, clip, view_idx], aux, aux_region, Vector2(-aux_pivot.x, -roundf(float(aux["height"]) * 0.5)), pos)
	return {"frame": frame_idx, "aux": aux, "region": aux_region, "pivot": aux_pivot}

func _set_sprite(s: Sprite2D, tex: Texture2D, region: Rect2, offset_px: Vector2, pos_px: Vector2) -> void:
	s.texture = tex
	s.region_rect = region
	s.offset = offset_px
	s.position = pos_px

func _set_aux(s: Sprite2D, path: String, meta: Dictionary, region: Rect2, offset_px: Vector2, pos_px: Vector2) -> void:
	var tex := _get_texture(path, meta) if not path.is_empty() else null
	if tex != null:
		_set_sprite(s, tex, region, offset_px, pos_px)
	else:
		s.texture = null

func _clear_sprites(sprites: Array[Sprite2D]) -> void:
	for s in sprites:
		s.texture = null

func _sync_visibility() -> void:
	var extras := not _isolated
	_hero_sprite.visible = _hero_sprite.texture != null
	_hero_shade.visible = extras and _hero_shade.texture != null
	_trail_sprite.visible = extras and _trail_sprite.texture != null
	_chest_sprite.visible = extras and _chest_sprite.texture != null
	_chest_shade.visible = extras and _chest_shade.texture != null
	_shadows.visible = extras and (_chest_sprite.texture != null or _hero_sprite.texture != null)

func _frame_region(meta: Dictionary, frame_idx: int) -> Rect2:
	var cols: int = meta["columns"]
	var cw: int = meta["width"]
	var ch: int = meta["height"]
	return Rect2(float((frame_idx % cols) * cw), float((frame_idx / cols) * ch), float(cw), float(ch))

func _get_manifest(clip_name: String, prefix: String) -> Dictionary:
	var key := "%s/%s" % [clip_name, prefix]
	if not _manifests.has(key):
		var fname := prefix if (clip_name != CHEST_CLIP and prefix != "view") else "motion"
		_manifests[key] = _load_manifest("%s/%s/%s.json" % [SHEETS_ROOT, clip_name, fname])
	return _manifests[key]

func _load_manifest(path: String) -> Dictionary:
	var parsed: Variant = _read_json(path, true)
	if parsed == null:
		return {}
	if not (parsed is Dictionary) or not ((parsed as Dictionary).get("camera") is Dictionary):
		_err("manifest_cam:%s" % path, "invalid manifest or missing camera in %s" % path)
		return {}
	var data: Dictionary = parsed
	var cam: Dictionary = data["camera"]
	var cols := _pos_int(data.get("columns"))
	var rows := _pos_int(data.get("rows"))
	var frames := _pos_int(data.get("frames_per_view"))
	var cw := _pos_int(cam.get("width"))
	var ch := _pos_int(cam.get("height"))
	var bake: Variant = data.get("bake_id")
	if cols <= 0 or rows <= 0 or frames <= 0 or cw <= 0 or ch <= 0 or cols * rows < frames or not (bake is String) or (bake as String).is_empty():
		_err("manifest_fields:%s" % path, "invalid manifest fields in %s" % path)
		return {}
	var pv: Array = cam["pivot_px"] if cam.get("pivot_px") is Array else []
	if pv.size() < 2 or not (pv[0] is int or pv[0] is float) or not (pv[1] is int or pv[1] is float):
		_err("manifest_pivot:%s" % path, "invalid pivot_px in %s" % path)
		return {}
	var pivot_px := Vector2(float(pv[0]), float(pv[1]))
	if not pivot_px.is_finite():
		_err("manifest_pivot_nan:%s" % path, "non-finite pivot_px in %s" % path)
		return {}
	var atlas_files: Dictionary = {}
	if data.get("atlases") is Array:
		for entry: Variant in (data["atlases"] as Array):
			if entry is Dictionary and (entry as Dictionary).get("file") is String:
				atlas_files[String((entry as Dictionary)["file"])] = true
	return {"path": path, "columns": cols, "rows": rows, "frames_per_view": frames, "width": cw, "height": ch, "pivot_px": pivot_px, "bake_id": String(bake), "atlas_files": atlas_files}

func _get_texture(path: String, meta: Dictionary, manifest_file: String = "") -> Texture2D:
	if not manifest_file.is_empty():
		var atlas_files: Dictionary = meta["atlas_files"]
		if not atlas_files.is_empty() and not atlas_files.has(manifest_file):
			_err("atlas_missing:%s" % path, "%s not listed in %s" % [manifest_file, meta["path"]])
			return null
	if _tex_cache.has(path):
		var cached: Texture2D = _tex_cache[path]
		if cached != null:
			var idx := _cache_order.find(path)
			if idx >= 0 and idx < _cache_order.size() - 1:
				_cache_order.remove_at(idx)
				_cache_order.append(path)
		return cached
	var loaded: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	if loaded == null:
		_tex_cache[path] = null
		_err("tex_load:%s" % path, "missing or unloadable texture %s" % path)
		return null
	var exp_w := int(meta["columns"]) * int(meta["width"])
	var exp_h := int(meta["rows"]) * int(meta["height"])
	if loaded.get_width() != exp_w or loaded.get_height() != exp_h:
		_tex_cache[path] = null
		_err("tex_size:%s" % path, "texture size mismatch for %s: got %dx%d expected %dx%d" % [path, loaded.get_width(), loaded.get_height(), exp_w, exp_h])
		return null
	while _cache_order.size() >= MAX_CACHE_ENTRIES:
		_tex_cache.erase(_cache_order.pop_front())
	_tex_cache[path] = loaded
	_cache_order.append(path)
	return loaded

func _lookup_feet(clip_name: String, view_idx: int, frame_idx: int) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var views: Variant = _feet_data.get(clip_name)
	if not (views is Array) or view_idx < 0 or view_idx >= (views as Array).size():
		return result
	var frames: Variant = (views as Array)[view_idx]
	if not (frames is Array) or frame_idx < 0 or frame_idx >= (frames as Array).size():
		return result
	var entry: Variant = (frames as Array)[frame_idx]
	var feet: Variant = (entry as Dictionary).get("feet") if entry is Dictionary else null
	if not (feet is Dictionary):
		return result
	for coord: Variant in (feet as Dictionary).values():
		if coord is Array and (coord as Array).size() >= 3:
			var pt := Vector3(float(coord[0]), float(coord[1]), float(coord[2]))
			if pt.is_finite():
				result.append(pt)
	return result

func _parse_sheet_path(path: String) -> Dictionary:
	var stem := path.get_file().get_basename()
	var dash := stem.rfind("-")
	var prefix := stem.substr(0, dash) if dash > 0 else ""
	var num := stem.substr(dash + 1) if dash > 0 else ""
	var view_idx := num.to_int() if INK_PREFIXES.has(prefix) and num.is_valid_int() else -1
	return {"key": "%s/%s" % [path.get_base_dir().get_file(), prefix] if view_idx >= 0 else "", "view": maxi(view_idx, -1)}

func _read_json(path: String, required: bool) -> Variant:
	if FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(file.get_as_text()) if file != null else null
		if parsed == null:
			_err("json_parse:%s" % path, "failed to read/parse JSON %s" % path)
		return parsed
	if ResourceLoader.exists(path):
		var res := load(path) as JSON
		if res == null:
			_err("json_res:%s" % path, "failed to load JSON resource %s" % path)
		return res.data if res != null else null
	if required:
		_err("json_missing:%s" % path, "missing required file %s" % path)
	return null

func _pos_int(v: Variant) -> int:
	var f := float(v) if (v is int or v is float) else -1.0
	return roundi(f) if is_finite(f) and f > 0.0 and is_equal_approx(f, roundf(f)) else -1

func _err(key: String, msg: String) -> void:
	if not _reported_errors.has(key):
		_reported_errors[key] = true
		push_error("actor.gd: " + msg)
