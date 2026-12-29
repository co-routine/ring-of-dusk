extends Node2D
# 宵の環 舞台担当。背景・番人・予告・手応え・HUD を組み込み描画だけで描く。
# layer: 0=固定背景 1=奥(揺らめき・番人・足元の予告) 2=手前エフェクト 3=HUD
# 時間源は state.t のみ。乱数は整数ハッシュで、同じ入力なら同じ絵になる。
# state は読むだけ。主人公と宝箱は描かない。
# 見た目の履歴は state を受け取った時にだけ進める。_draw は何度呼ばれても同じ絵を返す。

const C_INK: Color = Color("12081a")
const C_RED: Color = Color("c22a3c")
const C_GOLD: Color = Color("f0b848")
const C_PALE: Color = Color("ffe9a8")
const C_HOT: Color = Color("ff5a3a")
const C_ICE: Color = Color("9fe8f5")
const C_FLAG: Color = Color("7a3358")
const C_NIGHT: Color = Color("080a1e")
# 番人の面色。明・中・影の三階調と真鍮、逆光の縁。暖色の最高輝度は目と紋章と弾に残す。
const G_LIT: Color = Color("c9564c")
const G_MID: Color = Color("8f2f44")
const G_SHADE: Color = Color("561c3a")
const G_DEEP: Color = Color("2a1232")
const G_BRASS: Color = Color("c4903e")
const G_BRASS_LIT: Color = Color("f4d080")
const G_BRASS_DARK: Color = Color("7c5232")
const G_RIM: Color = Color("ffb884")

const MOON: Vector2 = Vector2(452, 74)
const SUN: Vector2 = Vector2(176, 102)
const LAMPS: Array[Vector2] = [Vector2(60, 118), Vector2(580, 118), Vector2(225, 312), Vector2(415, 312)]

# 3x5 の自前字形。既定フォントに頼らず nearest でも崩れない。
const GLYPHS: Dictionary = {
	"A": "010101111101101", "B": "110101110101110", "C": "011100100100011",
	"D": "110101101101110", "E": "111100110100111", "F": "111100110100100",
	"G": "011100101101011", "H": "101101111101101", "I": "111010010010111",
	"K": "101101110101101", "L": "100100100100111", "M": "101111111101101",
	"N": "110101101101101", "O": "010101101101010", "P": "110101110100100",
	"R": "110101110101101", "S": "011100010001110", "T": "111010010010010",
	"U": "101101101101111", "V": "101101101101010", "W": "101101111111101",
	"X": "101101010101101", "Y": "101101010010010", "Z": "111001010100111",
	"1": "010110010010111", "2": "110001010100111", "3": "110001010001110",
}
const INK_NAMES: Array[String] = ["INK OFF", "INK BLACK", "INK BLUE"]
const TONE_NAMES: Array[String] = ["TONE ORIGINAL", "TONE VERMILION", "TONE ICE"]
const TEMPO_NAMES: Array[String] = ["TEMPO EVEN", "TEMPO SNAP"]
const TONE_SWATCH: Array[Color] = [Color("c9cde0"), Color("f08a3c"), Color("8fd8f5")]

var layer: int = 0:
	set(value):
		layer = value
		_sync_backdrop()
var state: Dictionary = {}:
	set(value):
		state = value
		_advance()

var _backdrop: Node2D = null
# state の写し
var _t: int = 0
var _pos: Vector2 = Vector2(320, 240)
var _hp: int = 3
var _enemy: Vector2 = Vector2(430, 215)
var _life: int = 2
var _phase: String = "watch"
var _charge: float = 0.0
var _shot: Vector2 = Vector2.ZERO
var _flying: bool = false
var _result: String = "play"
var _fx: Array = []
var _ink: int = 0
var _tone: int = 0
var _tempo: int = 0
var _set_age: int = 999
var _wait: bool = false
# tick 間の見た目だけの追跡(ロジックには関与しない)。_advance だけが書き換える。
var _last_t: int = -1
var _fresh: bool = true
var _steps: int = 0
var _phase_prev: String = ""
var _phase_t0: int = 0
var _wing: float = -0.2
var _gap: float = 0.0
var _flash: float = 0.0
var _alpha: float = 1.0
var _burst: float = 0.0
var _trail: Array[Vector2] = []
var _hp_prev: int = -1
var _hp_t: int = -999
var _res_prev: String = ""
var _res_t0: int = 0
var _set_prev: Array[int] = [-1, -1, -1]
var _changed: int = -1


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sync_backdrop()


func _sync_backdrop() -> void:
	# layer 0 の絵は子ノードが一度だけ描く。親が毎コマ再描画されても描き直さない。
	if not is_inside_tree():
		return
	if layer == 0 and _backdrop == null:
		_backdrop = Backdrop.new()
		_backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_backdrop)
	elif layer != 0 and _backdrop != null:
		_backdrop.queue_free()
		_backdrop = null


func _draw() -> void:
	# 描くだけ。履歴には触れないので、同じ state を何度描いても同じ絵になる。
	match layer:
		1:
			_paint_depth()
		2:
			_paint_fx()
		3:
			_paint_hud()


func _advance() -> void:
	# state を受け取るたびに一度だけ、自分の層が使う履歴を進める。
	# 進み幅は t の差で決めるので、同じ t の再代入や t が止まった間は進まない。
	if layer == 0:
		return
	_read()
	match layer:
		1:
			_advance_depth()
		2:
			_advance_fx()
		3:
			_advance_hud()
	_last_t = _t


func _advance_depth() -> void:
	# 相の切り替わり時刻と、翼・胸板の追従
	if _fresh or _phase != _phase_prev:
		_phase_t0 = _t
		_phase_prev = _phase
	var tf: float = float(_t)
	var wing_to: float = -0.2 + sin(tf * 0.13) * 0.2
	var gap_to: float = 0.0
	match _phase:
		"aim":
			wing_to = -0.95 + sin(tf * 0.9) * 0.03
		"fire":
			wing_to = 0.12
		"open":
			wing_to = 0.75 + sin(tf * 0.05) * 0.05
			gap_to = 1.0
		"fade":
			wing_to = 0.9
			gap_to = 1.0
	if _fresh:
		_wing = wing_to
		_gap = gap_to
	for _n in range(_steps):
		_wing = lerpf(_wing, wing_to, 0.22)
		_gap = lerpf(_gap, gap_to, 0.25)


func _advance_fx() -> void:
	# 光弾の軌跡
	if _flying:
		if _fresh:
			_trail.clear()
		if _steps > 0 or _trail.is_empty():
			_trail.push_front(_shot)
			if _trail.size() > 7:
				_trail.resize(7)
	else:
		_trail.clear()


func _advance_hud() -> void:
	# 盾を失った時刻
	if _fresh or _hp_prev < 0:
		_hp_prev = _hp
		_hp_t = -999
	elif _hp != _hp_prev:
		if _hp < _hp_prev:
			_hp_t = _t
		_hp_prev = _hp
	# 直前に変わった設定
	if _fresh:
		_set_prev = [-1, -1, -1]
		_changed = -1
	var now: Array[int] = [_ink, _tone, _tempo]
	for i in range(3):
		if _set_prev[i] >= 0 and _set_prev[i] != now[i]:
			_changed = i
		_set_prev[i] = now[i]
	# 結果が出た時刻
	if _fresh or _result != _res_prev:
		_res_t0 = _t
		_res_prev = _result


# ---- state の安全な読み出し ----

static func _gi(d: Dictionary, key: String, fb: int) -> int:
	var v: Variant = d.get(key, fb)
	if v is bool:
		return 1 if v else 0
	if v is int or v is float:
		return int(v)
	return fb


static func _gf(d: Dictionary, key: String, fb: float) -> float:
	var v: Variant = d.get(key, fb)
	if v is int or v is float:
		return float(v)
	return fb


static func _gs(d: Dictionary, key: String, fb: String) -> String:
	var v: Variant = d.get(key, fb)
	if v is String or v is StringName:
		return str(v)
	return fb


static func _gv(d: Dictionary, key: String, fb: Vector2) -> Vector2:
	var v: Variant = d.get(key, fb)
	if v is Vector2:
		var out: Vector2 = v
		return out
	if v is Vector2i:
		var vi: Vector2i = v
		return Vector2(vi)
	return fb


func _read() -> void:
	_t = _gi(state, "t", 0)
	_pos = _gv(state, "pos", Vector2(320, 240))
	_hp = clampi(_gi(state, "hp", 3), 0, 3)
	_enemy = _gv(state, "enemy", Vector2(430, 215))
	_life = clampi(_gi(state, "life", 2), 0, 2)
	_phase = _gs(state, "phase", "watch")
	_charge = clampf(_gf(state, "charge", 0.0), 0.0, 1.0)
	_shot = _gv(state, "shot", Vector2.ZERO)
	_flying = _gi(state, "flying", 0) != 0
	_result = _gs(state, "result", "play")
	_ink = clampi(_gi(state, "ink", 0), 0, 2)
	_tone = clampi(_gi(state, "tone", 0), 0, 2)
	_tempo = clampi(_gi(state, "tempo", 0), 0, 1)
	_set_age = _gi(state, "setting_age", 999)
	# 古い state に無ければ待機なしとして扱う
	_wait = _gi(state, "ready_to_play", 0) != 0
	var list: Variant = state.get("effects", null)
	if list is Array:
		_fx = list
	else:
		_fx = []
	_fresh = _last_t < 0 or _t < _last_t
	_steps = 0 if _fresh else mini(_t - _last_t, 12)


static func _h(n: int) -> float:
	var x: int = (n * 374761393 + 668265263) & 0x7fffffff
	x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff
	x = x ^ (x >> 16)
	return float(x & 0xffff) / 65535.0


static func _q(a: int, b: int) -> int:
	# 整数の切り捨て除算(警告を出さない形)
	return int(floor(float(a) / float(b)))


# ---- 描画の小道具 ----

func _oval(c: Vector2, rx: float, ry: float, col: Color) -> void:
	draw_set_transform(c, 0.0, Vector2(1.0, ry / maxf(rx, 0.01)))
	draw_circle(Vector2.ZERO, rx, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _ring_flat(c: Vector2, r: float, squash: float, col: Color, w: float) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	for i in range(33):
		var a: float = float(i) * TAU / 32.0
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * squash))
	draw_polyline(pts, col, w)


func _poly(pts: PackedVector2Array, fill: Color, edge: Color) -> void:
	draw_colored_polygon(pts, fill)
	if edge.a > 0.01:
		var loop: PackedVector2Array = pts.duplicate()
		loop.append(pts[0])
		draw_polyline(loop, edge, 2.0)


func _face(pts: PackedVector2Array, col: Color) -> void:
	# 番人の面。頂点を整数に寄せ、潰れた形は描かない。
	var n: int = pts.size()
	var area: float = 0.0
	for i in range(n):
		pts[i] = pts[i].round()
	for i in range(n):
		area += pts[i].cross(pts[(i + 1) % n])
	if absf(area) < 6.0:
		return
	draw_colored_polygon(pts, _tint(col))


func _shard(p: Vector2, size: float, rot: float, col: Color, edge: Color) -> void:
	var s: float = maxf(size, 2.0)
	var a: Vector2 = p + Vector2(cos(rot), sin(rot)) * s
	var b: Vector2 = p + Vector2(cos(rot + 2.5), sin(rot + 2.5)) * (s * 0.6)
	var c: Vector2 = p + Vector2(cos(rot - 2.5), sin(rot - 2.5)) * (s * 0.6)
	_poly(PackedVector2Array([a, b, c]), col, edge)


func _glint(p: Vector2, r: float, col: Color) -> void:
	if r < 1.0:
		return
	var q: Vector2 = p.round() + Vector2(0.5, 0.5)
	draw_line(q - Vector2(r, 0), q + Vector2(r, 0), col, 1.0)
	draw_line(q - Vector2(0, r), q + Vector2(0, r), col, 1.0)
	var k: float = r * 0.35
	draw_line(q - Vector2(k, k), q + Vector2(k, k), Color(col, col.a * 0.7), 1.0)
	draw_line(q - Vector2(k, -k), q + Vector2(k, -k), Color(col, col.a * 0.7), 1.0)
	draw_rect(Rect2(q - Vector2(1.5, 1.5), Vector2(3, 3)), col)


func _fly(p: Vector2, ang: float, speed: float, age: float, grav: float) -> Vector2:
	var dist: float = speed * 14.0 * (1.0 - exp(-age * 0.09))
	return p + Vector2(cos(ang), sin(ang)) * dist + Vector2(0.0, grav * age * age)


func _text(s: String, x: float, y: float, k: float, col: Color) -> void:
	var cx: float = x
	for i in range(s.length()):
		var g: String = str(GLYPHS.get(s[i], ""))
		if g.length() == 15:
			for r in range(5):
				for q in range(3):
					if g[r * 3 + q] == "1":
						draw_rect(Rect2(cx + float(q) * k, y + float(r) * k, k, k), col)
		cx += 4.0 * k


func _text_w(s: String, k: float) -> float:
	return float(s.length()) * 4.0 * k - k


# ==== layer 1: 奥。揺らめき、番人、足元の予告 ====

func _paint_depth() -> void:
	_ambience()
	_flash = 0.0
	for e in _fx:
		if e is Dictionary:
			var d: Dictionary = e
			var kind: String = _gs(d, "kind", "")
			var age: int = _gi(d, "age", 99)
			if kind == "hit" and age < 6:
				_flash = maxf(_flash, 1.0 - float(age) / 6.0)
			elif kind == "armor" and age < 4:
				_flash = maxf(_flash, 0.35)
	# 光弾の床映り。主人公より奥の層なので足元を隠さない。
	if _flying:
		_oval(_shot + Vector2(0, 30), 13.0, 3.0, Color(C_HOT, 0.14))
		_oval(_shot + Vector2(0, 30), 6.0, 1.5, Color(C_PALE, 0.2))
	_guardian()


func _ambience() -> void:
	var tf: float = float(_t)
	# 夕日の前を流れる薄雲と、陽のゆらぎ
	for i in range(5):
		var hx: float = _h(i * 7 + 11)
		var cx: float = fmod(hx * 700.0 + tf * (0.03 + _h(i * 7 + 12) * 0.03), 760.0) - 90.0
		var cy: float = 97.0 + float(i) * 3.5
		var cw: float = 54.0 + hx * 60.0
		# 柱と垂れ幕より奥なので、柱の内側だけに切り詰める
		var x0: float = maxf(floor(cx), 56.0)
		var x1: float = minf(floor(cx) + floor(cw), 584.0)
		if x1 - x0 >= 4.0:
			draw_rect(Rect2(x0, cy, x1 - x0, 2.0), Color(0.93, 0.72, 0.62, 0.26))
			draw_rect(Rect2(x0 + 2.0, cy - 1.0, floor((x1 - x0) * 0.5), 1.0), Color(1.0, 0.86, 0.7, 0.22))
	for i in range(3):
		var sy: float = SUN.y + 2.0 + float((_q(_t, 14) + i * 2) % 6)
		var sw: float = 22.0 - float(i) * 5.0
		draw_rect(Rect2(SUN.x - floor(sw * 0.5), sy, sw, 1.0), Color(1.0, 0.88, 0.66, 0.22))
	# 月輪をゆっくり巡る光点
	var ma: float = tf * 0.006
	var mp: Vector2 = MOON + Vector2(cos(ma), sin(ma)) * 54.0
	if mp.y < 94.0:
		_glint(mp, 3.0, Color(1.0, 0.9, 0.8, 0.55 + 0.25 * sin(tf * 0.11)))
	# 細い旗
	for f in range(2):
		var fx0: float = 105.0 + float(f) * 432.0
		for j in range(17):
			var jf: float = float(j)
			var ph: float = tf * 0.09 - jf * 0.5 + float(f) * 1.7
			var hgt: float = round(maxf(2.0, 11.0 - jf * 0.55))
			var yy: float = round(64.0 + sin(ph) * jf * 0.2 + jf * 0.35)
			var lit: float = cos(ph)
			var col: Color = C_FLAG
			if lit > 0.3:
				col = C_FLAG.lightened(0.14)
			elif lit < -0.3:
				col = C_FLAG.darkened(0.22)
			draw_rect(Rect2(fx0 + jf * 2.0, yy, 2.0, hgt), col)
			if hgt > 4.0:
				draw_rect(Rect2(fx0 + jf * 2.0, yy + floor(hgt * 0.5), 2.0, 1.0), Color(C_GOLD, 0.5))
	# 灯火
	for i in range(LAMPS.size()):
		var lp: Vector2 = LAMPS[i]
		var fl: float = _h(_q(_t, 5) * 13 + i * 77)
		draw_circle(lp, 15.0 + fl * 2.0, Color(1.0, 0.66, 0.3, 0.07))
		draw_circle(lp, 7.0 + fl, Color(1.0, 0.74, 0.38, 0.16))
		draw_rect(Rect2(lp.x - 1.0, lp.y - 2.0 - round(fl), 2.0, 3.0 + round(fl)), Color("ffd27a"))
		draw_rect(Rect2(lp.x - 1.0 + round(fl), lp.y - 3.0 - round(fl), 1.0, 1.0), Color("fff4cc"))
	_oval(Vector2(66, 178), 26.0, 5.0, Color(1.0, 0.7, 0.4, 0.06))
	_oval(Vector2(574, 178), 26.0, 5.0, Color(1.0, 0.7, 0.4, 0.06))
	# 階段の縁を走る光と、床に落ちる夕日のきらめき
	draw_rect(Rect2(232, 308, 176, 1), Color(0.7, 0.8, 1.0, 0.06 + 0.05 * sin(tf * 0.04)))
	var gx: float = fmod(tf * 0.9, 420.0)
	if gx < 166.0:
		draw_rect(Rect2(232.0 + floor(gx), 308, 10, 1), Color(0.86, 0.9, 1.0, 0.3))
	for i in range(4):
		var tw: float = maxf(0.0, sin(tf * 0.05 + float(i) * 1.7))
		var px: float = 146.0 + floor(_h(i * 5 + 31) * 60.0)
		var py: float = 148.0 + floor(_h(i * 5 + 32) * 20.0)
		draw_rect(Rect2(px, py, 5.0, 1.0), Color(1.0, 0.85, 0.6, 0.38 * tw))
	# 城壁際の霧(歩行域の手前で止める)
	for i in range(6):
		var mx: float = fmod(_h(i * 9 + 51) * 760.0 + tf * (0.05 + float(i) * 0.012), 860.0) - 110.0
		_oval(Vector2(floor(mx), 150.0 + float(i) * 2.0), 70.0 + _h(i * 9 + 52) * 40.0, 4.0 + float(i % 3), Color(0.74, 0.7, 0.95, 0.055))
	# 両脇を昇る火の粉。中央は休ませる。
	for i in range(12):
		var hx: float = _h(i * 3 + 71)
		var bx: float = hx * 2.0 * 96.0 if hx < 0.5 else 544.0 + (hx - 0.5) * 2.0 * 96.0
		var cyc: float = fmod(tf * (0.12 + _h(i * 3 + 72) * 0.1) + _h(i * 3 + 73) * 190.0, 190.0)
		var q: Vector2 = Vector2(bx + sin(tf * 0.02 + float(i)) * 5.0, 300.0 - cyc).floor()
		draw_rect(Rect2(q, Vector2(1, 1)), Color(1.0, 0.8, 0.5, 0.42 * sin(cyc / 190.0 * PI)))


func _tint(col: Color) -> Color:
	# 被弾の白飛びは控えめ。強い光は核の周りだけに置く。
	var c: Color = col.lerp(Color.WHITE, _flash * 0.22)
	c.a = col.a * _alpha
	return c


func _off(dir: Vector2) -> Vector2:
	# 崩れるときの部品ごとのずれ
	return (dir * (_burst * 24.0) + Vector2(0.0, _burst * _burst * 44.0)).round()


func _telegraph(c: Vector2) -> void:
	# 予告。番人の輪が満ち、主人公の足元の輪が締まる。最後の1/4は点滅。
	var hot: bool = _charge > 0.75 and (_t % 6) < 3
	var col: Color = C_GOLD.lerp(C_HOT, _charge)
	if hot:
		col = Color(1.0, 0.96, 0.86)
	var r: float = lerpf(30.0, 13.0, _charge)
	_oval(_pos, r, r * 0.36, Color(col, 0.07 + 0.1 * _charge))
	_ring_flat(_pos, r + 2.0, 0.36, Color(C_INK, 0.4), 1.0)
	_ring_flat(_pos, r, 0.36, Color(col, 0.5 + 0.5 * _charge), 2.0 if _charge > 0.5 else 1.0)
	for i in range(4):
		var a: float = float(_t) * 0.05 + float(i) * PI * 0.5
		var q: Vector2 = (_pos + Vector2(cos(a) * (r + 6.0), sin(a) * (r + 6.0) * 0.36)).round()
		draw_rect(Rect2(q - Vector2(1, 0), Vector2(3, 1)), Color(col, 0.85))
	var target: Vector2 = _pos + Vector2(0, -22)
	var span: float = c.distance_to(target)
	if span > 28.0:
		var d: Vector2 = (target - c) / span
		var k: float = 16.0 + fmod(float(_t) * 1.5, 10.0)
		while k < span - 8.0:
			draw_rect(Rect2((c + d * k).round(), Vector2(2, 2)), Color(col, 0.15 + 0.5 * _charge))
			k += 10.0


func _guardian() -> void:
	if _phase == "gone":
		return
	var tf: float = float(_t)
	var age: int = _t - _phase_t0
	var falling: bool = _phase == "fade" and _life <= 0
	_burst = clampf(float(age) / 46.0, 0.0, 1.0) if falling else 0.0
	_alpha = 1.0 - pow(_burst, 1.6)
	if _phase == "fade" and not falling:
		_alpha = 0.6 + 0.25 * sin(tf * 0.4)
	if _alpha <= 0.02:
		return
	var bob: float = round(sin(tf * 0.07) * 2.0)
	if _phase == "open":
		bob = 3.0 + round(sin(tf * 0.05))
	elif falling:
		bob = 3.0
	var c: Vector2 = (_enemy + Vector2(0.0, -35.0 + bob)).round()
	var open: bool = _phase == "open"

	# 縁取りは自色の暗色 1px。主役の輪郭設定に合わせて黒/ブルーブラックへ寄せる。
	var edge: Color = Color(G_DEEP, 0.75)
	if _ink == 1:
		edge = Color("140a18")
	elif _ink == 2:
		edge = Color("141c44")
	var core_col: Color = Color("ff9a3c").lerp(Color("d8fbff"), _gap)

	# 床の影と、核の光の床映り
	_oval(_enemy, 22.0, 5.0, Color(0.02, 0.03, 0.1, 0.42 * _alpha))
	var spill: float = 0.0
	if _phase == "aim":
		spill = 0.05 + 0.12 * _charge
	elif open:
		spill = 0.14 + 0.05 * sin(tf * 0.16)
	if spill > 0.0:
		_oval(_enemy, 34.0, 8.0, Color(core_col, spill * _alpha))
		_oval(_enemy, 15.0, 4.0, Color(core_col, spill * _alpha))
	if open:
		var pulse: float = 0.5 + 0.5 * sin(tf * 0.16)
		_ring_flat(_enemy, 24.0 + pulse * 3.0, 0.3, Color(C_ICE, 0.3 + 0.35 * pulse), 1.0)
	if _phase == "aim":
		_telegraph(c)

	# 背の環。真鍮の欠けた輪がゆっくり回る
	var hc: Vector2 = c + Vector2(0, -8) + _off(Vector2(0, -1.2))
	for i in range(6):
		var a0: float = tf * 0.02 + float(i) * TAU / 6.0
		draw_arc(hc, 26.0, a0, a0 + 0.7, 6, _tint(Color(G_BRASS_DARK, 0.9)), 3.0)
		draw_arc(hc, 27.0, a0 + 0.05, a0 + 0.65, 6, _tint(Color(G_BRASS_LIT, 0.75)), 1.0)
	if _phase == "aim" and _charge > 0.02:
		draw_arc(hc, 31.0, -PI * 0.5, -PI * 0.5 + TAU * _charge, 28, _tint(C_GOLD.lerp(Color.WHITE, _charge)), 2.0)

	# 翼。肩の関節から腕板が振れ、刃羽4枚が扇に開く。羽は上面と下面の二面で厚みを出す
	for side in range(2):
		var s: float = -1.0 if side == 0 else 1.0
		var sh: Vector2 = c + _off(Vector2(s, -0.35)) + Vector2(s * 13.0, -6.0)
		var arm_a: float = _wing * 0.6 - 0.25
		var arm: Vector2 = Vector2(cos(arm_a) * s, sin(arm_a))
		var arm_up: Vector2 = Vector2(arm.y, -arm.x) * s
		var el: Vector2 = sh + arm * 13.0
		var spread: float = 0.34 - 0.12 * clampf(_wing, 0.0, 1.0)
		for i in range(4):
			var fi: float = float(i)
			var ang: float = _wing + (3.0 - fi) * spread + sin(tf * 0.13 + fi) * 0.03
			var d: Vector2 = Vector2(cos(ang) * s, sin(ang))
			var up: Vector2 = Vector2(d.y, -d.x) * s
			var root: Vector2 = sh.lerp(el, 0.25 + fi * 0.25)
			var ln: float = 18.0 + fi * 3.0
			var mid: Vector2 = root + d * (ln * 0.4)
			var tip: Vector2 = root + d * ln
			_face(PackedVector2Array([root, mid - up * 5.0, tip]), G_SHADE)
			_face(PackedVector2Array([root, mid + up * 5.0, tip]), G_LIT if i % 2 == 1 else G_MID)
			_face(PackedVector2Array([tip, root + d * (ln - 7.0) + up * 2.5, root + d * (ln - 7.0) - up * 2.5]), G_BRASS)
			draw_polyline(PackedVector2Array([root.round(), (mid - up * 5.0).round(), tip.round()]), _tint(edge), 1.0)
			draw_line(root.round(), (mid + up * 5.0).round(), _tint(Color(G_RIM, 0.65 if side == 0 else 0.25)), 1.0)
		_face(PackedVector2Array([sh - arm_up * 3.0, el - arm_up * 2.0, el + arm_up * 3.0, sh + arm_up * 4.0]), G_MID)
		_face(PackedVector2Array([sh, el, el + arm_up * 3.0, sh + arm_up * 4.0]), G_LIT)
		draw_circle(sh, 4.5, _tint(G_DEEP))
		draw_circle(sh, 3.0, _tint(G_BRASS))
		draw_rect(Rect2(sh + Vector2(-2, -2), Vector2(2, 2)), _tint(G_BRASS_LIT))

	# 尾羽
	var to: Vector2 = c + _off(Vector2(0, 0.5))
	for i in range(3):
		var dx: float = float(i - 1) * 5.0
		var ta: float = PI * 0.5 - dx * 0.07 + sin(tf * 0.1) * 0.08
		var td: Vector2 = Vector2(cos(ta), sin(ta))
		var tn: Vector2 = Vector2(-td.y, td.x)
		var tb: Vector2 = to + Vector2(dx, 12.0)
		var tl: float = 16.0 if i == 1 else 12.0
		_face(PackedVector2Array([tb, tb + td * (tl * 0.4) + tn * 3.0, tb + td * tl]), G_MID)
		_face(PackedVector2Array([tb, tb + td * tl, tb + td * (tl * 0.4) - tn * 3.0]), G_SHADE)

	# 胸。奥の暗がりの前で、左右の装甲板が開閉する。陽の側(左)が明るい
	var bo: Vector2 = c + _off(Vector2.ZERO)
	_face(PackedVector2Array([bo + Vector2(-12, -7), bo + Vector2(12, -7), bo + Vector2(15, 3), bo + Vector2(8, 15), bo + Vector2(-8, 15), bo + Vector2(-15, 3)]), G_DEEP)
	for side in range(2):
		var s: float = -1.0 if side == 0 else 1.0
		var pl: Vector2 = c + _off(Vector2(s * 0.6, 0.1)) + Vector2(s * round(_gap * 6.0), 0.0)
		_face(PackedVector2Array([pl + Vector2(s * 1, -6), pl + Vector2(s * 12, -6), pl + Vector2(s * 15, 3), pl + Vector2(s * 8, 14), pl + Vector2(s * 1, 12)]), G_MID if side == 0 else G_SHADE)
		_face(PackedVector2Array([pl + Vector2(s * 1, -6), pl + Vector2(s * 12, -6), pl + Vector2(s * 13, -3), pl + Vector2(s * 1, -3)]), G_LIT if side == 0 else G_MID)
		draw_line(pl + Vector2(s * 1.5, -5), pl + Vector2(s * 1.5, 11), _tint(G_BRASS), 1.0)
		draw_rect(Rect2(pl + Vector2(s * 9.0 - 1.0, 5), Vector2(2, 2)), _tint(G_BRASS))
		draw_rect(Rect2(pl + Vector2(s * 5.0 - 1.0, 14), Vector2(3, 4)), _tint(G_BRASS_DARK))
		draw_polyline(PackedVector2Array([pl + Vector2(s * 12, -6), pl + Vector2(s * 15, 3), pl + Vector2(s * 8, 14)]), _tint(edge if side == 1 else Color(G_RIM, 0.7)), 1.0)

	# 核。閉じている間は真鍮の格子の奥で橙に灯り、開くと蒼白い弱点が大きく露出する
	var core_r: float = 3.5 + _gap * 3.5
	var sock: float = 1.0 - _gap
	if sock > 0.05:
		draw_circle(bo, 7.0, _tint(Color(G_DEEP, sock)))
		draw_arc(bo, 7.0, 0.0, TAU, 16, _tint(Color(G_BRASS, sock)), 1.0)
	if open:
		var cp: float = 0.5 + 0.5 * sin(tf * 0.3)
		draw_circle(bo, 12.0 + cp * 3.0, Color(C_ICE, 0.14 * _alpha))
		draw_circle(bo, 9.0, Color(C_ICE, 0.22 * _alpha))
	var cc: Color = core_col.lerp(Color.WHITE, _flash)
	_face(PackedVector2Array([bo + Vector2(0, -core_r - 1.0), bo + Vector2(core_r, 0), bo + Vector2(0, core_r + 1.0), bo + Vector2(-core_r, 0)]), cc.darkened(0.28))
	_face(PackedVector2Array([bo + Vector2(0, -core_r + 0.5), bo + Vector2(core_r - 1.5, 0), bo + Vector2(0, core_r - 0.5), bo + Vector2(-core_r + 1.5, 0)]), cc)
	draw_rect(Rect2(bo + Vector2(-1, -2), Vector2(2, 2)), _tint(Color.WHITE))
	if sock > 0.5:
		draw_rect(Rect2(bo + Vector2(-5, -3), Vector2(10, 1)), _tint(Color(G_BRASS_DARK, sock)))
		draw_rect(Rect2(bo + Vector2(-5, 2), Vector2(10, 1)), _tint(Color(G_BRASS_DARK, sock)))
	if _flash > 0.4:
		draw_circle(bo, 6.0 + _flash * 5.0, Color(1, 1, 1, 0.45 * _flash * _alpha))

	# 頭。上面・正面・影の三面。開いた間は力が抜けて少し沈む
	var hd: Vector2 = c + _off(Vector2(0, -1.0)) + Vector2(0.0, round(_gap * 2.0))
	_face(PackedVector2Array([hd + Vector2(-12, -24), hd + Vector2(12, -24), hd + Vector2(15, -16), hd + Vector2(11, -7), hd + Vector2(-11, -7), hd + Vector2(-15, -16)]), G_MID)
	_face(PackedVector2Array([hd + Vector2(7, -24), hd + Vector2(12, -24), hd + Vector2(15, -16), hd + Vector2(11, -7), hd + Vector2(6, -7)]), G_SHADE)
	_face(PackedVector2Array([hd + Vector2(-12, -24), hd + Vector2(12, -24), hd + Vector2(13, -21), hd + Vector2(-13, -21)]), G_LIT)
	draw_polyline(PackedVector2Array([hd + Vector2(12, -24), hd + Vector2(15, -16), hd + Vector2(11, -7), hd + Vector2(-11, -7)]), _tint(edge), 1.0)
	draw_polyline(PackedVector2Array([hd + Vector2(-12, -24), hd + Vector2(-15, -16), hd + Vector2(-11, -7)]), _tint(Color(G_RIM, 0.75)), 1.0)
	for side in range(2):
		var s: float = -1.0 if side == 0 else 1.0
		# 耳羽。傷つくと片方が欠ける
		if not (_life <= 1 and side == 0):
			_face(PackedVector2Array([hd + Vector2(s * 6, -24), hd + Vector2(s * 12, -24), hd + Vector2(s * 15, -32)]), G_BRASS_LIT if side == 0 else G_BRASS)
		else:
			_face(PackedVector2Array([hd + Vector2(-6, -24), hd + Vector2(-12, -24), hd + Vector2(-11, -28)]), G_BRASS_DARK)
		# 眼。暗い眼窩に真鍮の輪、瞳だけが強く光る
		var ep: Vector2 = hd + Vector2(s * 6, -15)
		draw_circle(ep, 5.0, _tint(G_DEEP))
		draw_arc(ep, 5.0, 0.0, TAU, 12, _tint(G_BRASS), 1.0)
		draw_arc(ep, 5.0, PI, PI * 1.5, 5, _tint(G_BRASS_LIT), 1.0)
		if open or _phase == "fade":
			draw_rect(Rect2(ep + Vector2(-2, 0), Vector2(4, 1)), _tint(Color(0.6, 0.72, 0.85)))
		else:
			var look: Vector2 = Vector2(signf(_pos.x - ep.x), 0.0)
			var pupil: Color = Color("ffd070")
			if _phase == "aim":
				look = (_pos + Vector2(0, -22) - ep).normalized().round()
				pupil = Color("ffd070").lerp(Color.WHITE, _charge)
			elif _phase == "fire":
				pupil = Color.WHITE
			if _life <= 1 and side == 0 and _q(_t, 4) % 5 == 0:
				pupil = Color("7a4a30")
			draw_circle(ep + look, 3.5, _tint(Color(pupil, 0.22)))
			draw_circle(ep + look, 2.0, _tint(pupil))
			draw_rect(Rect2(ep + look + Vector2(-1, -1), Vector2(1, 1)), _tint(Color.WHITE))
	if _life <= 1:
		draw_polyline(PackedVector2Array([hd + Vector2(-13, -21), hd + Vector2(-9, -17), hd + Vector2(-12, -12), hd + Vector2(-8, -8)]), _tint(edge), 1.0)
	# 嘴と額の紋章。紋章の芯は予告が満ちるほど白む
	_face(PackedVector2Array([hd + Vector2(-2, -11), hd + Vector2(2, -11), hd + Vector2(0, -6)]), G_BRASS)
	_face(PackedVector2Array([hd + Vector2(0, -28), hd + Vector2(3, -24), hd + Vector2(0, -20), hd + Vector2(-3, -24)]), G_BRASS_LIT)
	draw_rect(Rect2(hd + Vector2(-1, -25), Vector2(2, 2)), _tint(Color("ff9a3c").lerp(Color.WHITE, _charge if _phase == "aim" else 0.0)))

	# 相ごとの合図
	if _phase == "aim":
		for i in range(8):
			var k: float = 1.0 - fmod(tf * 0.03 + float(i) / 8.0, 1.0)
			var pa: float = float(i) * 0.785 + tf * 0.05
			var q: Vector2 = (c + Vector2(cos(pa), sin(pa)) * (k * 28.0)).round()
			draw_rect(Rect2(q, Vector2(2, 2)), Color(C_PALE, (1.0 - k) * (0.3 + 0.7 * _charge)))
		draw_circle(c, 4.0 + _charge * 6.0, Color(C_HOT, 0.4))
		draw_circle(c, 2.0 + _charge * 4.0, C_GOLD)
		draw_circle(c, 1.0 + _charge * 2.5, Color.WHITE)
	elif _phase == "fire" and age < 9:
		_glint(c, 20.0 - float(age) * 2.0, Color(1.0, 0.95, 0.8, 1.0 - float(age) / 9.0))
		draw_arc(c, 8.0 + float(age) * 2.2, 0.0, TAU, 20, Color(C_HOT, 0.8 - float(age) / 12.0), 2.0)
	elif open:
		for i in range(3):
			var oa: float = tf * 0.09 + float(i) * TAU / 3.0
			_glint(c + Vector2(cos(oa) * 15.0, -35.0 + sin(oa) * 4.0), 2.0 + float((_q(_t, 6) + i) % 2), Color(C_PALE, 0.9))
		var drip: float = fmod(tf * 0.6, 18.0)
		draw_rect(Rect2(c + Vector2(-1.0, 8.0 + floor(drip)), Vector2(1, 2)), Color(C_ICE, 1.0 - drip / 18.0))
	if _life <= 1 and not falling and _q(_t, 3) % 7 == 0:
		_glint(c + Vector2(-14.0, -9.0 + float(_q(_t, 21) % 3) * 4.0), 3.0, Color(1.0, 0.9, 0.6, 0.9))


# ==== layer 2: 手前。光弾と手応え ====

func _paint_fx() -> void:
	if _flying:
		for i in range(_trail.size() - 1, 0, -1):
			var f: float = 1.0 - float(i) / 7.0
			draw_circle(_trail[i], 1.5 + 4.0 * f, Color(C_HOT, 0.3 * f))
			draw_rect(Rect2(_trail[i].round() - Vector2(1, 1), Vector2(2, 2)), Color(C_PALE, 0.6 * f))
		var sp: Vector2 = _shot.round()
		var pulse: float = float(_q(_t, 3) % 2)
		draw_circle(sp, 9.0 + pulse, Color(C_HOT, 0.28))
		draw_circle(sp, 6.5, C_INK)
		draw_circle(sp, 5.5, C_HOT)
		draw_circle(sp, 4.0, C_GOLD)
		draw_circle(sp, 2.0, Color.WHITE)
		_glint(sp, 8.0 + pulse * 2.0, Color(1.0, 0.95, 0.8, 0.7))
	for e in _fx:
		if not (e is Dictionary):
			continue
		var d: Dictionary = e
		var age: int = _gi(d, "age", 99)
		if age < 0 or age > 59:
			continue
		var p: Vector2 = _gv(d, "pos", Vector2(-99, -99)).round()
		var ang: float = float(_gi(d, "dir", 0)) * PI * 0.25
		var k: int = int(p.x) * 31 + int(p.y) * 17
		match _gs(d, "kind", ""):
			"block":
				_fx_block(p, float(age), ang, k)
			"hit":
				_fx_hit(p, float(age), ang, k)
			"hurt":
				_fx_hurt(p, float(age), k)
			"death":
				_fx_death(p, float(age), k)
			"loot":
				_fx_loot(p, float(age), k)
			"miss":
				_fx_miss(p, float(age), ang)
			"armor":
				_fx_armor(p, float(age), ang, k)


func _fx_block(p: Vector2, a: float, ang: float, k: int) -> void:
	# 盾で受けた。盾は塗りつぶさず、光は向いている側の前方と足元へ逃がす。
	var d: Vector2 = Vector2(cos(ang), sin(ang))
	var front: Vector2 = p + d * 9.0
	if a < 5.0:
		draw_arc(front, 4.0 + a * 1.6, 0.0, TAU, 14, Color(1, 1, 1, 0.9 * (1.0 - a / 5.0)), 2.0)
	if a < 18.0:
		_ring_flat(p + Vector2(0, 24), 8.0 + a * 1.5, 0.34, Color(C_ICE, 0.5 * (1.0 - a / 18.0)), 1.0)
	if a < 24.0:
		var f: float = 1.0 - a / 24.0
		draw_arc(p - d * 12.0, 15.0 + a * 0.9, ang - 0.95, ang + 0.95, 14, Color(C_ICE, f), 1.0 + 2.0 * f)
		draw_arc(p - d * 12.0, 11.0 + a * 0.6, ang - 0.7, ang + 0.7, 10, Color(1, 1, 1, f * 0.8), 1.0)
	if a < 16.0:
		for i in range(3):
			var ra: float = ang + float(i - 1) * 0.5
			var rd: Vector2 = Vector2(cos(ra), sin(ra))
			draw_line(p + rd * (12.0 + a * 1.6), p + rd * (20.0 + a * 2.8), Color(C_PALE, 1.0 - a / 16.0), 1.0)
	if a < 34.0:
		for i in range(8):
			var sa: float = ang + (_h(k + i * 5) - 0.5) * 2.4
			var q: Vector2 = _fly(p, sa, 1.0 + _h(k + i * 5 + 1) * 1.6, a, 0.012).round()
			var sz: float = 2.0 if a < 18.0 else 1.0
			draw_rect(Rect2(q, Vector2(sz, sz)), Color(C_ICE if i % 2 == 0 else Color.WHITE, 1.0 - a / 34.0))
	_glint(front, 7.0 * (1.0 - a / 10.0), Color.WHITE)
	# 山場の二層。盾の前で弾を押し返す弧と、盾の縁の外へ左右に割れる風。盾そのものには重ねない。
	var back: Vector2 = (_enemy + Vector2(0, -35) - p).normalized()
	if back == Vector2.ZERO:
		back = d
	_fx_surge(p + back * 14.0, a, back, 1.35, k, C_ICE, C_PALE)


func _crescent(c: Vector2, ang: float, r: float, half: float, th: float, col: Color) -> void:
	# 中央が厚く両端が尖る短い弧。外周と、それを後ろへ th ずらした内周で挟む。
	var pts: PackedVector2Array = PackedVector2Array()
	for i in range(16):
		var j: int = i if i < 9 else 16 - i
		var t: float = ang + lerpf(-half, half, float(j) / 8.0)
		var q: Vector2 = c + Vector2(cos(t), sin(t)) * r
		pts.append(q if i < 9 else q - Vector2(cos(ang), sin(ang)) * th)
	draw_colored_polygon(pts, col)


func _fx_surge(o: Vector2, a: float, d: Vector2, fan: float, k: int, main: Color, spark: Color) -> void:
	# ヒットとブロックの山場(4〜8tick)だけに重ねる二層。o は原画の輪郭の外に置く起点、d は勢いが抜ける向き。
	var f: float = clampf(minf((a - 2.0) / 2.0, (11.0 - a) / 3.0), 0.0, 1.0)
	if f <= 0.0:
		return
	var u: float = clampf((a - 3.0) / 7.0, 0.0, 1.0)
	var push: float = 14.0 * u * (2.0 - u)
	var ang: float = d.angle()
	# 第一層: 短く厚い弧。当たりの重さと向きを担う。墨の下敷きで、明るい空や床の前でも沈まない。
	var c: Vector2 = o + d * (push - 13.0)
	_crescent(c + d, ang, 16.0, 0.82, 8.0 - 4.0 * u, Color(C_INK, 0.5 * f))
	_crescent(c, ang, 15.0, 0.74, 6.0 - 3.5 * u, Color(main, f))
	_crescent(c - d, ang, 15.0, 0.45, 2.0, Color(1, 1, 1, f))
	# 第二層: 風の跡と先端の星、色飛沫。勢いが輪郭の外へ抜ける速さを担う。fan が広いと左右に割れる。
	for i in range(3):
		if fan > 1.0 and i == 1:
			continue
		var sd: Vector2 = d.rotated(float(i - 1) * fan)
		var sn: Vector2 = Vector2(-sd.y, sd.x) * 1.5
		var tail: Vector2 = o + sd * (8.0 + push * (1.2 if i == 1 else 0.8))
		var head: Vector2 = tail + sd * ((10.0 + 14.0 * u) if i == 1 else (6.0 + 10.0 * u))
		draw_colored_polygon(PackedVector2Array([head, tail + sn, tail - sn]), Color(main, 0.75 * f))
		draw_line(tail, tail.lerp(head, 0.6), Color(1, 1, 1, f), 1.0)
		_glint(head + sd * 3.0, (2.0 + float((int(a) + i) % 2) * 2.0) * f, Color(spark, f))
	for i in range(5):
		var sa: float = ang + (_h(k + i * 9 + 3) - 0.5) * (fan * 2.0 + 0.5)
		var q: Vector2 = _fly(o, sa, 2.4 + _h(k + i * 9 + 4) * 1.4, a, 0.01).round()
		draw_rect(Rect2(q, Vector2(2, 2)), Color(spark, f))


func _fx_hit(p: Vector2, a: float, ang: float, k: int) -> void:
	# 斬り返しが通った。白い太刀筋と赤金の破片。
	var d: Vector2 = Vector2(cos(ang), sin(ang))
	var n: Vector2 = Vector2(-d.y, d.x).rotated(0.35)
	# 白い塗りは核の大きさに留め、剣を覆わない。広がりは輪と足元の波紋で見せる。
	if a < 3.0:
		draw_circle(p, 6.0 - a * 1.5, Color(1, 1, 1, 0.85))
	if a < 16.0:
		_ring_flat(p + Vector2(0, 35), 10.0 + a * 2.2, 0.3, Color(C_GOLD, 0.6 * (1.0 - a / 16.0)), 1.0)
	if a < 12.0:
		var f: float = 1.0 - a / 12.0
		var reach: float = 12.0 + 16.0 * minf(1.0, a / 4.0)
		draw_line(p - n * reach, p + n * reach, Color(C_PALE, f), 1.0)
		draw_line(p - n * (reach * 0.6), p + n * (reach * 0.6), Color(1, 1, 1, f), 3.0)
	if a < 18.0:
		draw_arc(p, 6.0 + a * 1.4, 0.0, TAU, 20, Color(C_GOLD, 1.0 - a / 18.0), 2.0)
	if a < 40.0:
		for i in range(9):
			var sa: float = ang + (_h(k + i * 7) - 0.5) * 1.8
			var q: Vector2 = _fly(p, sa, 1.2 + _h(k + i * 7 + 1) * 2.0, a, 0.02)
			var col: Color = G_LIT if i % 3 != 0 else G_BRASS_LIT
			_shard(q, 4.0 - a * 0.05, a * 0.2 + float(i), Color(col, minf(1.0, (40.0 - a) / 12.0)), Color(C_INK, 0.0))
	# 山場の二層。主人公の胸から核へ抜ける線の先、番人の輪郭の外(上向きなら頭の先)へ伸ばす。
	var v: Vector2 = (p - _pos - Vector2(0, -35)).normalized()
	if v == Vector2.ZERO:
		v = d
	_fx_surge(p + v * (24.0 + 14.0 * maxf(0.0, -v.y)), a, v, 0.32, k, C_PALE, C_ICE)


func _fx_hurt(p: Vector2, a: float, k: int) -> void:
	# 主人公が被弾。赤い輪と斜めの裂け、短く。
	if a < 4.0:
		draw_circle(p, 10.0 - a * 2.0, Color(1.0, 0.85, 0.85, 0.9))
	if a < 20.0:
		var f: float = 1.0 - a / 20.0
		draw_arc(p, 8.0 + a * 1.1, 0.0, TAU, 20, Color(C_INK, f * 0.7), 3.0)
		draw_arc(p, 8.0 + a * 1.1, 0.0, TAU, 20, Color(C_HOT, f), 1.0)
	if a < 10.0:
		var g: float = 1.0 - a / 10.0
		var r: float = 8.0 + a * 1.5
		draw_line(p + Vector2(-r, -r), p + Vector2(r, r), Color(1.0, 0.5, 0.45, g), 1.0)
		draw_line(p + Vector2(r, -r), p + Vector2(-r, r), Color(1.0, 0.5, 0.45, g), 1.0)
	if a < 30.0:
		for i in range(6):
			var q: Vector2 = _fly(p, _h(k + i * 3) * TAU, 0.8 + _h(k + i * 3 + 1), a, 0.03).round()
			draw_rect(Rect2(q, Vector2(2, 2)), Color(C_RED, 1.0 - a / 30.0))


func _fx_death(p: Vector2, a: float, k: int) -> void:
	# 番人の崩壊。光の柱、二重の輪、結晶片が弧を描いて落ちる。
	if a < 30.0:
		var f: float = 1.0 - a / 30.0
		var w: float = round(3.0 + 7.0 * f)
		draw_rect(Rect2(p.x - w, p.y - 120.0, w * 2.0, 150.0), Color(1.0, 0.9, 0.7, 0.18 * f))
		draw_rect(Rect2(p.x - w * 0.4, p.y - 120.0, w * 0.8, 150.0), Color(1, 1, 1, 0.35 * f))
	if a < 8.0:
		draw_circle(p, 16.0 - a, Color(1, 1, 1, 0.9 * (1.0 - a / 8.0)))
	if a < 30.0:
		draw_arc(p, 8.0 + a * 1.8, 0.0, TAU, 28, Color(C_GOLD, 1.0 - a / 30.0), 2.0)
	if a > 6.0 and a < 40.0:
		draw_arc(p, 4.0 + (a - 6.0) * 1.4, 0.0, TAU, 24, Color(C_ICE, 1.0 - (a - 6.0) / 34.0), 1.0)
	var fade: float = clampf((59.0 - a) / 22.0, 0.0, 1.0)
	for i in range(16):
		var sa: float = float(i) * TAU / 16.0 + _h(k + i * 11) * 0.5
		var q: Vector2 = _fly(p, sa, 1.4 + _h(k + i * 11 + 1) * 2.2, a, 0.022)
		var col: Color = G_MID if i % 2 == 0 else G_LIT
		if i % 4 == 1:
			col = G_BRASS_LIT
		elif i % 4 == 3:
			col = C_ICE
		_shard(q, 5.5 - _h(k + i * 11 + 2) * 2.0, a * (0.12 + _h(k + i * 11 + 3) * 0.2) + float(i), Color(col, fade), Color(C_INK, fade * 0.9))
		if (int(a) + i * 5) % 14 < 2:
			_glint(q, 4.0, Color(1, 1, 1, fade))


func _fx_loot(p: Vector2, a: float, k: int) -> void:
	# 宝箱。金の粒が立ちのぼる。
	var f: float = 1.0 - a / 59.0
	_ring_flat(p - Vector2(0, a * 0.3), 8.0 + a * 0.5, 0.34, Color(C_GOLD, 0.7 * f), 1.0)
	for i in range(3):
		var lx: float = p.x + float(i - 1) * 7.0
		draw_rect(Rect2(lx, p.y - 26.0 - a * 0.5, 1.0, 22.0 + a * 0.3), Color(C_PALE, 0.3 * f))
	for i in range(9):
		var hx: float = _h(k + i * 13)
		var rise: float = a * (0.45 + hx * 0.7)
		var q: Vector2 = p + Vector2((hx - 0.5) * 34.0 + sin(a * 0.12 + float(i)) * 3.0, -6.0 - rise)
		_glint(q, 2.0 + float((_q(int(a), 5) + i) % 3), Color(C_PALE if i % 2 == 0 else C_GOLD, f))


func _fx_miss(p: Vector2, a: float, ang: float) -> void:
	# 空振り。静かな風切りだけ。
	if a >= 14.0:
		return
	var d: Vector2 = Vector2(cos(ang), sin(ang))
	var f: float = 1.0 - a / 14.0
	draw_arc(p - d * 8.0, 11.0 + a * 0.6, ang - 0.6, ang + 0.6, 8, Color(0.78, 0.84, 1.0, 0.5 * f), 1.0)
	for i in range(3):
		var q: Vector2 = (p + d * (4.0 + a * 0.8) + Vector2(-d.y, d.x) * (float(i - 1) * 5.0)).round()
		draw_rect(Rect2(q, Vector2(1, 1)), Color(0.78, 0.84, 1.0, 0.6 * f))


func _fx_armor(p: Vector2, a: float, ang: float, k: int) -> void:
	# 装甲に弾かれた。硬い火花が手前へ跳ね返る。
	if a < 8.0:
		_glint(p, 8.0 - a * 0.6, Color.WHITE)
	if a < 16.0:
		draw_arc(p, 5.0 + a * 0.7, 0.0, TAU, 14, Color(0.8, 0.86, 1.0, 0.8 * (1.0 - a / 16.0)), 1.0)
	if a < 22.0:
		for i in range(6):
			var sa: float = ang + PI + (_h(k + i * 3) - 0.5) * 1.6
			var q: Vector2 = _fly(p, sa, 0.9 + _h(k + i * 3 + 1) * 1.2, a, 0.035).round()
			draw_rect(Rect2(q, Vector2(2, 1)), Color(C_GOLD if i % 2 == 0 else C_PALE, 1.0 - a / 22.0))
	if a < 28.0:
		var f: float = 1.0 - a / 28.0
		var top: Vector2 = p + Vector2(0.0, -16.0 - a * 0.2)
		draw_line(top + Vector2(-5, 4), top, Color(0.8, 0.86, 1.0, f), 2.0)
		draw_line(top, top + Vector2(5, 4), Color(0.8, 0.86, 1.0, f), 2.0)


# ==== layer 3: HUD (y0-38)。記号主体、文字は最小限 ====

func _paint_hud() -> void:
	draw_rect(Rect2(0, 0, 640, 28), Color(C_NIGHT, 0.44))
	draw_rect(Rect2(0, 28, 640, 5), Color(C_NIGHT, 0.26))
	draw_rect(Rect2(0, 33, 640, 5), Color(C_NIGHT, 0.1))
	draw_rect(Rect2(12, 29, 150, 1), Color(C_GOLD, 0.28))
	draw_rect(Rect2(478, 29, 150, 1), Color(C_GOLD, 0.28))

	# 主人公の盾 3
	for i in range(3):
		var p: Vector2 = Vector2(22.0 + float(i) * 21.0, 15.0)
		var lost_now: bool = i == _hp and _t - _hp_t < 24
		if i < _hp:
			_shield_icon(p, Color("5fd4ea"), Color("dcfbff"))
		elif lost_now and (_t % 6) < 3:
			_shield_icon(p, Color.WHITE, C_HOT)
		else:
			_shield_icon(p, Color("1a2148"), Color(0.45, 0.52, 0.8, 0.6))

	# 番人の残り 2 と予告ゲージ
	for i in range(2):
		var p: Vector2 = Vector2(606.0 + float(i) * 19.0, 15.0)
		var on: bool = i < _life
		_poly(PackedVector2Array([p + Vector2(0, -8), p + Vector2(7, 0), p + Vector2(0, 8), p + Vector2(-7, 0)]), C_RED if on else Color("1a2148"), C_INK)
		draw_polyline(PackedVector2Array([p + Vector2(0, -6), p + Vector2(5, 0), p + Vector2(0, 6), p + Vector2(-5, 0), p + Vector2(0, -6)]), C_GOLD if on else Color(0.45, 0.52, 0.8, 0.5), 1.0)
		if on:
			draw_rect(Rect2(p + Vector2(-3, -2), Vector2(2, 2)), C_PALE)
			draw_rect(Rect2(p + Vector2(1, -2), Vector2(2, 2)), C_PALE)
	draw_circle(Vector2(528, 15), 4.0, C_INK)
	draw_arc(Vector2(528, 15), 3.0, 0.0, TAU, 10, C_GOLD, 1.0)
	draw_rect(Rect2(527, 14, 2, 2), C_PALE if _phase == "aim" or _phase == "fire" else Color(C_GOLD, 0.5))
	draw_rect(Rect2(537, 11, 56, 8), C_INK)
	draw_rect(Rect2(538, 12, 54, 6), Color("1a2148"))
	var fill: float = 0.0
	var bar: Color = C_GOLD
	if _phase == "aim":
		fill = _charge
		bar = C_GOLD.lerp(C_HOT, _charge)
		if _charge > 0.75 and (_t % 6) < 3:
			bar = Color.WHITE
	elif _phase == "fire":
		fill = 1.0
		bar = C_HOT
	elif _phase == "open":
		fill = 1.0
		bar = Color(C_ICE, 0.65 + 0.35 * sin(float(_t) * 0.3))
	if fill > 0.0:
		draw_rect(Rect2(538, 12, round(54.0 * fill), 6), bar)
		draw_rect(Rect2(538, 12, round(54.0 * fill), 1), Color(1, 1, 1, 0.4))
	for i in range(1, 4):
		draw_rect(Rect2(538.0 + floor(float(i) * 13.5), 12, 1, 6), Color(C_INK, 0.6))

	# 静かな操作ヒント。設定は今の値を図で示す。
	var hot: int = _changed if _set_age < 110 else -1
	var x: float = 233.0
	var q: Color = Color(0.72, 0.78, 1.0, 0.5)
	draw_rect(Rect2(x + 3.0, 10, 3, 9), q)
	draw_rect(Rect2(x, 13, 9, 3), q)
	draw_rect(Rect2(x + 4.0, 14, 1, 1), C_INK)
	x += 18.0
	# 今押すべきキーだけ灯す。予告と発射の間は Z、核が開いたら X
	var live: bool = _result == "play" and not _wait
	_keycap(x, 10.0, "Z", live and (_phase == "aim" or _phase == "fire"))
	_shield_icon_small(Vector2(x + 16.0, 14.0), Color(C_ICE, 0.7))
	x += 30.0
	_keycap(x, 10.0, "X", live and _phase == "open")
	draw_line(Vector2(x + 13.0, 18.5), Vector2(x + 20.0, 11.5), Color(0.9, 0.93, 1.0, 0.75), 1.0)
	draw_line(Vector2(x + 13.0, 15.5), Vector2(x + 16.0, 18.5), Color(C_GOLD, 0.8), 1.0)
	x += 38.0
	_keycap(x, 10.0, "1", hot == 0)
	draw_rect(Rect2(x + 12.0, 10, 9, 9), Color("d8d4c8"))
	if _ink > 0:
		draw_rect(Rect2(x + 13.0, 11, 7, 7), Color("0a0a0c") if _ink == 1 else Color("1c2c66"))
	draw_rect(Rect2(x + 14.0, 12, 5, 5), Color("c8503c"))
	x += 30.0
	_keycap(x, 10.0, "2", hot == 1)
	for i in range(3):
		var sel: bool = i == _tone
		var sw: float = 4.0 if sel else 2.0
		draw_rect(Rect2(x + 14.0 + float(i) * 5.0 - sw * 0.5, 15.0 - sw * 0.5, sw, sw), Color(TONE_SWATCH[i], 1.0 if sel else 0.45))
	x += 34.0
	_keycap(x, 10.0, "3", hot == 2)
	for i in range(4):
		var bx: float = float(i) * 3.0
		if _tempo == 1:
			bx = 9.0 if i == 3 else float(i) * 2.0
		draw_rect(Rect2(x + 12.0 + bx, 11, 1, 7), Color(0.9, 0.93, 1.0, 0.8))

	# 変更直後だけ、何が何になったかを短く出す
	if _set_age < 110:
		var label: String = INK_NAMES[_ink] + "  " + TONE_NAMES[_tone] + "  " + TEMPO_NAMES[_tempo]
		var k: float = 1.0
		if _changed == 0:
			label = INK_NAMES[_ink]
		elif _changed == 1:
			label = TONE_NAMES[_tone]
		elif _changed == 2:
			label = TEMPO_NAMES[_tempo]
		if _changed >= 0:
			k = 2.0
		var f: float = clampf(float(110 - _set_age) / 30.0, 0.0, 1.0)
		var wd: float = _text_w(label, k)
		var ty: float = 44.0 - round(maxf(0.0, 6.0 - float(_set_age)) * 0.7)
		draw_rect(Rect2(floor(320.0 - wd * 0.5) - 8.0, ty, wd + 16.0, 5.0 * k + 8.0), Color(C_NIGHT, 0.62 * f))
		draw_rect(Rect2(floor(320.0 - wd * 0.5) - 8.0, ty, wd + 16.0, 1.0), Color(C_GOLD, 0.7 * f))
		_text(label, floor(320.0 - wd * 0.5), ty + 4.0, k, Color(C_PALE, f))

	_result_banner()
	if _wait:
		_start_hint()


func _start_hint() -> void:
	# 待機中だけ、階段の左右の暗がりに始め方を出す。点滅に頼らず、t が止まっていても読める。
	var glow: float = 0.88 + 0.12 * sin(float(_t) * 0.1)
	for i in range(2):
		var x0: float = 20.0 + float(i) * 424.0
		draw_rect(Rect2(x0, 327, 176, 26), Color(C_NIGHT, 0.74))
		draw_rect(Rect2(x0, 327, 176, 1), Color(C_GOLD, 0.6))
		draw_rect(Rect2(x0, 352, 176, 1), Color(C_GOLD, 0.25))
		draw_rect(Rect2(x0, 327, 2, 26), Color(C_GOLD, 0.6))
	# 左: 十字キーと MOVE TO BEGIN
	var key: Color = Color(0.72, 0.78, 1.0, 0.9)
	draw_rect(Rect2(37, 331, 6, 18), key)
	draw_rect(Rect2(31, 337, 18, 6), key)
	draw_rect(Rect2(39, 339, 2, 2), C_NIGHT)
	draw_rect(Rect2(39, 332, 2, 2), C_GOLD)
	draw_rect(Rect2(39, 346, 2, 2), C_GOLD)
	draw_rect(Rect2(32, 339, 2, 2), C_GOLD)
	draw_rect(Rect2(46, 339, 2, 2), C_GOLD)
	_text("MOVE TO BEGIN", 60.0, 335.0, 2.0, Color(C_PALE, glow))
	# 右: Z BLOCK / X STRIKE
	_keycap(454.0, 331.0, "Z", true, 2.0)
	_text("BLOCK", 477.0, 335.0, 2.0, Color(C_ICE, glow))
	_keycap(530.0, 331.0, "X", true, 2.0)
	_text("STRIKE", 553.0, 335.0, 2.0, Color(C_PALE, glow))


func _shield_icon(p: Vector2, fill: Color, rim: Color) -> void:
	_poly(PackedVector2Array([p + Vector2(-7, -8), p + Vector2(7, -8), p + Vector2(7, 1), p + Vector2(0, 9), p + Vector2(-7, 1)]), C_INK, C_INK)
	draw_colored_polygon(PackedVector2Array([p + Vector2(-6, -7), p + Vector2(6, -7), p + Vector2(6, 1), p + Vector2(0, 8), p + Vector2(-6, 1)]), fill)
	draw_polyline(PackedVector2Array([p + Vector2(-5, 1), p + Vector2(-5, -6), p + Vector2(5, -6)]), rim, 1.0)
	draw_rect(Rect2(p + Vector2(-1, -3), Vector2(2, 5)), Color(rim, rim.a * 0.6))


func _shield_icon_small(p: Vector2, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([p + Vector2(-3, -4), p + Vector2(4, -4), p + Vector2(4, 1), p + Vector2(0.5, 5), p + Vector2(-3, 1)]), col)


func _keycap(x: float, y: float, glyph: String, hot: bool, k: float = 1.0) -> void:
	# k は整数倍の拡大。待機ヒントと結果表示では 2 倍で使う。
	var edge: Color = Color(C_GOLD, 0.95) if hot else Color(0.6, 0.66, 0.95, 0.5)
	var w: float = 9.0 * k
	draw_rect(Rect2(x, y, w, w), Color(C_GOLD, 0.25) if hot else Color(0.5, 0.56, 0.85, 0.16))
	draw_rect(Rect2(x, y, w, k), edge)
	draw_rect(Rect2(x, y + w - k, w, k), edge)
	draw_rect(Rect2(x, y, k, w), edge)
	draw_rect(Rect2(x + w - k, y, k, w), edge)
	_text(glyph, x + 3.0 * k, y + 2.0 * k, k, C_PALE if hot else Color(0.86, 0.9, 1.0, 0.8))


func _result_banner() -> void:
	if _result != "win" and _result != "lose":
		return
	var age: int = _t - _res_t0
	var f: float = clampf(float(age) / 18.0, 0.0, 1.0)
	var win: bool = _result == "win"
	var word: String = "CLEAR" if win else "FALLEN"
	var col: Color = C_PALE if win else Color("ff8f86")
	if not win:
		draw_rect(Rect2(0, 38, 640, 322), Color(0.06, 0.0, 0.08, 0.26 * f))
	var wd: float = _text_w(word, 4.0)
	var cy: float = 50.0 - round((1.0 - f) * 6.0)
	draw_rect(Rect2(210, cy, 220, 60), Color(C_NIGHT, 0.7 * f))
	draw_rect(Rect2(210, cy, 220, 1), Color(col, 0.75 * f))
	draw_rect(Rect2(210, cy + 59.0, 220, 1), Color(col, 0.75 * f))
	draw_arc(Vector2(224, cy + 23.0), 6.0, 0.0, TAU, 16, Color(col, 0.6 * f), 1.0)
	draw_arc(Vector2(416, cy + 23.0), 6.0, 0.0, TAU, 16, Color(col, 0.6 * f), 1.0)
	var tx: float = floor(320.0 - wd * 0.5)
	_text(word, tx + 2.0, cy + 9.0, 4.0, Color(C_INK, f))
	_text(word, tx, cy + 7.0, 4.0, Color(col, f))
	if win:
		for i in range(5):
			var tw: float = maxf(0.0, sin(float(_t) * 0.08 + float(i) * 1.3))
			_glint(Vector2(226.0 + _h(i * 3 + 5) * 188.0, cy + 4.0 + _h(i * 3 + 6) * 38.0), 4.0 * tw, Color(1.0, 0.96, 0.8, 0.9 * tw * f))
	# 再戦の案内は読める大きさで。待機に入ったら下の開始ヒントに譲る。
	if age > 30 and not _wait:
		_keycap(288.0, cy + 35.0, "R", true, 2.0)
		_text("RETRY", 314.0, cy + 39.0, 2.0, Color(col, 0.95))


# ==== layer 0: 固定背景。子ノードとして一度だけ描く ====

class Backdrop extends Node2D:
	const P_SUN: Vector2 = Vector2(176, 102)
	const P_MOON: Vector2 = Vector2(452, 74)

	static func hh(n: int) -> float:
		var x: int = (n * 374761393 + 668265263) & 0x7fffffff
		x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff
		x = x ^ (x >> 16)
		return float(x & 0xffff) / 65535.0

	func _sky(y: float) -> Color:
		var ys: Array[float] = [0.0, 38.0, 70.0, 98.0, 116.0, 131.0]
		var cs: Array[Color] = [Color("14142e"), Color("25204a"), Color("4b2f63"), Color("8d4a6c"), Color("cf7a5c"), Color("f0b06a")]
		for i in range(5):
			if y <= ys[i + 1]:
				return cs[i].lerp(cs[i + 1], clampf((y - ys[i]) / (ys[i + 1] - ys[i]), 0.0, 1.0))
		return cs[5]

	func _tri(a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
		draw_colored_polygon(PackedVector2Array([a, b, c]), col)

	func _draw() -> void:
		_paint_sky()
		_paint_far()
		_paint_wall()
		_paint_floor()
		_paint_front()
		_paint_props()

	func _paint_sky() -> void:
		for i in range(66):
			draw_rect(Rect2(0, i * 2, 640, 2), _sky(float(i * 2)))
		for i in range(46):
			var sx: float = floor(hh(i * 3 + 1) * 640.0)
			var sy: float = floor(hh(i * 3 + 2) * 78.0) + 2.0
			draw_rect(Rect2(sx, sy, 1, 1), Color(1.0, 0.93, 0.85, (0.25 + 0.6 * hh(i * 3 + 3)) * (1.0 - sy / 90.0)))
		# 高い薄雲。下面だけ琥珀
		for i in range(7):
			var cx: float = floor(hh(40 + i * 2) * 540.0)
			var cy: float = 44.0 + float(i) * 8.0
			var cw: float = 60.0 + floor(hh(41 + i * 2) * 110.0)
			draw_rect(Rect2(cx, cy, cw, 2), Color(_sky(cy).lightened(0.12), 0.7))
			draw_rect(Rect2(cx + 10.0, cy + 2.0, floor(cw * 0.6), 1), Color(0.95, 0.62, 0.45, 0.3))
		# 遠い琥珀の夕日
		draw_circle(P_SUN, 54.0, Color(1.0, 0.72, 0.42, 0.06))
		draw_circle(P_SUN, 38.0, Color(1.0, 0.74, 0.44, 0.08))
		draw_circle(P_SUN, 25.0, Color(1.0, 0.8, 0.5, 0.13))
		draw_circle(P_SUN, 13.0, Color("ffd998"))
		draw_circle(P_SUN, 9.0, Color("fff0c8"))
		# 空中遺跡の月輪。欠けた巨大な環
		var segs: Array[Vector2] = [Vector2(-3.05, -1.25), Vector2(-1.08, 0.42), Vector2(0.58, 2.05), Vector2(2.22, 3.12)]
		draw_circle(P_MOON, 50.0, Color(0.75, 0.62, 0.9, 0.05))
		for s in segs:
			draw_arc(P_MOON, 54.0, s.x, s.y, 28, Color("3a2d5c"), 9.0)
			draw_arc(P_MOON, 54.0, s.x, s.y, 28, Color("675485"), 6.0)
			draw_arc(P_MOON, 44.0, s.x + 0.1, s.y - 0.1, 24, Color(0.72, 0.62, 0.88, 0.4), 1.0)
			var a: float = s.x + 0.08
			while a < s.y - 0.05:
				var d: Vector2 = Vector2(cos(a), sin(a))
				draw_line(P_MOON + d * 52.0, P_MOON + d * 56.0, Color("3a2d5c"), 1.0)
				a += 0.2
		draw_arc(P_MOON, 58.0, 2.22, 3.12, 14, Color(0.95, 0.72, 0.54, 0.85), 1.5)
		draw_arc(P_MOON, 58.0, -3.05, -2.5, 10, Color(0.95, 0.72, 0.54, 0.7), 1.5)
		draw_arc(P_MOON, 58.0, 1.45, 2.05, 10, Color(0.95, 0.72, 0.54, 0.4), 1.5)
		var gaps: Array[float] = [-1.16, 0.5, 2.13]
		for i in range(gaps.size()):
			var g: Vector2 = Vector2(cos(gaps[i]), sin(gaps[i]))
			draw_rect(Rect2((P_MOON + g * 54.0).floor() - Vector2(2, 1), Vector2(4, 3)), Color("675485"))
			draw_rect(Rect2((P_MOON + g * 63.0).floor() + Vector2(3, -2), Vector2(2, 2)), Color("564676"))
		# 浮き島
		_isle(Vector2(384, 104), 26.0)
		_isle(Vector2(520, 96), 18.0)

	func _isle(p: Vector2, w: float) -> void:
		var col: Color = Color("4a3a68")
		draw_rect(Rect2(p.x, p.y, w, 3), col)
		_tri(p + Vector2(2, 3), p + Vector2(w - 2.0, 3), p + Vector2(w * 0.45, 3.0 + w * 0.45), col)
		draw_rect(Rect2(p.x + floor(w * 0.4), p.y - 8.0, 4, 8), col)
		_tri(p + Vector2(floor(w * 0.4) - 1.0, -8), p + Vector2(floor(w * 0.4) + 5.0, -8), p + Vector2(floor(w * 0.4) + 2.0, -13), col)
		draw_rect(Rect2(p.x, p.y, 1, 3), Color(0.92, 0.66, 0.5, 0.8))
		draw_rect(Rect2(p.x + floor(w * 0.4), p.y - 8.0, 1, 8), Color(0.92, 0.66, 0.5, 0.8))

	func _ridge(base: float, amp: float, shift: float, col: Color) -> void:
		for i in range(160):
			var x: float = float(i) * 4.0
			var f: float = sin(x * 0.021 + shift) * 0.5 + sin(x * 0.057 + shift * 2.3) * 0.32 + sin(x * 0.13 + shift) * 0.18
			var top: float = floor(base - (f * 0.5 + 0.5) * amp)
			draw_rect(Rect2(x, top, 4, 134.0 - top), col)

	func _paint_far() -> void:
		_ridge(116.0, 20.0, 1.3, Color("7d5578"))
		draw_rect(Rect2(0, 122, 640, 10), Color(0.86, 0.56, 0.52, 0.45))
		# 遠景の城。静かな色で、陽の側だけ縁を拾う
		var k: Color = Color("3d2d58")
		var lit: Color = Color(0.86, 0.55, 0.44, 0.8)
		draw_rect(Rect2(270, 116, 92, 16), k)
		for i in range(11):
			draw_rect(Rect2(271.0 + float(i) * 8.0, 113, 5, 3), k)
		draw_rect(Rect2(302, 92, 22, 40), k)
		_tri(Vector2(299, 92), Vector2(327, 92), Vector2(313, 74), k)
		draw_rect(Rect2(313, 67, 1, 8), k)
		draw_rect(Rect2(284, 104, 12, 28), k)
		_tri(Vector2(282, 104), Vector2(298, 104), Vector2(290, 92), k)
		draw_rect(Rect2(332, 100, 12, 32), k)
		_tri(Vector2(330, 100), Vector2(346, 100), Vector2(338, 86), k)
		draw_rect(Rect2(354, 108, 8, 24), k)
		_tri(Vector2(352, 108), Vector2(364, 108), Vector2(358, 99), k)
		draw_rect(Rect2(302, 92, 1, 24), lit)
		draw_rect(Rect2(284, 104, 1, 12), lit)
		draw_rect(Rect2(332, 100, 1, 16), lit)
		draw_rect(Rect2(270, 116, 1, 12), lit)
		draw_line(Vector2(299.5, 92), Vector2(313, 74.5), lit, 1.0)
		draw_rect(Rect2(312, 100, 2, 3), Color("ffcf8a"))
		draw_rect(Rect2(289, 110, 1, 2), Color("ffcf8a"))
		draw_rect(Rect2(337, 107, 1, 2), Color("ffcf8a"))
		_ridge(127.0, 12.0, 4.1, Color("4c3862"))
		# 雲海
		for i in range(24):
			var cx: float = floor(hh(90 + i * 3) * 700.0) - 40.0
			var cy: float = 119.0 + floor(hh(91 + i * 3) * 11.0)
			var cw: float = 40.0 + floor(hh(92 + i * 3) * 80.0)
			draw_rect(Rect2(cx, cy, cw, 3), Color(0.8, 0.58, 0.58, 0.5))
			draw_rect(Rect2(cx + 6.0, cy - 1.0, floor(cw * 0.55), 1), Color(0.98, 0.8, 0.62, 0.5))

	func _paint_wall() -> void:
		# 胸壁。上端が夕日を拾う
		draw_rect(Rect2(0, 128, 640, 17), Color("222950"))
		draw_rect(Rect2(0, 126, 640, 3), Color("343a72"))
		for i in range(16):
			var x: float = float(i) * 40.0 + 4.0
			draw_rect(Rect2(x, 116, 22, 10), Color("262d5a"))
			draw_rect(Rect2(x + 19.0, 117, 3, 9), Color("171c40"))
			draw_rect(Rect2(x, 116, 22, 1), Color(0.93, 0.62, 0.48, 0.9))
			draw_rect(Rect2(x, 117, 1, 9), Color(0.5, 0.48, 0.75, 0.7))
		draw_rect(Rect2(0, 126, 640, 1), Color(0.93, 0.62, 0.48, 0.55))
		draw_rect(Rect2(116, 126, 124, 1), Color(1.0, 0.85, 0.63, 0.9))
		for i in range(26):
			var x: float = floor(hh(130 + i) * 640.0)
			draw_rect(Rect2(x, 130.0 + float(i % 2) * 7.0, 1, 7), Color("161b3e"))
		draw_rect(Rect2(0, 136, 640, 1), Color("161b3e"))
		draw_rect(Rect2(0, 143, 640, 2), Color("0f1330"))

	func _paint_floor() -> void:
		# 石畳は線ではなく面で見せる。奥は空を映して明るく、手前と両端は沈む。
		# 行は奥ほど詰まり、板石は大きく、継ぎ目は弱く収束する薄い影だけ。
		var edges: Array[float] = [145.0, 153.0, 163.0, 176.0, 193.0, 214.0, 240.0, 271.0, 306.0]
		for r in range(8):
			var y0: float = edges[r]
			var rh: float = edges[r + 1] - y0
			draw_rect(Rect2(0, y0, 640, rh), Color("3b4384").lerp(Color("161d46"), pow(float(r) / 7.0, 0.8)))
			var s0: float = 0.84 + 0.16 * (y0 - 145.0) / 161.0
			var s1: float = 0.84 + 0.16 * (y0 + rh - 145.0) / 161.0
			for n in range(-5, 6):
				var xb: float = (float(n) + (0.5 if r % 2 == 1 else 0.0)) * 104.0
				var v: float = hh(r * 131 + n * 17 + 905)
				var a: Vector2 = Vector2(floor(320.0 + xb * s0), y0)
				var b: Vector2 = Vector2(floor(320.0 + xb * s1), y0 + rh)
				var a2: Vector2 = Vector2(floor(320.0 + (xb + 104.0) * s0), y0)
				var b2: Vector2 = Vector2(floor(320.0 + (xb + 104.0) * s1), y0 + rh)
				if v > 0.62:
					draw_colored_polygon(PackedVector2Array([a, a2, b2, b]), Color(0.62, 0.68, 1.0, 0.05))
				elif v < 0.3:
					draw_colored_polygon(PackedVector2Array([a, a2, b2, b]), Color(0.02, 0.03, 0.12, 0.13))
				draw_line(a + Vector2(0.5, 0), b + Vector2(0.5, 0), Color(0.03, 0.05, 0.16, 0.24), 1.0)
				if r > 0 and v > 0.5:
					draw_rect(Rect2(a.x, y0, a2.x - a.x, 1), Color(0.03, 0.05, 0.16, 0.1))
		# 城壁の影が手前へ落ち、その先で空の残照を拾う
		draw_rect(Rect2(0, 145, 640, 3), Color(0.03, 0.04, 0.14, 0.5))
		draw_rect(Rect2(0, 148, 640, 3), Color(0.03, 0.04, 0.14, 0.25))
		for i in range(5):
			draw_rect(Rect2(0, 151.0 + float(i) * 4.0, 640, 4), Color(0.93, 0.6, 0.62, 0.12 - float(i) * 0.022))
		# 両端と手前を沈めて、中央の舞台に目を集める
		for i in range(4):
			var w: float = 90.0 - float(i) * 20.0
			draw_rect(Rect2(0, 145, w, 161), Color(0.02, 0.02, 0.1, 0.09))
			draw_rect(Rect2(640.0 - w, 145, w, 161), Color(0.02, 0.02, 0.1, 0.09))
		draw_rect(Rect2(0, 290, 640, 16), Color(0.02, 0.02, 0.1, 0.18))
		# 中央の磨かれた象嵌の円。歩行域をまたぐので段差は付けず、面一の明るい面にする
		var ac: Vector2 = Vector2(320, 238)
		_ell(ac, 190.0, 62.0, Color("262f68"))
		_ell(ac + Vector2(0, -14), 168.0, 42.0, Color(0.5, 0.56, 1.0, 0.07))
		_ell(ac + Vector2(0, -24), 120.0, 26.0, Color(0.5, 0.56, 1.0, 0.06))
		var lip: PackedVector2Array = PackedVector2Array()
		var inlay: PackedVector2Array = PackedVector2Array()
		for i in range(73):
			var a: float = float(i) * TAU / 72.0
			if i <= 36:
				lip.append(ac + Vector2(cos(a) * 190.0, sin(a) * 62.0))
			inlay.append(ac + Vector2(cos(a) * 166.0, sin(a) * 53.0))
		draw_polyline(lip, Color(0.55, 0.65, 1.0, 0.4), 1.0)
		draw_polyline(inlay, Color(0.78, 0.64, 0.4, 0.3), 1.0)
		for i in range(8):
			var a: float = float(i) * TAU / 8.0 + 0.39
			draw_rect(Rect2((ac + Vector2(cos(a) * 166.0, sin(a) * 53.0)).floor() - Vector2(1, 1), Vector2(3, 2)), Color(0.86, 0.7, 0.42, 0.7))
		# 夕日の照り返し。太陽の真下から手前へ広がり、円壇の磨き面でもう一度拾う
		for i in range(13):
			var f: float = float(i) / 12.0
			var w: float = floor(30.0 + f * 120.0)
			var yy: float = floor(149.0 + pow(f, 1.4) * 110.0)
			draw_rect(Rect2(floor(P_SUN.x - w * 0.5 + (hh(160 + i) - 0.5) * 14.0), yy, w, floor(2.0 + f * 7.0)), Color(1.0, 0.74, 0.5, 0.2 * (1.0 - f)))
			draw_rect(Rect2(floor(P_SUN.x - w * 0.2), yy, floor(w * 0.4), 1), Color(1.0, 0.86, 0.62, 0.3 * (1.0 - f)))
		_ell(Vector2(P_SUN.x + 30.0, 226), 62.0, 15.0, Color(1.0, 0.74, 0.5, 0.08))
		# 灯火の溜まり。柱の根元と階段の両脇
		for i in range(2):
			var lx: float = 66.0 + float(i) * 508.0
			_ell(Vector2(lx, 180), 46.0, 11.0, Color(1.0, 0.62, 0.34, 0.07))
			_ell(Vector2(lx, 179), 24.0, 6.0, Color(1.0, 0.7, 0.4, 0.09))
			_ell(Vector2(225.0 + float(i) * 190.0, 300), 34.0, 7.0, Color(1.0, 0.66, 0.36, 0.1))

	func _ell(c: Vector2, rx: float, ry: float, col: Color) -> void:
		var pts: PackedVector2Array = PackedVector2Array()
		for i in range(48):
			var a: float = float(i) * TAU / 48.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_colored_polygon(pts, col)

	func _paint_front() -> void:
		# 城壁の手前の縁と、下りの階段。線を並べず、踏面・蹴上げ・影の面で分ける。
		draw_rect(Rect2(0, 306, 640, 54), Color("0a0d28"))
		draw_rect(Rect2(0, 306, 640, 2), Color("3c4a92"))
		draw_rect(Rect2(0, 308, 640, 6), Color("161c48"))
		draw_rect(Rect2(0, 336, 640, 24), Color(0.02, 0.02, 0.08, 0.35))
		for j in range(3):
			var yt: float = 308.0 + float(j) * 17.0
			var x0: float = 232.0 - float(j) * 14.0
			var w: float = 176.0 + float(j) * 28.0
			draw_rect(Rect2(x0 - 3.0, yt, w + 6.0, 360.0 - yt), Color("060818"))
			draw_rect(Rect2(x0, yt, w, 9), Color("2a3470").lerp(Color("1c2452"), float(j) * 0.5))
			draw_rect(Rect2(x0, yt + 9.0, w, 8.0 if j < 2 else 10.0), Color("0d1232"))
			# 縁は冷たい空の照り返し。弱点の蒼と競らない明るさに抑える
			draw_rect(Rect2(x0, yt, w, 2), Color("5f78c0").lerp(Color("3e4f96"), float(j) * 0.5))
			draw_rect(Rect2(x0 + floor(w * 0.3), yt + 2.0, floor(w * 0.4), 3), Color(0.6, 0.7, 1.0, 0.08))
			# 両脇の灯火が踏面の端を暖める
			draw_rect(Rect2(x0, yt + 2.0, 26, 7), Color(1.0, 0.66, 0.36, 0.15 - float(j) * 0.05))
			draw_rect(Rect2(x0 + w - 26.0, yt + 2.0, 26, 7), Color(1.0, 0.66, 0.36, 0.15 - float(j) * 0.05))
		for i in range(2):
			var lx: float = 222.0 + float(i) * 190.0
			draw_rect(Rect2(lx - 1.0, 307, 8, 11), Color("070a20"))
			draw_rect(Rect2(lx + 1.0, 310, 4, 4), Color("ffc266"))

	func _pillar(px: float, lit_right: bool) -> void:
		draw_rect(Rect2(px, 50, 28, 122), Color("171c44"))
		for i in range(8):
			draw_rect(Rect2(px, 64.0 + float(i) * 15.0, 28, 1), Color("0e1230"))
		var ex: float = px + 27.0 if lit_right else px
		var ix: float = px + 25.0 if lit_right else px + 1.0
		draw_rect(Rect2(ix, 50, 2, 122), Color("39407c"))
		draw_rect(Rect2(ex, 50, 1, 122), Color(0.91, 0.6, 0.47, 0.85))
		draw_rect(Rect2(px - 4.0, 44, 36, 7), Color("20265a"))
		draw_rect(Rect2(px - 4.0, 44, 36, 1), Color(0.94, 0.66, 0.5, 0.75))
		draw_rect(Rect2(px - 4.0, 166, 36, 8), Color("1a2050"))
		draw_rect(Rect2(px - 8.0, 173, 44, 7), Color("121638"))
		draw_rect(Rect2(px - 8.0, 173, 44, 1), Color(0.45, 0.52, 0.85, 0.6))
		# 垂れ幕。休ませる所なので動かさない
		draw_rect(Rect2(px + 6.0, 62, 16, 40), Color("6e2f52"))
		_tri(Vector2(px + 6.0, 102), Vector2(px + 22.0, 102), Vector2(px + 14.0, 110), Color("6e2f52"))
		draw_rect(Rect2(px + 6.0, 62, 1, 40), Color(0.78, 0.6, 0.35, 0.7))
		draw_rect(Rect2(px + 21.0, 62, 1, 40), Color(0.78, 0.6, 0.35, 0.7))
		draw_rect(Rect2(px + 6.0, 62, 16, 2), Color("c79a5a"))
		draw_arc(Vector2(px + 14.0, 80), 4.0, 0.0, TAU, 12, Color("e2b868"), 1.0)
		draw_rect(Rect2(px + 13.0, 88, 2, 6), Color(0.89, 0.72, 0.41, 0.8))

	func _paint_props() -> void:
		_pillar(20.0, true)
		_pillar(592.0, false)
		# 吊り灯の箱。炎は layer 1
		draw_rect(Rect2(48, 112, 13, 1), Color("0e1230"))
		draw_rect(Rect2(57, 113, 6, 9), Color("0e1230"))
		draw_rect(Rect2(58, 116, 4, 4), Color("ffc266"))
		draw_rect(Rect2(579, 112, 13, 1), Color("0e1230"))
		draw_rect(Rect2(577, 113, 6, 9), Color("0e1230"))
		draw_rect(Rect2(578, 116, 4, 4), Color("ffc266"))
		# 旗竿。布は layer 1
		for i in range(2):
			var x: float = 103.0 + float(i) * 432.0
			draw_rect(Rect2(x, 62, 2, 54), Color("141838"))
			draw_rect(Rect2(x - 1.0, 60, 4, 2), Color("e2b868"))
