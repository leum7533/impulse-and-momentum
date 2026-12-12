extends Node2D

const BG := Color("f4f6f8")
const INK := Color("17212b")
const MUTED := Color("718096")
const LINE := Color("dce3e9")
const BLUE := Color("3978f6")
const GREEN := Color("28a879")
const ORANGE := Color("f49a38")
const RED := Color("e56b63")
const TRACK_LEFT := 128.0
const TRACK_RIGHT := 1122.0
const PX_PER_M := 92.0
const BOX_W := 48.0
const BOX_H := 42.0

var level := 0
var screen := "menu"
var unlocked_level := 0
var map_message := ""
var font: Font
var dragging := false
var drag_origin := Vector2.ZERO
var pointer := Vector2.ZERO
var help_open := false
var all_clear_open := false
var level_clear_open := false
var message := "상자를 눌러 오른쪽으로 드래그해 밀어 보세요."
var impulse := 0.0
var pushes := 0
var elapsed := 0.0
var boxes: Array[Dictionary] = []
var completed := false
var best_stars: Array[int] = [0, 0, 0, 0, 0, 0, 0]
var total_score := 0
var last_clear_stars := 0
var last_clear_score := 0

var level_data := [
	{"title":"첫 밀기", "subtitle":"충격량과 멈추는 거리", "mass":1.0, "friction":4.0, "kind":"single", "goal":2.0, "pushes":1, "predict":2, "lesson":"세게 밀수록 더 멀리 가요. 멈추는 거리는 속도의 제곱에 비례해요."},
	{"title":"무거운 상자", "subtitle":"질량이 다르면 필요한 충격량도 달라요", "mass":1.0, "friction":4.0, "kind":"double", "goal":2.0, "pushes":2, "predict":2, "lesson":"같은 속도로 가려면 2 kg 상자에는 두 배의 충격량이 필요해요."},
	{"title":"충돌 전달", "subtitle":"운동량 보존으로 속도를 주고받아요", "mass":1.0, "friction":4.0, "kind":"collision", "goal":3.5, "collision_x":1.0, "pushes":1, "predict":1, "lesson":"같은 질량끼리 탄성 충돌하면 움직이던 상자의 속도가 전달돼요."},
	{"title":"고무벽 튕기기", "subtitle":"벽에서 되돌아와 목표에 멈춰요", "mass":1.0, "friction":4.0, "kind":"wall", "goal":1.0, "wall_x":3.0, "pushes":1, "predict":1, "rebound":0.8, "lesson":"고무벽에 부딪히면 속력의 80%가 남아 반대 방향으로 움직여요."},
	{"title":"얼음 구간", "subtitle":"바닥에 따라 감속도가 달라요", "mass":1.0, "friction":1.0, "kind":"ice", "goal":3.5, "pushes":1, "predict":0, "lesson":"얼음 위에서는 천천히 느려져요. 같은 속도로도 훨씬 멀리 가요."},
	{"title":"돌벽 함정", "subtitle":"반발이 약한 돌벽에서 되돌아와요", "mass":1.0, "friction":4.0, "kind":"wall", "goal":2.5, "wall_x":3.0, "pushes":1, "predict":1, "rebound":0.3, "lesson":"돌벽은 충돌 뒤 속력의 30%만 남겨요. 목표까지 되돌아올 만큼 충분한 충격량을 계산해 보세요."},
	{"title":"종합 도전", "subtitle":"충돌·얼음·돌벽 반발을 한 번에 풀어요", "mass":1.0, "friction":1.0, "kind":"final_combo", "goal":3.8, "collision_x":3.0, "wall_x":4.0, "pushes":1, "predict":0, "rebound":0.3, "lesson":"P가 얼음 2 m와 일반 바닥을 달려 C와 충돌해요. C의 속도가 전달되어 돌벽에 튕기고 목표에 멈춰야 해요."}
]

func _ready() -> void:
	font = ThemeDB.fallback_font
	_load_progress()
	_reset_level()
	screen = "menu"
	set_process(true)
	queue_redraw()

func _load_progress() -> void:
	var config := ConfigFile.new()
	if config.load("user://progress.cfg") != OK:
		return
	total_score = int(config.get_value("progress", "total_score", 0))
	unlocked_level = clampi(int(config.get_value("progress", "unlocked_level", 0)), 0, level_data.size())
	var saved_stars: Array = config.get_value("progress", "best_stars", [])
	for i in range(mini(saved_stars.size(), best_stars.size())):
		best_stars[i] = clampi(int(saved_stars[i]), 0, 3)

func _save_progress() -> void:
	var config := ConfigFile.new()
	config.set_value("progress", "total_score", total_score)
	config.set_value("progress", "unlocked_level", unlocked_level)
	var stars_to_save: Array[int] = []
	for stars in best_stars:
		stars_to_save.append(stars)
	config.set_value("progress", "best_stars", stars_to_save)
	config.save("user://progress.cfg")

func _process(delta: float) -> void:
	if screen != "play" or boxes.is_empty():
		return
	var moving := false
	for b in boxes:
		if absf(b.v) > 0.001:
			moving = true
			_step_box(b, delta)
	if moving:
		elapsed += delta
		_check_completion()
		queue_redraw()

func _level() -> Dictionary:
	return level_data[level]

func _reset_level() -> void:
	var kind: String = _level().kind
	boxes.clear()
	pushes = 0
	impulse = 0.0
	elapsed = 0.0
	completed = false
	if kind == "double":
		boxes.append(_new_box(0.0, 1.0, 1, 478.0, "P"))
		boxes.append(_new_box(0.0, 2.0, 2, 548.0, "Q"))
		message = "두 상자 모두 목표에 멈추게 해 보세요."
	elif kind == "collision" or kind == "final_combo":
		boxes.append(_new_box(0.0, 1.0, 1, 536.0, "P"))
		var c_start := 1.0 if kind == "collision" else float(_level().collision_x)
		boxes.append(_new_box(c_start, 1.0, 2, 536.0, "C"))
		message = "P를 밀어 C와 충돌시켜 보세요." if kind == "collision" else "P를 얼음 구간 너머로 밀어 C에 속도를 전달하세요."
	else:
		boxes.append(_new_box(0.0, 1.0, 1, 536.0, "P"))
		message = "상자를 눌러 오른쪽으로 드래그해 밀어 보세요."
	queue_redraw()

func _new_box(pos: float, mass: float, lane: int, y: float, label: String) -> Dictionary:
	return {"x":pos, "v":0.0, "mass":mass, "lane":lane, "y":y, "label":label, "stopped":true, "done":false, "bounced":false, "last_x":pos}

func _step_box(b: Dictionary, delta: float) -> void:
	var kind: String = _level().kind
	var friction: float = float(_level().friction)
	if (kind == "ice" or kind == "final_combo") and b.x >= 2.0:
		friction = 4.0
	elif kind == "ice" or kind == "final_combo":
		friction = 1.0
	var old_x: float = b.x
	var next_v: float = move_toward(float(b.v), 0.0, friction * delta)
	var next_x: float = b.x + (float(b.v) + next_v) * 0.5 * delta
	if (kind == "collision" or kind == "final_combo") and b.label == "P" and not boxes[1].done:
		var target_x: float = float(boxes[1].x)
		if b.x < target_x and next_x >= target_x:
			var speed: float = absf(float(b.v))
			b.x = target_x
			b.v = 0.0
			b.stopped = true
			boxes[1].v = speed
			boxes[1].stopped = false
			boxes[1].done = true
			message = "충돌! P의 운동량이 C로 전달됐어요."
			return
	var wall_x: float = float(_level().wall_x) if kind == "wall" or kind == "final_combo" else 3.0
	var hits_wall: bool = kind == "wall" or (kind == "final_combo" and b.label == "C")
	if hits_wall and b.v > 0.0 and old_x < wall_x and next_x >= wall_x:
		b.x = wall_x
		b.v = -float(b.v) * float(_level().rebound)
		b.bounced = true
		message = "%s 충돌: 속력의 %.0f%%로 튕겨 나왔어요." % ["고무벽" if float(_level().rebound) >= 0.5 else "돌벽", float(_level().rebound) * 100.0]
	elif hits_wall and b.v < 0.0 and old_x > wall_x and next_x <= wall_x:
		b.x = wall_x
		b.v = -float(b.v) * float(_level().rebound)
		b.bounced = true
		message = "%s 충돌: 속력의 %.0f%%로 튕겨 나왔어요." % ["고무벽" if float(_level().rebound) >= 0.5 else "돌벽", float(_level().rebound) * 100.0]
	else:
		b.x = next_x
		b.v = next_v if absf(next_v) > 0.002 else 0.0
	if b.v == 0.0:
		b.stopped = true
		b.x = maxf(0.0, b.x)
		b.last_x = b.x

func _check_completion() -> void:
	if completed:
		return
	var kind: String = _level().kind
	if kind == "double":
		if absf(float(boxes[0].v)) < 0.001 and absf(float(boxes[1].v)) < 0.001 and pushes > 0:
			if _in_goal(boxes[0]) and _in_goal(boxes[1]):
				_complete_level(true)
			elif int(boxes[0].x * 10.0) != int(boxes[0].last_x * 10.0) or int(boxes[1].x * 10.0) != int(boxes[1].last_x * 10.0):
				boxes[0].last_x = boxes[0].x
				boxes[1].last_x = boxes[1].x
				message = "멈췄어요. 목표를 벗어난 상자를 다시 밀 수 있어요."
		return
	if kind == "final_combo":
		for b in boxes:
			if not b.stopped:
				return
		if pushes > 0:
			if boxes[1].bounced and _in_goal(boxes[1]):
				_complete_level(true)
			else:
				message = "P를 C까지 보내고, 돌벽에 튕긴 C를 목표에 세워 보세요."
		return
	for b in boxes:
		if not b.stopped:
			return
	if pushes > 0:
		if kind == "collision":
			if _in_goal(boxes[1]):
				_complete_level(true)
			elif boxes[1].done:
				message = "C가 멈췄어요. 다시 밀어 위치를 조정할 수 있어요."
		elif kind == "wall":
			if _in_goal(boxes[0]) and boxes[0].bounced:
				_complete_level(true)
			elif _in_goal(boxes[0]):
				message = "목표에 도착했어요. 고무벽에 튕긴 뒤 목표에 멈춰야 해요."
			else:
				message = "멈췄어요. 목표에 더 가깝게 다시 밀어 보세요."
		else:
			if _in_goal(boxes[0]):
				_complete_level(true)
			elif kind != "double":
				message = "멈췄어요. 목표를 지나쳤다면 다시 밀 수 있어요."

func _in_goal(b: Dictionary) -> bool:
	return absf(float(b.x) - _level().goal) <= 0.5

func _complete_level(success: bool) -> void:
	if completed or not success:
		return
	completed = true
	var error := _error_distance()
	var stars := 1
	var earned := 1000
	if error <= 0.2:
		stars = 2
		earned += int(round((1.0 - error / 0.5) * 500.0))
	if error <= 0.2 and pushes <= int(_level().pushes):
		stars = 3
		earned += 200
	last_clear_stars = stars
	last_clear_score = earned
	total_score += earned
	best_stars[level] = maxi(best_stars[level], stars)
	unlocked_level = mini(maxi(unlocked_level, level + 1), level_data.size())
	_save_progress()
	var all_levels_done := true
	for saved_stars in best_stars:
		if saved_stars == 0:
			all_levels_done = false
			break
	if all_levels_done:
		all_clear_open = true
		level_clear_open = false
		help_open = false
		message = "모든 레벨을 클리어했어요!"
	else:
		level_clear_open = true
		message = "클리어! %s  ·  +%d점" % ["★".repeat(stars), earned]
	queue_redraw()

func _error_distance() -> float:
	if _level().kind == "double":
		return maxf(absf(float(boxes[0].x) - _level().goal), absf(float(boxes[1].x) - _level().goal))
	var target: Dictionary = boxes[1] if _level().kind == "collision" or _level().kind == "final_combo" else boxes[0]
	return absf(float(target.x) - _level().goal)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		pointer = event.position
		if dragging:
			queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pointer = event.position
		if event.pressed:
			_on_press(event.position)
		elif dragging:
			_on_release(event.position)

func _on_press(pos: Vector2) -> void:
	if screen == "menu":
		if _button_rect("menu_start").has_point(pos):
			level = mini(unlocked_level, level_data.size() - 1)
			screen = "play"
			_reset_level()
		elif _button_rect("menu_map").has_point(pos):
			screen = "map"
			map_message = ""
		queue_redraw()
		return
	if screen == "map":
		if _button_rect("map_back").has_point(pos):
			screen = "menu"
			queue_redraw()
			return
		for i in range(8):
			if _map_card_rect(i).has_point(pos):
				if i < level_data.size() and i <= unlocked_level:
					level = i
					screen = "play"
					_reset_level()
				elif i == 7 and i <= unlocked_level:
					map_message = "본편 첫 단계는 다음 제작 단계에서 열려요."
				else:
					map_message = "이전 레벨을 클리어하면 해금돼요."
				queue_redraw()
				return
		return
	if all_clear_open:
		if _button_rect("allclear").has_point(pos):
			all_clear_open = false
			screen = "map"
			map_message = "기초 캠페인을 모두 완료했어요!"
			queue_redraw()
		return
	if level_clear_open:
		if _button_rect("levelclear").has_point(pos):
			level_clear_open = false
			level = (level + 1) % level_data.size()
			_reset_level()
		return
	if help_open:
		help_open = false
		queue_redraw()
		return
	if _button_rect("help").has_point(pos):
		help_open = true
		queue_redraw()
		return
	if _button_rect("map").has_point(pos):
		screen = "map"
		map_message = ""
		queue_redraw()
		return
	if _button_rect("reset").has_point(pos):
		_reset_level()
		return
	if _button_rect("next").has_point(pos):
		if level + 1 < level_data.size() and level + 1 <= unlocked_level:
			level += 1
			_reset_level()
		else:
			screen = "map"
			map_message = "레벨을 클리어하면 다음 단계가 열려요."
			queue_redraw()
		return
	for i in range(level_data.size()):
		if Rect2(220 + i * 110, 117, 102, 42).has_point(pos):
			if i <= unlocked_level:
				level = i
				_reset_level()
			else:
				message = "이전 레벨을 클리어하면 열려요."
				queue_redraw()
			return
	if completed:
		return
	for b in boxes:
		var is_unhit_target: bool = (_level().kind == "collision" or _level().kind == "final_combo") and b.label == "C" and not bool(b.done)
		if absf(float(b.v)) < 0.001 and not is_unhit_target and Rect2(_x_to_screen(float(b.x)) - BOX_W * 0.8, float(b.y) - BOX_H, BOX_W * 1.6, BOX_H * 2.2).has_point(pos):
			dragging = true
			drag_origin = pos
			b.stopped = true
			b["aim_box"] = true
			queue_redraw()
			return

func _on_release(pos: Vector2) -> void:
	dragging = false
	var chosen: Dictionary = {}
	for b in boxes:
		if b.get("aim_box", false):
			chosen = b
			b.erase("aim_box")
	if chosen.is_empty():
		queue_redraw()
		return
	var dx: float = pos.x - drag_origin.x
	if absf(dx) <= 8.0:
		message = "가로 방향으로 드래그해 상자를 밀어 보세요."
		queue_redraw()
		return
	var amount: float = clampf(dx / 11.0, -10.0, 10.0)
	impulse = amount
	chosen.v = amount / float(chosen.mass)
	chosen.stopped = false
	chosen.done = false
	pushes += 1
	message = "충격량 %.1f N·s  ·  처음 속력 %.1f m/s" % [amount, float(chosen.v)]
	queue_redraw()

func _x_to_screen(meters: float) -> float:
	return TRACK_LEFT + meters * PX_PER_M

func _button_rect(id: String) -> Rect2:
	if id == "help": return Rect2(1140, 42, 48, 44)
	if id == "reset": return Rect2(1000, 117, 120, 42)
	if id == "map": return Rect2(1128, 117, 88, 42)
	if id == "allclear": return Rect2(545, 506, 190, 52)
	if id == "levelclear": return Rect2(545, 506, 190, 52)
	if id == "menu_start": return Rect2(500, 452, 280, 58)
	if id == "menu_map": return Rect2(500, 526, 280, 52)
	if id == "map_back": return Rect2(52, 42, 126, 44)
	return Rect2(1000, 692, 154, 48)

func _map_card_rect(index: int) -> Rect2:
	var col := index % 4
	var row := floori(float(index) / 4.0)
	return Rect2(132 + col * 258, 222 + row * 206, 232, 164)

func _draw() -> void:
	var size := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	if screen == "menu":
		_draw_menu()
		return
	if screen == "map":
		_draw_map()
		return
	_draw_header()
	_draw_level_picker()
	_draw_playfield()
	_draw_footer()
	if help_open:
		_draw_help()
	if all_clear_open:
		_draw_all_clear()
	elif level_clear_open:
		_draw_level_clear()

func _draw_menu() -> void:
	draw_string(font, Vector2(0, 146), "IMPULSE LAB", HORIZONTAL_ALIGNMENT_CENTER, 1280, 16, BLUE)
	draw_string(font, Vector2(0, 220), "운동량 · 충격량 퍼즐", HORIZONTAL_ALIGNMENT_CENTER, 1280, 36, INK)
	draw_string(font, Vector2(0, 260), "한 번의 밀기로 정확한 정지를 만들어 보세요", HORIZONTAL_ALIGNMENT_CENTER, 1280, 17, MUTED)
	var track := Rect2(255, 322, 770, 12)
	draw_rect(track, Color("d9e1e8"), true)
	draw_rect(Rect2(track.position.x, track.position.y, track.size.x * float(unlocked_level + 1) / float(level_data.size() + 1), track.size.y), BLUE, true)
	for i in range(4):
		var x := 340 + i * 200
		draw_rect(Rect2(x, 300, 42, 42), [Color("8eb6ff"), Color("ffcd78"), Color("a5dfc0"), Color("e9b4aa")][i], true, 8.0)
	draw_string(font, Vector2(290, 385), "기초 레벨  %d / 7  ·  누적 점수  %06d" % [mini(unlocked_level + 1, 7), total_score], HORIZONTAL_ALIGNMENT_CENTER, 700, 16, MUTED)
	_draw_button(_button_rect("menu_start"), "계속하기", true)
	_draw_button(_button_rect("menu_map"), "레벨 선택", false)
	draw_string(font, Vector2(190, 622), "레벨 1~7은 물리 퍼즐 기초 · 레벨 8부터 본편 캠페인", HORIZONTAL_ALIGNMENT_CENTER, 900, 14, MUTED)

func _draw_map() -> void:
	draw_string(font, Vector2(0, 75), "레벨 맵", HORIZONTAL_ALIGNMENT_CENTER, 1280, 28, INK)
	_draw_button(_button_rect("map_back"), "←  시작 화면", false)
	draw_string(font, Vector2(340, 116), "해금  %d / 8     ·     총점  %06d" % [mini(unlocked_level + 1, 8), total_score], HORIZONTAL_ALIGNMENT_CENTER, 600, 15, MUTED)
	for i in range(8):
		var card := _map_card_rect(i)
		var playable := i < level_data.size() and i <= unlocked_level
		var placeholder_open := i == 7 and i <= unlocked_level
		var fill := Color.WHITE if playable or placeholder_open else Color("e8edf1")
		draw_rect(card, fill, true, 18.0)
		if i == 7:
			draw_rect(Rect2(card.position.x + 18, card.position.y + 18, 62, 24), Color("7f8da0"), true)
			draw_string(font, Vector2(card.position.x + 22, card.position.y + 35), "본편", HORIZONTAL_ALIGNMENT_LEFT, 54, 11, Color.WHITE)
			draw_string(font, Vector2(card.position.x + 18, card.position.y + 82), "08  첫 번째 여정", HORIZONTAL_ALIGNMENT_LEFT, 200, 19, INK if placeholder_open else MUTED)
			draw_string(font, Vector2(card.position.x + 18, card.position.y + 119), "해금됨 · 제작 예정" if placeholder_open else "기초 레벨 7 완료 후 해금", HORIZONTAL_ALIGNMENT_LEFT, 205, 13, GREEN if placeholder_open else MUTED)
		else:
			var is_unlocked := i <= unlocked_level
			draw_string(font, Vector2(card.position.x + 18, card.position.y + 43), "LEVEL %02d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, 190, 12, BLUE if is_unlocked else MUTED)
			draw_string(font, Vector2(card.position.x + 18, card.position.y + 80), level_data[i].title if is_unlocked else "잠긴 레벨", HORIZONTAL_ALIGNMENT_LEFT, 196, 20, INK if is_unlocked else MUTED)
			var status := "★".repeat(best_stars[i]) if best_stars[i] > 0 else ("플레이 가능" if is_unlocked else "🔒  이전 레벨 필요")
			draw_string(font, Vector2(card.position.x + 18, card.position.y + 122), status, HORIZONTAL_ALIGNMENT_LEFT, 196, 15, ORANGE if best_stars[i] > 0 else (GREEN if is_unlocked else MUTED))
	draw_string(font, Vector2(190, 690), map_message, HORIZONTAL_ALIGNMENT_CENTER, 900, 16, BLUE)

func _draw_header() -> void:
	draw_string(font, Vector2(52, 55), "IMPULSE LAB", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, BLUE)
	draw_string(font, Vector2(52, 92), "운동량 · 충격량 퍼즐", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, INK)
	draw_string(font, Vector2(855, 61), "TOTAL  %06d" % total_score, HORIZONTAL_ALIGNMENT_RIGHT, 220, 15, MUTED)
	_draw_button(_button_rect("help"), "?", false)
	draw_line(Vector2(48, 103), Vector2(1232, 103), LINE, 1.0)

func _draw_level_picker() -> void:
	draw_string(font, Vector2(52, 144), "LEVEL", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, MUTED)
	for i in range(level_data.size()):
		var r := Rect2(220 + i * 110, 117, 102, 42)
		var active := i == level
		var is_unlocked := i <= unlocked_level
		draw_rect(r, BLUE if active else (Color.WHITE if is_unlocked else Color("e8edf1")), true, 12.0)
		var title := "%02d  %s" % [i + 1, level_data[i].title]
		draw_string(font, Vector2(r.position.x + 3, r.position.y + 26), title, HORIZONTAL_ALIGNMENT_CENTER, 96, 13, Color.WHITE if active else (INK if is_unlocked else MUTED))
		if best_stars[i] > 0:
			draw_string(font, Vector2(r.position.x + 3, r.position.y + 39), "★".repeat(best_stars[i]), HORIZONTAL_ALIGNMENT_CENTER, 96, 10, ORANGE)
	_draw_button(_button_rect("reset"), "↻  다시 시작", false)
	_draw_button(_button_rect("map"), "레벨 맵", false)

func _draw_playfield() -> void:
	var panel := Rect2(48, 174, 1184, 468)
	draw_rect(panel, Color.WHITE, true, 22.0)
	draw_string(font, Vector2(82, 215), "LEVEL %02d" % (level + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, BLUE)
	draw_string(font, Vector2(82, 249), _level().title, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, INK)
	draw_string(font, Vector2(82, 275), _level().subtitle, HORIZONTAL_ALIGNMENT_LEFT, 500, 14, MUTED)
	var mass_text := "상자 질량  1 kg + 1 kg" if _level().kind == "collision" or _level().kind == "final_combo" else "상자 질량  %s kg" % ("1 / 2" if _level().kind == "double" else str(_level().mass))
	draw_string(font, Vector2(900, 220), mass_text, HORIZONTAL_ALIGNMENT_RIGHT, 286, 14, MUTED)
	var friction_text := "감속도  얼음 1 / 일반 4 m/s²" if _level().kind == "ice" or _level().kind == "final_combo" else "바닥 감속도  %.0f m/s²" % _level().friction
	draw_string(font, Vector2(900, 245), friction_text, HORIZONTAL_ALIGNMENT_RIGHT, 286, 14, MUTED)
	_draw_track()
	_draw_boxes()
	_draw_metrics()

func _draw_track() -> void:
	var kind: String = _level().kind
	var lane_ys: Array = [536.0] if kind != "double" else [478.0, 548.0]
	for y in lane_ys:
		draw_line(Vector2(TRACK_LEFT - 20, y + BOX_H * 0.5), Vector2(TRACK_RIGHT, y + BOX_H * 0.5), Color("c9d2db"), 3.0)
		for i in range(0, 11):
			var x := TRACK_LEFT + i * PX_PER_M
			draw_line(Vector2(x, y + 24), Vector2(x, y + 31), Color("c9d2db"), 1.0)
			draw_string(font, Vector2(x - 8, y + 50), str(i), HORIZONTAL_ALIGNMENT_CENTER, 18, 10, MUTED)
		if kind == "ice" or kind == "final_combo":
			var ice_rect := Rect2(_x_to_screen(0.0), y - 26, PX_PER_M * 2.0, 66)
			draw_rect(ice_rect, Color("dff4fa"), true, 6.0)
			draw_string(font, Vector2(ice_rect.position.x + 12, y - 33), "얼음  ·  2 m", HORIZONTAL_ALIGNMENT_LEFT, 120, 11, Color("469db5"))
			_draw_target(y, _level().goal)
			if kind == "final_combo":
				draw_string(font, Vector2(_x_to_screen(float(_level().collision_x)) - 40, y - 48), "충돌 지점", HORIZONTAL_ALIGNMENT_CENTER, 80, 11, MUTED)
				var combo_wall_x := _x_to_screen(float(_level().wall_x))
				draw_rect(Rect2(combo_wall_x - 8, y - 40, 16, 62), Color("e9b4aa"), true, 4.0)
				draw_string(font, Vector2(combo_wall_x + 12, y - 43), "돌벽  30%", HORIZONTAL_ALIGNMENT_LEFT, 100, 11, RED)
		elif kind == "wall":
			_draw_target(y, _level().goal)
			var wx := _x_to_screen(float(_level().wall_x))
			draw_rect(Rect2(wx - 8, y - 40, 16, 62), Color("e9b4aa"), true, 4.0)
			var wall_name := "고무벽" if float(_level().rebound) >= 0.5 else "돌벽"
			var rebound_text := "%s  %.0f%%" % [wall_name, float(_level().rebound) * 100.0]
			draw_string(font, Vector2(wx + 12, y - 43), rebound_text, HORIZONTAL_ALIGNMENT_LEFT, 110, 11, RED)
		else:
			_draw_target(y, _level().goal)
	if _level().kind == "collision":
		draw_string(font, Vector2(_x_to_screen(float(_level().collision_x)) - 26, 456), "충돌", HORIZONTAL_ALIGNMENT_CENTER, 52, 11, MUTED)
	_draw_prediction()
	if dragging:
		var arrow_end := pointer
		arrow_end.y = drag_origin.y
		draw_line(drag_origin, arrow_end, BLUE, 4.0)
		_draw_arrow_head(arrow_end, BLUE)
		var value := clampf((arrow_end.x - drag_origin.x) / 11.0, 0.0, 10.0)
		draw_string(font, Vector2(drag_origin.x - 65, drag_origin.y - 34), "I  %.1f N·s" % value, HORIZONTAL_ALIGNMENT_CENTER, 130, 15, BLUE)

func _draw_target(y: float, x_m: float) -> void:
	var x := _x_to_screen(x_m)
	var target := Rect2(x - PX_PER_M * 0.5, y - 27, PX_PER_M, 55)
	# The full 1 m band is the allowed stopping zone; make its edges and center easy to spot.
	draw_rect(target, Color("c7f2dd"), true)
	draw_rect(target, GREEN, false, 3.0, true)
	draw_line(Vector2(target.position.x, y - 27), Vector2(target.position.x, y + 28), GREEN, 3.0)
	draw_line(Vector2(target.end.x, y - 27), Vector2(target.end.x, y + 28), GREEN, 3.0)
	draw_rect(Rect2(x - 3, y - 33, 6, 68), Color("167b57"), true)
	draw_line(Vector2(x, y - 52), Vector2(x, y - 34), Color("167b57"), 3.0)
	draw_colored_polygon(PackedVector2Array([Vector2(x, y - 52), Vector2(x + 17, y - 46), Vector2(x, y - 40)]), ORANGE)
	draw_rect(Rect2(x - 57, y - 82, 114, 25), Color("167b57"), true)
	draw_string(font, Vector2(x - 52, y - 64), "목표  %.1f m" % x_m, HORIZONTAL_ALIGNMENT_CENTER, 104, 13, Color.WHITE)

func _draw_boxes() -> void:
	for b in boxes:
		var center := Vector2(_x_to_screen(float(b.x)), float(b.y))
		var color: Color = Color("8eb6ff") if b.label == "P" else Color("ffcd78")
		if b.label == "C": color = Color("a5dfc0")
		var box_rect := Rect2(center.x - BOX_W * 0.5, center.y - BOX_H * 0.5, BOX_W, BOX_H)
		draw_rect(box_rect, color, true, 9.0)
		draw_rect(box_rect, Color("ffffff"), false, 2.0, true)
		draw_string(font, Vector2(center.x - 12, center.y + 5), b.label, HORIZONTAL_ALIGNMENT_CENTER, 24, 16, INK)
		if absf(float(b.v)) > 0.01:
			var dir := 1.0 if b.v > 0 else -1.0
			draw_line(Vector2(center.x + dir * 32, center.y), Vector2(center.x + dir * (32 + minf(absf(float(b.v)) * 6, 55)), center.y), ORANGE, 3.0)
			_draw_arrow_head(Vector2(center.x + dir * (32 + minf(absf(float(b.v)) * 6, 55)), center.y), ORANGE, dir)

func _draw_prediction() -> void:
	var mode: int = int(_level().predict)
	if mode == 0:
		return
	var b: Dictionary = boxes[0]
	if dragging:
		var power := clampf((pointer.x - drag_origin.x) / 11.0, 0.0, 10.0)
		var speed := power / float(b.mass)
		var stop_distance := speed * speed / (2.0 * float(_level().friction))
		var end_m := stop_distance
		if _level().kind == "ice":
			end_m = minf(speed * speed / 2.0, 2.0)
		elif _level().kind == "collision":
			end_m = 1.0
		elif _level().kind == "wall":
			end_m = minf(float(_level().wall_x) - float(b.x), stop_distance)
		var start := _x_to_screen(float(b.x))
		var finish := _x_to_screen(float(b.x) + end_m)
		for n in range(0, 14):
			var a := lerpf(start, finish, float(n) / 14.0)
			var c := lerpf(start, finish, float(n + 1) / 14.0)
			draw_line(Vector2(a, float(b.y) - 34), Vector2(c, float(b.y) - 34), Color("688cf5", 0.55), 3.0)
		draw_string(font, Vector2(start, float(b.y) - 45), "예상 정지점", HORIZONTAL_ALIGNMENT_LEFT, 100, 10, BLUE)
	elif absf(float(b.v)) > 0.01 and mode == 1 and (_level().kind != "wall" or b.v > 0.0):
		var end_m := float(_level().wall_x) if _level().kind == "wall" else minf(float(b.x) + (1.0 if _level().kind == "collision" else 3.0), 9.5)
		var end := _x_to_screen(end_m)
		draw_line(Vector2(_x_to_screen(float(b.x)), float(b.y) - 32), Vector2(end, float(b.y) - 32), Color("688cf5", 0.45), 2.0)

func _draw_metrics() -> void:
	var y := 624.0
	draw_line(Vector2(82, y - 14), Vector2(1198, y - 14), LINE, 1.0)
	var speed := 0.0
	for b in boxes:
		speed = maxf(speed, absf(float(b.v)))
	var px := 82.0
	var momentum := 0.0
	for b in boxes:
		momentum += float(b.mass) * float(b.v)
	var vals := ["충격량  %.1f N·s" % impulse, "운동량  %.1f kg·m/s" % momentum, "현재 속력  %.1f m/s" % speed, "밀기  %d회" % pushes]
	for value in vals:
		draw_string(font, Vector2(px, y + 5), value, HORIZONTAL_ALIGNMENT_LEFT, 230, 14, INK)
		px += 255.0

func _draw_footer() -> void:
	if completed:
		draw_rect(Rect2(52, 678, 900, 44), Color("e3f5ec"), true)
		draw_string(font, Vector2(52, 705), message, HORIZONTAL_ALIGNMENT_CENTER, 900, 15, GREEN)
	else:
		draw_string(font, Vector2(52, 701), message, HORIZONTAL_ALIGNMENT_LEFT, 900, 15, MUTED)
	_draw_button(_button_rect("next"), "다음 레벨  →", true)

func _draw_button(rect: Rect2, label: String, primary: bool) -> void:
	draw_rect(rect, BLUE if primary else Color("e9eef3"), true, 12.0)
	draw_string(font, Vector2(rect.position.x + 8, rect.position.y + rect.size.y * 0.65), label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 16, 14, Color.WHITE if primary else INK)

func _draw_arrow_head(point: Vector2, color: Color, direction := 1.0) -> void:
	var d := 1.0 if direction >= 0.0 else -1.0
	var points := PackedVector2Array([point, point + Vector2(-d * 10, -6), point + Vector2(-d * 10, 6)])
	draw_colored_polygon(points, color)

func _draw_help() -> void:
	var full := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, full), Color(0.04, 0.08, 0.12, 0.58))
	var card := Rect2(290, 220, 700, 350)
	draw_rect(card, Color.WHITE, true, 20.0)
	draw_string(font, Vector2(340, 274), "게임 방법", HORIZONTAL_ALIGNMENT_LEFT, -1, 25, INK)
	var lines := ["1. 상자를 눌러 가로 방향으로 드래그하면 충격량을 줘요.", "2. 충격량 I = 질량 m × 처음 속도 v예요.", "3. 바닥 마찰로 느려져 멈춘 위치가 목표에 들어오면 클리어!", "4. 목표를 지나쳤다면 멈춘 뒤 반대 방향으로 다시 밀 수 있어요.", "5. 목표 중심 ±0.2 m면 정밀 별, 기준 횟수 안이면 별 3개예요.", "", "화면 아무 곳이나 눌러 닫기"]
	for i in range(lines.size()):
		draw_string(font, Vector2(340, 322 + i * 31), lines[i], HORIZONTAL_ALIGNMENT_LEFT, 600, 15, MUTED if i < 6 else BLUE)

func _draw_all_clear() -> void:
	var full := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, full), Color(0.04, 0.08, 0.12, 0.66))
	var card := Rect2(380, 220, 520, 370)
	draw_rect(card, Color.WHITE, true)
	draw_string(font, Vector2(card.position.x, 286), "ALL CLEAR!", HORIZONTAL_ALIGNMENT_CENTER, card.size.x, 34, BLUE)
	draw_string(font, Vector2(card.position.x, 337), "%d개 레벨을 모두 클리어했어요!" % best_stars.size(), HORIZONTAL_ALIGNMENT_CENTER, card.size.x, 20, INK)
	var stars_total := 0
	for saved_stars in best_stars:
		stars_total += saved_stars
	draw_string(font, Vector2(card.position.x, 393), "획득 별  %d / %d" % [stars_total, best_stars.size() * 3], HORIZONTAL_ALIGNMENT_CENTER, card.size.x, 17, ORANGE)
	draw_string(font, Vector2(card.position.x, 428), "총점  %06d" % total_score, HORIZONTAL_ALIGNMENT_CENTER, card.size.x, 17, MUTED)
	_draw_button(_button_rect("allclear"), "레벨 맵으로", true)

func _draw_level_clear() -> void:
	var full := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, full), Color(0.04, 0.08, 0.12, 0.58))
	var card := Rect2(380, 220, 520, 370)
	draw_rect(card, Color.WHITE, true)
	draw_string(font, Vector2(card.position.x, 286), "LEVEL CLEAR!", HORIZONTAL_ALIGNMENT_CENTER, card.size.x, 30, GREEN)
	draw_string(font, Vector2(card.position.x, 337), "%02d  %s" % [level + 1, _level().title], HORIZONTAL_ALIGNMENT_CENTER, card.size.x, 20, INK)
	draw_string(font, Vector2(card.position.x, 396), "★".repeat(last_clear_stars), HORIZONTAL_ALIGNMENT_CENTER, card.size.x, 30, ORANGE)
	draw_string(font, Vector2(card.position.x, 438), "+%d점" % last_clear_score, HORIZONTAL_ALIGNMENT_CENTER, card.size.x, 20, MUTED)
	_draw_button(_button_rect("levelclear"), "다음 레벨  →", true)
