extends Node
# yourwife-niri-chat: режим «Інтелект (Система чатів)» для yourwife-linux-niri.
# Вимкнений (за замовчуванням) — гра така, як після адаптації: лишається тільки перемикач у «Налаштуваннях».
# Увімкнений:
#  - клік по героїні або гаряча клавіша (меню → «Гарячі клавіші» → «Чат з героїнею») — вікно чату;
#  - пункт меню «Пам'ять»: джерела (Claude / ChatGPT / Gemini), персонажі (ім'я, вік, характер, моделі),
#    активний персонаж, історія чатів;
#  - у «Виберіть Символ» — лише моделі активного персонажа.
# Розмову веде фонова служба yw-chat (файли в цій теці).

var lk: Node                                  # linux_key.gd адаптації (кладе сам завантажувач модів)

const DIR := "user://mods/chat/"
const IN := DIR + "chat_in.jsonl"
const OUT := DIR + "chat_out.jsonl"
const STATUS := DIR + "chat_status.json"
const ENABLED := DIR + "enabled"
const SETTINGS := DIR + "mod_settings.json"
const TITLE := "YW Chat"
const MENU_ID := 9201
const W := 440
const H := 600
const BUBBLE_W := 300

var memory: Node                              # memory.gd — вікна «Пам'ять», «Новий персонаж», «Історія»
var _win: Window
var _list: VBoxContainer
var _scroll: ScrollContainer
var _input: LineEdit
var _send: Button
var _name_lbl: Label
var _state_lbl: Label
var _empty: Control
var _out_off := 0
var _next_id := 1
var _bubbles := {}          # id запиту -> Label відповіді
var _shown_pid := ""        # персонаж, чия історія зараз у вікні
var _poll := 0.0
var _ticks := 0
var _theme_key := ""
var status := {}            # останній chat_status.json від служби

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_next_id = int(Time.get_unix_time_from_system()) % 1000000 * 100   # унікальні id між запусками
	if FileAccess.file_exists(OUT):
		_out_off = FileAccess.open(OUT, FileAccess.READ).get_length()
	memory = load(DIR + "memory.gd").new()
	memory.set("m", self)
	add_child(memory)
	lk.register_settings_toggle("intellect", "Інтелект (Система чатів)", "Intelligence (chat system)",
		is_enabled, set_enabled)
	lk.pet_clicked.connect(func(_pos):
		if is_enabled():
			toggle())
	_apply_enabled()

# ───────────── режим «Інтелект» ─────────────
func is_enabled() -> bool:
	return FileAccess.file_exists(ENABLED)

func set_enabled(on: bool) -> void:
	if on:
		var f := FileAccess.open(ENABLED, FileAccess.WRITE)
		f.store_string("1")
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ENABLED))
	_apply_enabled()

func _apply_enabled() -> void:
	if is_enabled():
		lk.register_hotkey("chat", "Чат з героїнею", "Chat with the character", str(_setting("chat_key", "Mod+Ctrl+M")), toggle)
		lk.register_menu_item(MENU_ID, "Пам'ять", "Memory", func(): memory.open_memory())
		lk.character_filter = _allowed_models
		lk.register_settings_toggle("agent_emotions", "Персонаж сам змінює свої емоції", "Character changes her own emotions",
			func(): return bool(_setting("agent_emotions", false)), func(on): _set_setting("agent_emotions", on))
	else:
		var k: String = lk.get_hotkey("chat")
		if k != "":
			_set_setting("chat_key", k)          # запам'ятати, щоб повернути при наступному вмиканні
		lk.unregister_hotkey("chat")
		lk.unregister_menu_item(MENU_ID)
		lk.unregister_settings_toggle("agent_emotions")
		lk.character_filter = Callable()
		if _win:
			_win.hide()
		memory.close_all()

func _setting(k: String, def):
	var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS)) if FileAccess.file_exists(SETTINGS) else null
	return d.get(k, def) if typeof(d) == TYPE_DICTIONARY else def

func _set_setting(k: String, v) -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS)) if FileAccess.file_exists(SETTINGS) else null
	if typeof(d) != TYPE_DICTIONARY:
		d = {}
	d[k] = v
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()

# моделі активного персонажа — для «Виберіть Символ» (порожньо — показати всі)
func _allowed_models() -> Array:
	var p := persona(active_pid())
	return p.get("models", []) if not p.is_empty() else []

# ───────────── персонажі (дані — у теці мода, спільні зі службою) ─────────────
func active_pid() -> String:
	return FileAccess.get_file_as_string(DIR + "active.txt").strip_edges() if FileAccess.file_exists(DIR + "active.txt") else ""

func persona(pid: String) -> Dictionary:
	var path := DIR + "personas/%s/persona.json" % pid
	if pid == "" or not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if typeof(d) == TYPE_DICTIONARY else {}

func personas() -> Array:
	var out := []
	var d := DirAccess.open(DIR + "personas")
	if d:
		for pid in d.get_directories():
			var p := persona(pid)
			if not p.is_empty():
				out.append(p)
	out.sort_custom(func(a, b): return float(a.get("created", 0)) < float(b.get("created", 0)))
	return out

func save_persona(p: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(DIR + "personas/" + str(p["id"]))
	var f := FileAccess.open(DIR + "personas/%s/persona.json" % p["id"], FileAccess.WRITE)
	f.store_string(JSON.stringify(p, "\t"))
	f.close()

func history(pid: String) -> Array:
	var out := []
	var path := DIR + "personas/%s/history.jsonl" % pid
	if FileAccess.file_exists(path):
		for line in FileAccess.get_file_as_string(path).split("\n", false):
			var msg = JSON.parse_string(line)
			if typeof(msg) == TYPE_DICTIONARY:
				out.append(msg)
	return out

func set_active(pid: String) -> void:
	var f := FileAccess.open(DIR + "active.txt", FileAccess.WRITE)
	f.store_string(pid)
	f.close()
	_shown_pid = "-"
	_state = {}                                  # новий персонаж — стан і вигляд з нуля
	_state_pid = ""
	# героїня ще не одна з моделей персонажа — перевдягнути в першу
	var models: Array = persona(pid).get("models", [])
	var pet: Node = lk._pet()
	if pet and not models.is_empty() and not models.has(str(pet.get("_selected_character_id"))):
		var ids: Array = lk.character_ids()
		var idx := ids.find(models[0])
		var cm: PopupMenu = pet.find_child("CharacterMenu", true, false)
		if idx >= 0 and cm:
			lk.fade_switch(func(): cm.id_pressed.emit(idx))
	if _win and _win.visible:
		_reload_chat()

func command(obj: Dictionary) -> void:
	var f := FileAccess.open(IN, FileAccess.READ_WRITE) if FileAccess.file_exists(IN) else FileAccess.open(IN, FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(JSON.stringify(obj))
		f.close()

# назви моделей з меню гри («Дружина — матроська форма 2», імена з Майстерні) у порядку id героїнь
func model_names() -> Array:
	var ids: Array = lk.character_ids()
	var names := {}
	var pet: Node = lk._pet()
	var cm: PopupMenu = pet.find_child("CharacterMenu", true, false) if pet else null
	if cm:
		for i in cm.item_count:
			var id := cm.get_item_id(i)
			if not cm.is_item_separator(i) and id >= 0 and id < ids.size():
				names[id] = cm.get_item_text(i)
	var out := []
	for i in ids.size():
		out.append({"id": ids[i], "name": str(names.get(i, ids[i]))})
	return out

# ───────────── вигляд (спільне для всіх вікон мода) ─────────────
var _fonts := {}
func chat_font(weight: int) -> Font:
	if _fonts.has(weight):
		return _fonts[weight]
	var base: Font = lk._noto_font(weight)
	var f: Font = base
	var emoji: FontFile = null
	# Wine не перелічує кольорові (CBDT) шрифти — беремо файл напряму (Steam-контейнер: /run/host)
	for p in [OS.get_system_font_path("Noto Color Emoji"), "Z:/run/host/fonts/noto/NotoColorEmoji.ttf",
			"Z:/run/host/share/fonts/noto/NotoColorEmoji.ttf", "Z:/usr/share/fonts/noto/NotoColorEmoji.ttf"]:
		if p != "" and FileAccess.file_exists(p):
			emoji = lk._font_from(p)
			break
	if emoji and base is FontFile:
		f = (base as FontFile).duplicate()
		var fb: Array[Font] = []
		fb.assign(base.fallbacks)
		fb.append(emoji)
		f.fallbacks = fb
	_fonts[weight] = f
	return f

func font(c: Control, weight: int, size: int, color: Color) -> void:
	c.add_theme_font_override("font", chat_font(weight))
	c.add_theme_font_size_override("font_size", size)
	c.add_theme_color_override("font_color", color)

func style_button(b: Button, primary := false) -> void:
	var acc: Color = lk.theme_accent()
	font(b, 700 if primary else 500, 16, Color.WHITE if primary else lk.menu_color("text"))
	b.add_theme_color_override("font_hover_color", Color.WHITE if primary else lk.menu_color("hover_text"))
	b.add_theme_color_override("font_pressed_color", Color.WHITE if primary else lk.menu_color("hover_text"))
	b.add_theme_color_override("font_disabled_color", lk.menu_color("dim"))
	var n: StyleBoxFlat = (lk._box(acc if primary else lk.theme_panel_color(), 10) as StyleBoxFlat).duplicate()
	n.content_margin_left = 14; n.content_margin_right = 14
	n.content_margin_top = 6; n.content_margin_bottom = 6
	var h: StyleBoxFlat = n.duplicate()
	h.bg_color = acc.lightened(0.12) if primary else Color(acc.r, acc.g, acc.b, 0.28)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_stylebox_override("disabled", n)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE

func style_field(c: Control) -> void:
	var acc: Color = lk.theme_accent()
	var sb: StyleBoxFlat = (lk._box(lk.theme_panel_color(), 10, acc.darkened(0.2)) as StyleBoxFlat).duplicate()
	sb.content_margin_left = 10; sb.content_margin_right = 10
	sb.content_margin_top = 6; sb.content_margin_bottom = 6
	for s in ["normal", "focus", "read_only"]:
		c.add_theme_stylebox_override(s, sb)
	font(c, 400, 16, lk.menu_color("text"))
	c.add_theme_color_override("caret_color", acc)
	c.add_theme_color_override("font_placeholder_color", lk.menu_color("dim"))

# вікно в стилі меню: панель, заголовок, ×; повертає [Window, VBoxContainer для вмісту]
func make_window(title: String, heading: String, size: Vector2i) -> Array:
	var w := Window.new()
	w.title = title
	w.size = size
	w.min_size = size
	w.borderless = true
	w.unresizable = true
	w.visible = false
	w.close_requested.connect(func(): w.hide())
	w.window_input.connect(func(e: InputEvent):
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			w.hide())
	get_tree().root.add_child(w)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", lk.menu_box("panel"))
	w.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var t := Label.new()
	t.name = "Heading"
	t.text = heading
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	font(t, 700, 21, lk.menu_color("text"))
	head.add_child(t)
	var x := Button.new()
	x.text = "×"
	x.flat = true
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(40, 36)
	font(x, 700, 22, lk.menu_color("text"))
	x.pressed.connect(func(): w.hide())
	head.add_child(x)
	var sep := HSeparator.new()
	var ln := StyleBoxLine.new()
	ln.color = lk.menu_color("line")
	sep.add_theme_stylebox_override("separator", ln)
	col.add_child(sep)
	return [w, col]

func show_window(w: Window) -> void:
	if w.size != w.min_size:
		w.size = w.min_size                    # вікна мода фіксованого розміру (niri міг нав'язати інший)
	w.position = Vector2i.ZERO                 # для Wine вікна стоять у (0,0); на екрані їх ставить niri
	w.show()
	lk.report_window_size(w)
	w.grab_focus()

func section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	font(l, 700, 14, lk.menu_color("second"))
	return l

# ───────────── вікно чату ─────────────
func toggle() -> void:
	if not is_enabled():
		return
	if _win and _win.visible:
		_win.hide()
		game_event("Користувач закрив вікно чату.")
		return
	game_event("Користувач відкрив вікно чату.")
	if _win == null:
		_build()
	_theme_key = ""
	_restyle()
	_reload_chat()
	show_window(_win)
	_input.grab_focus.call_deferred()

func _build() -> void:
	var r := make_window(TITLE, "", Vector2i(W, H))
	_win = r[0]
	var col: VBoxContainer = r[1]
	_name_lbl = _win.find_child("Heading", true, false)
	_state_lbl = Label.new()
	col.add_child(_state_lbl)
	col.move_child(_state_lbl, 1)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	_scroll.add_child(_list)
	# немає персонажа — підказка й кнопка в «Пам'ять»
	var empty := VBoxContainer.new()
	empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	empty.alignment = BoxContainer.ALIGNMENT_CENTER
	empty.add_theme_constant_override("separation", 14)
	var el := Label.new()
	el.name = "Text"
	el.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	el.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty.add_child(el)
	var eb := Button.new()
	eb.name = "Go"
	eb.text = lk._t("Відкрити «Пам'ять»", "Open Memory")
	eb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	eb.pressed.connect(func(): memory.open_memory())
	empty.add_child(eb)
	col.add_child(empty)
	_empty = empty
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	_input = LineEdit.new()
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.custom_minimum_size.y = 44
	_input.placeholder_text = lk._t("Напиши їй…", "Write to her…")
	_input.text_submitted.connect(func(_t): _on_send())
	row.add_child(_input)
	_send = Button.new()
	_send.text = "→"
	_send.custom_minimum_size = Vector2(48, 44)
	_send.pressed.connect(_on_send)
	row.add_child(_send)

func _restyle() -> void:
	var key := "%s|%s|%s" % [lk.theme_scheme(), lk.theme_accent().to_html(), lk.menu_color("second").to_html()]
	if key == _theme_key or _win == null:
		return
	_theme_key = key
	(_win.get_node("Panel") as PanelContainer).add_theme_stylebox_override("panel", lk.menu_box("panel"))
	font(_name_lbl, 700, 21, lk.menu_color("text"))
	style_field(_input)
	_input.add_theme_font_size_override("font_size", 17)
	style_button(_send, true)
	style_button(_empty.get_node("Go"), true)
	font(_empty.get_node("Text"), 400, 16, lk.menu_color("dim"))
	for b in _list.get_children():
		_style_bubble(b)
	_show_state()

func bubble_color(mine: bool) -> Color:
	var acc: Color = lk.theme_accent()
	if mine:
		return acc.darkened(0.15) if lk.theme_scheme() != "light" else acc.lightened(0.55)
	return lk.theme_panel_color()

func _reload_chat() -> void:
	var pid := active_pid()
	var p := persona(pid)
	_name_lbl.text = str(p.get("name", lk._t("Немає персонажа", "No character")))
	var has := not p.is_empty()
	_scroll.visible = has
	_input.get_parent().visible = has
	_empty.visible = not has
	(_empty.get_node("Text") as Label).text = lk._t(
		"Створи персонажа: ім'я, характер, моделі — і з ким вона говоритиме (Claude, ChatGPT, Gemini).",
		"Create a character: name, personality, models and which AI she talks through.")
	if pid == _shown_pid:
		return
	_shown_pid = pid
	for c in _list.get_children():
		c.queue_free()
	_bubbles.clear()
	if not has:
		return
	var h := history(pid)
	for msg in h:
		add_bubble(_list, str(msg.get("who")), str(msg.get("text", "")))
	if h.is_empty():
		# перше відкриття — вона починає розмову сама
		var rid := _next_id
		_next_id += 1
		var lbl := add_bubble(_list, "her", "…")
		lbl.set_meta("fresh", true)
		_bubbles[rid] = lbl
		command({"type": "greet", "id": rid})
	_scroll_down()

func add_bubble(list: VBoxContainer, who: String, text: String, max_w := BUBBLE_W) -> Label:
	var row := HBoxContainer.new()
	row.set_meta("who", who)
	row.alignment = BoxContainer.ALIGNMENT_END if who == "me" else BoxContainer.ALIGNMENT_BEGIN
	var box := PanelContainer.new()
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(lbl)
	row.add_child(box)
	list.add_child(row)
	_style_bubble(row)
	fit_bubble(row, max_w)
	return lbl

func _style_bubble(row: Node) -> void:
	var mine: bool = row.get_meta("who") == "me"
	var box: PanelContainer = row.get_child(0)
	var sb: StyleBoxFlat = (lk._box(bubble_color(mine), 14) as StyleBoxFlat).duplicate()
	sb.content_margin_left = 12; sb.content_margin_right = 12
	sb.content_margin_top = 8; sb.content_margin_bottom = 8
	box.add_theme_stylebox_override("panel", sb)
	var col: Color = lk.menu_color("text")
	if mine and lk.theme_scheme() != "light":
		col = Color.WHITE
	if row.get_meta("error", false):
		col = Color("#e5484d")
	font(box.get_child(0), 400, 17, col)

# ширина хмаринки: за текстом, але не ширше max_w
func fit_bubble(row: Node, max_w := BUBBLE_W) -> void:
	var lbl: Label = row.get_child(0).get_child(0)
	var f: Font = lbl.get_theme_font("font")
	var w := 0.0
	for line in lbl.text.split("\n"):
		w = maxf(w, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x)
	lbl.custom_minimum_size.x = clampf(w + 4, 24, max_w)

func _on_send() -> void:
	var text := _input.text.strip_edges()
	if text == "":
		return
	_input.clear()
	add_bubble(_list, "me", text)
	var rid := _next_id
	_next_id += 1
	var lbl := add_bubble(_list, "her", "…")
	lbl.set_meta("fresh", true)
	_bubbles[rid] = lbl
	command({"type": "message", "id": rid, "text": text})
	_scroll_down()

func _scroll_down() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if _scroll:
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)

# ───────────── відповіді й стан служби ─────────────
func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.1:
		return
	_poll = 0.0
	_ticks += 1
	_read_out()
	if _ticks % 5 == 0:
		_read_status()
		_watch_state()
	if _win and _win.visible:
		_restyle()
		if _ticks % 10 == 0 and active_pid() != _shown_pid:
			_reload_chat()

func _read_status() -> void:
	if FileAccess.file_exists(STATUS):
		var d = JSON.parse_string(FileAccess.get_file_as_string(STATUS))
		if typeof(d) == TYPE_DICTIONARY:
			status = d
	_show_state()
	memory.on_status()

func _read_out() -> void:
	if not FileAccess.file_exists(OUT):
		return
	var f := FileAccess.open(OUT, FileAccess.READ)
	var n := f.get_length()
	if n < _out_off:
		_out_off = 0                     # служба почала нову сесію
	if n == _out_off:
		return
	f.seek(_out_off)
	var data := f.get_buffer(n - _out_off).get_string_from_utf8()
	_out_off = n
	var scroll := false
	for line in data.split("\n", false):
		var msg = JSON.parse_string(line)
		if typeof(msg) == TYPE_DICTIONARY and msg.get("type") == "emotions":
			_agent_emotions(msg)
			continue
		if typeof(msg) != TYPE_DICTIONARY or msg.get("id") == null:
			continue
		var lbl: Label = _bubbles.get(int(msg["id"]))
		if lbl == null or not is_instance_valid(lbl):
			continue
		match str(msg.get("type")):
			"delta":
				if lbl.get_meta("fresh", false):
					lbl.text = ""
					lbl.set_meta("fresh", false)
				lbl.text += str(msg.get("text", ""))
				fit_bubble(lbl.get_parent().get_parent())
				scroll = true
			"done":
				lbl.text = lbl.text.strip_edges()
				fit_bubble(lbl.get_parent().get_parent())
				_bubbles.erase(int(msg["id"]))
			"error":
				lbl.text = str(msg.get("text", ""))
				var row := lbl.get_parent().get_parent()
				row.set_meta("error", true)
				_style_bubble(row)
				fit_bubble(row)
				_bubbles.erase(int(msg["id"]))
				scroll = true
	if scroll:
		_scroll_down()

func source_label(sid: String) -> String:
	return str(status.get("sources", {}).get(sid, {}).get("label", sid))

func _show_state() -> void:
	if _state_lbl == null:
		return
	var state := str(status.get("state", "offline"))
	var src := source_label(str(persona(active_pid()).get("source", "")))
	var txt: String = {
		"ready": lk._t("● онлайн · ", "● online · ") + src,
		"thinking": lk._t("● пише… · ", "● typing… · ") + src,
		"starting": lk._t("● прокидається…", "● waking up…"),
		"login": "● " + str(status.get("detail", "")),
		"nopersona": lk._t("● немає активного персонажа", "● no active character"),
	}.get(state, lk._t("● офлайн (служба yw-chat не запущена)", "● offline (yw-chat service is not running)"))
	_state_lbl.text = txt
	font(_state_lbl, 400, 14, lk.menu_color("second") if state in ["ready", "thinking"] else lk.menu_color("dim"))

# ───────────── для тестів з терміналу: yourwife mod chat МЕТОД [АРГ] ─────────────
func send_text(text: String) -> String:
	if _win == null or not _win.visible:
		toggle()
	_input.text = text
	_on_send()
	return "sent"

func debug_info() -> String:
	return "enabled=%s active=%s personas=%d status=%s" % [is_enabled(), active_pid(), personas().size(), str(status.get("state"))]

func enable(on: String) -> String:
	set_enabled(on in ["1", "true", "on"])
	return "enabled=%s" % is_enabled()

func open(which: String) -> String:
	match which:
		"memory": memory.open_memory()
		"new": memory.open_new_persona()
		"history": memory.open_history()
		"chat": toggle()
	return "opened " + which

func test_create(name: String) -> String:
	memory.open_new_persona()
	memory._np["name"] = name
	memory._create()
	return "active=" + active_pid()

func debug_windows() -> String:
	var o := []
	for w in get_tree().root.find_children("*", "Window", true, false):
		if w.visible or w.size.x >= 1000:
			o.append("%s[%s] vis=%s pos=%s size=%s path=%s" % [w.title, w.get_class(), w.visible, w.position, w.size, str(w.get_path()).right(60)])
	o.append("root ds_pos=%s" % DisplayServer.window_get_position())
	return " | ".join(o)

# діагностика миші: yourwife mod chat mouse_debug 1 — кожне вікно гри пише свої події миші в mouse_debug.txt
var _mdbg: FileAccess
func mouse_debug(on: String) -> String:
	if on == "1":
		_mdbg = FileAccess.open(DIR + "mouse_debug.txt", FileAccess.WRITE)
		for w in [get_tree().root] + get_tree().root.find_children("*", "Window", true, false):
			var ww: Window = w
			if not ww.window_input.is_connected(_mdbg_ev.bind(ww)):
				ww.window_input.connect(_mdbg_ev.bind(ww))
		return "on"
	_mdbg = null
	return "off"

func _mdbg_ev(e: InputEvent, w: Window) -> void:
	if _mdbg == null or not (e is InputEventMouse):
		return
	var hv := FileAccess.get_file_as_string("user://linux_hover.txt")
	_mdbg.store_line("%d %s %s pos=%s pass=%s hover=%s" % [Time.get_ticks_msec(), w.title.left(14), e.get_class().replace("InputEventMouse", ""),
		e.position, w.mouse_passthrough, hv.left(14)])
	_mdbg.flush()

# ───────────── Журнал гри для персонажа й знімок його вигляду ─────────────
# Активний персонаж знає, що відбувається з ним у грі: запуск і закриття гри (пише служба), зміна
# моделі, емоції, розмір, приховування, закріплення, вікно чату. Події пишемо лише для активного
# персонажа — про інших він нічого не знає. Коли героїня вперше з'являється в одній із моделей
# персонажа, робимо знімок вікна (PNG з прозорим фоном) — служба показує його ШІ, і той описує свій вигляд.
var _state := {}
var _state_pid := ""
var _model_since := 0

func game_event(text: String) -> void:
	if is_enabled() and active_pid() != "":
		command({"type": "event", "text": text})

func _model_name(cid: String) -> String:
	for md in model_names():
		if md["id"] == cid:
			return str(md["name"])
	return cid

func _watch_state() -> void:
	if _ticks % 20 == 0:
		ensure_model_info()
	var pid := active_pid()
	var pet: Node = lk._pet()
	if not is_enabled() or pid == "" or pet == null:
		return
	var st := {
		"model": str(pet.get("_selected_character_id")),
		"emotions": (lk.get("_active") as Array).duplicate(),
		"hidden": bool(pet.get("_character_hidden")),
		"locked": bool(lk.get("_locked")),
		"scale": int(round(float(pet.get("_character_scale")) * 100)),
	}
	if pid != _state_pid:
		_state_pid = pid
		_state = {}
	if st == _state:
		return
	var old := _state
	_state = st
	var mname := _model_name(st["model"])
	if old.is_empty():
		pass
	else:
		if old["model"] != st["model"]:
			game_event("Твою модель змінено: «%s» → «%s»." % [_model_name(old["model"]), mname])
			_model_since = Time.get_ticks_msec()
		var who := "Ти сама " if Time.get_ticks_msec() - _agent_emo_ms < 1500 else ""
		for e in st["emotions"]:
			if not (old["emotions"] as Array).has(e):
				game_event((who + "увімкнула емоцію/вираз «%s»." if who != "" else "Увімкнено емоцію/вираз «%s».") % e)
		for e in old["emotions"]:
			if not (st["emotions"] as Array).has(e):
				game_event((who + "вимкнула емоцію/вираз «%s»." if who != "" else "Вимкнено емоцію/вираз «%s».") % e)
		if old["hidden"] != st["hidden"]:
			game_event("Тебе приховали з екрана." if st["hidden"] else "Тебе знову показали на екрані.")
		if old["locked"] != st["locked"]:
			game_event("Тебе закріпили на поточному робочому столі." if st["locked"] else "Тебе відкріпили: знову ходиш за користувачем по робочих столах.")
		if old["scale"] != st["scale"]:
			game_event("Твій розмір на екрані змінено: %d%% → %d%%." % [old["scale"], st["scale"]])
	var groups := []
	for g in lk.expr_groups():
		groups.append({"name": g["name"], "items": g["items"]})
	command({"type": "state", "model": st["model"], "model_name": mname, "emotions": st["emotions"],
		"hidden": st["hidden"], "locked": st["locked"], "scale": st["scale"], "groups": groups})

# ───────────── Вигляд і емоції персонажа — з файлів моделі ─────────────
# Для кожної моделі персонажа служба читає файли моделі: model3.json, *.cdi3.json (людські назви параметрів
# і частин), *.exp3.json (що змінює кожна емоція), атласи текстур і прев'ю — і просить ШІ описати вигляд
# та кожну емоцію. Моделі з Майстерні служба читає сама; вбудовані лежать у пакеті гри (res://), тож їхні
# файли ми копіюємо в теку персонажа (у потоці, щоб гра не підвисала). Робиться одразу для всіх моделей
# персонажа — при створенні, а для вже створених — при запуску; нові моделі підхоплюються так само.
var _requested := {}
var _export_thread: Thread

func ensure_model_info() -> void:
	if not is_enabled() or (_export_thread and _export_thread.is_alive()):
		return
	var chars := {}
	for c in lk._pet()._all_characters():
		chars[str(c.get("id"))] = c
	for p in personas():
		var pid: String = p["id"]
		for cid in p.get("models", []):
			var key := "%s|%s" % [pid, cid]
			if _requested.has(key) or FileAccess.file_exists(DIR + "personas/%s/look/%s.json" % [pid, str(cid).validate_filename()]):
				continue
			var entry = chars.get(cid)
			if entry == null:
				continue
			_requested[key] = true
			var path := str(entry.get("model"))
			if path.begins_with("res://"):
				_export_thread = Thread.new()
				_export_thread.start(_export_builtin.bind(pid, str(cid), path))
				return                                       # по одній вбудованій моделі за раз
			command({"type": "model_info", "persona": pid, "model": cid, "model_name": _model_name(cid), "path": path})

# у потоці: файли вбудованої моделі з пакета гри -> тека персонажа (текстури зменшені до 1024)
func _export_builtin(pid: String, cid: String, path: String) -> void:
	var rel := "personas/%s/look/%s_files" % [pid, cid.validate_filename()]
	var out := DIR + rel
	DirAccess.make_dir_recursive_absolute(out)
	var dir := path.get_base_dir()
	var mj = JSON.parse_string(FileAccess.get_file_as_string(path))
	var f := FileAccess.open(out + "/model.model3.json", FileAccess.WRITE)
	f.store_string(FileAccess.get_file_as_string(path))
	f.close()
	if typeof(mj) == TYPE_DICTIONARY:
		var refs: Dictionary = mj.get("FileReferences", {})
		var di := str(refs.get("DisplayInfo", ""))
		if di != "":
			var cf := FileAccess.open(out + "/model.cdi3.json", FileAccess.WRITE)
			cf.store_string(FileAccess.get_file_as_string(dir.path_join(di)))
			cf.close()
		var i := 0
		for t in refs.get("Textures", []):
			var tex = load(dir.path_join(str(t)))
			if tex is Texture2D:
				var img: Image = (tex as Texture2D).get_image()
				if img and not img.is_empty():
					if img.is_compressed():
						img.decompress()
					if img.get_width() > 1024:
						img.resize(1024, int(img.get_height() * 1024.0 / img.get_width()), Image.INTERPOLATE_BILINEAR)
					img.save_png(out + "/texture_%02d.png" % i)
					i += 1
		for e in mj.get("FileReferences", {}).get("Expressions", []):
			var ef := str(e.get("File", ""))
			if ef != "":
				var xf := FileAccess.open(out + "/" + ef.get_file(), FileAccess.WRITE)
				xf.store_string(FileAccess.get_file_as_string(dir.path_join(ef)))
				xf.close()
	_export_done.call_deferred(pid, cid, rel)

func _export_done(pid: String, cid: String, rel: String) -> void:
	_export_thread.wait_to_finish()
	# прев'ю у вбудованих моделей немає: якщо модель зараз на екрані — один знімок (без перемикання емоцій)
	var pet: Node = lk._pet()
	var shown := pet and str(pet.get("_selected_character_id")) == cid and not bool(pet.get("_character_hidden"))
	var note := ""
	if shown:
		var img: Image = get_tree().root.get_texture().get_image()
		if img and not img.is_empty():
			img.save_png(DIR + rel + "/preview.png")
			var emo := ", ".join(PackedStringArray(lk.get("_active")))
			note = "на знімку ввімкнені емоції: " + emo if emo != "" else ""
	command({"type": "model_info", "persona": pid, "model": cid, "model_name": _model_name(cid), "files": rel, "preview_note": note})

# ───────────── Персонаж сам змінює свої емоції (перемикач у «Налаштуваннях») ─────────────
# Служба вирізає з відповіді ШІ рядок ⟦емоції: +Назва, -Назва⟧ і надсилає сюди {"type":"emotions",...}.
var _agent_emo_ms := 0

func _agent_emotions(msg: Dictionary) -> void:
	if not is_enabled() or not bool(_setting("agent_emotions", false)):
		return
	var known := {}
	for g in lk.expr_groups():
		for it in g["items"]:
			known[str(it).to_lower()] = str(it)
	var act: Array = lk.get("_active")
	if msg.get("reset", false):
		act.clear()
	for n in msg.get("remove", []):
		var k = known.get(str(n).to_lower())
		if k != null:
			act.erase(k)
	for n in msg.get("add", []):
		var k = known.get(str(n).to_lower())
		if k != null and not act.has(k):
			act.append(k)
	_agent_emo_ms = Time.get_ticks_msec()
	lk._rebuild_expr()
	lk._save_expr()

