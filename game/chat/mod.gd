extends Node
# your-wife-niri-chat: вікно чату з героїнею (мод для yourwife-linux-niri).
# Відкривається одинарним кліком по героїні або гарячою клавішею (меню → «Гарячі клавіші» → «Чат»).
# Повідомлення йдуть фоновій службі yw-chat (файли в цій теці), відповідь приходить шматками.

var lk: Node                                  # linux_key.gd адаптації (кладе сам завантажувач модів)

const DIR := "user://mods/chat/"
const IN := DIR + "chat_in.jsonl"
const OUT := DIR + "chat_out.jsonl"
const STATUS := DIR + "chat_status.json"
const CHAR := DIR + "chat_char.txt"
const TITLE := "YW Chat"
const W := 440
const H := 600
const BUBBLE_W := 300

var _win: Window
var _list: VBoxContainer
var _scroll: ScrollContainer
var _input: LineEdit
var _send: Button
var _name_lbl: Label
var _state_lbl: Label
var _out_off := 0
var _next_id := 1
var _bubbles := {}          # id запиту -> Label відповіді
var _history: Array = []    # [{"who": "me"/"her", "text": ...}]
var _char_id := ""
var _char_name := ""
var _poll := 0.0
var _ticks := 0

# для тестів: yourwife mod chat debug_info / send_text ТЕКСТ
func debug_info() -> String:
	return "char=%s name=%s emoji=%s sys=%s" % [_char_id, _char_name, _emoji_path, OS.get_system_font_path("Noto Color Emoji")]

func send_text(text: String) -> String:
	if _win == null or not _win.visible:
		toggle()
	_input.text = text
	_on_send()
	return "sent"
var _theme_key := ""

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	lk.register_hotkey("chat", "Чат з героїнею", "Chat with the character", "Mod+Ctrl+M", toggle)
	lk.pet_clicked.connect(func(_pos): toggle())
	if FileAccess.file_exists(OUT):
		_out_off = FileAccess.open(OUT, FileAccess.READ).get_length()

# ───────────── вікно ─────────────
func toggle() -> void:
	if _win and _win.visible:
		_win.hide()
		return
	if _win == null:
		_build()
	_refresh_character()
	_restyle()
	_win.position = Vector2i.ZERO          # для Wine вікна стоять у (0,0); на екрані його ставить yw-chat
	_win.show()
	lk.report_window_size(_win)
	_win.grab_focus()
	_input.grab_focus.call_deferred()
	_scroll_down()

func _build() -> void:
	_win = Window.new()
	_win.title = TITLE
	_win.size = Vector2i(W, H)
	_win.min_size = Vector2i(W, H)
	_win.borderless = true
	_win.unresizable = true
	_win.visible = false
	_win.close_requested.connect(func(): _win.hide())
	_win.window_input.connect(func(e: InputEvent):
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			_win.hide())
	get_tree().root.add_child(_win)

	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_win.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	# шапка: ім'я героїні, стан бота, закрити
	var head := HBoxContainer.new()
	col.add_child(head)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", 0)
	head.add_child(names)
	_name_lbl = Label.new()
	_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	names.add_child(_name_lbl)
	_state_lbl = Label.new()
	names.add_child(_state_lbl)
	var close := Button.new()
	close.name = "Close"
	close.text = "×"
	close.flat = true
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(40, 40)
	close.pressed.connect(func(): _win.hide())
	head.add_child(close)
	col.add_child(HSeparator.new())

	# повідомлення
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	_scroll.add_child(_list)

	# поле вводу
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
	_send.focus_mode = Control.FOCUS_NONE
	_send.custom_minimum_size = Vector2(48, 44)
	_send.pressed.connect(_on_send)
	row.add_child(_send)

	for m in _history:
		_add_bubble(m["who"], m["text"])

func _restyle() -> void:
	var key := "%s|%s|%s" % [lk.theme_scheme(), lk.theme_accent().to_html(), lk.menu_color("second").to_html()]
	if key == _theme_key or _win == null:
		return
	_theme_key = key
	var panel: PanelContainer = _win.get_node("Panel")
	panel.add_theme_stylebox_override("panel", lk.menu_box("panel"))
	_font(_name_lbl, 700, 20, lk.menu_color("text"))
	_font(_input, 400, 17, lk.menu_color("text"))
	var acc: Color = lk.theme_accent()
	for b in [_send, _win.get_node("Panel").find_child("Close", true, false)]:
		_font(b, 700, 20, lk.menu_color("text"))
		b.add_theme_stylebox_override("normal", lk.menu_box("none"))
		b.add_theme_stylebox_override("hover", lk.menu_box("hover"))
		b.add_theme_stylebox_override("pressed", lk.menu_box("hover"))
	var field: StyleBoxFlat = lk._box(_bubble_color(false), 12, acc.darkened(0.2))
	field.content_margin_left = 12; field.content_margin_right = 12
	_input.add_theme_stylebox_override("normal", field)
	_input.add_theme_stylebox_override("focus", field)
	_input.add_theme_color_override("caret_color", acc)
	for b in _list.get_children():
		_style_bubble(b)
	_show_state()

# шрифти меню адаптації + кольорові емодзі (Claude їх любить, а в Noto Sans їх немає — були квадратики)
var _fonts := {}
var _emoji_path := ""
func _chat_font(weight: int) -> Font:
	if _fonts.has(weight):
		return _fonts[weight]
	var base: Font = lk._noto_font(weight)
	var f: Font = base
	var emoji: FontFile = null
	# Wine не завжди перелічує кольорові (CBDT) шрифти — тоді беремо файл напряму (Steam-контейнер: /run/host)
	for p in [OS.get_system_font_path("Noto Color Emoji"), "Z:/run/host/fonts/noto/NotoColorEmoji.ttf",
			"Z:/run/host/share/fonts/noto/NotoColorEmoji.ttf", "Z:/usr/share/fonts/noto/NotoColorEmoji.ttf"]:
		if p != "" and FileAccess.file_exists(p):
			emoji = lk._font_from(p)
			_emoji_path = p
			break
	if emoji and base is FontFile:
		f = (base as FontFile).duplicate()
		var fb: Array[Font] = []
		fb.assign(base.fallbacks)
		fb.append(emoji)
		f.fallbacks = fb
	_fonts[weight] = f
	return f

func _font(c: Control, weight: int, size: int, color: Color) -> void:
	c.add_theme_font_override("font", _chat_font(weight))
	c.add_theme_font_size_override("font_size", size)
	c.add_theme_color_override("font_color", color)

func _bubble_color(mine: bool) -> Color:
	var acc: Color = lk.theme_accent()
	if mine:
		return acc.darkened(0.15) if lk.theme_scheme() != "light" else acc.lightened(0.55)
	return lk.theme_panel_color()

# ───────────── повідомлення ─────────────
func _add_bubble(who: String, text: String) -> Label:
	var row := HBoxContainer.new()
	row.set_meta("who", who)
	row.alignment = BoxContainer.ALIGNMENT_END if who == "me" else BoxContainer.ALIGNMENT_BEGIN
	var box := PanelContainer.new()
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size.x = 40
	box.add_child(lbl)
	row.add_child(box)
	_list.add_child(row)
	_style_bubble(row)
	_fit_bubble(row)
	return lbl

func _style_bubble(row: Node) -> void:
	var mine: bool = row.get_meta("who") == "me"
	var box: PanelContainer = row.get_child(0)
	var sb: StyleBoxFlat = (lk._box(_bubble_color(mine), 14) as StyleBoxFlat).duplicate()
	sb.content_margin_left = 12; sb.content_margin_right = 12
	sb.content_margin_top = 8; sb.content_margin_bottom = 8
	box.add_theme_stylebox_override("panel", sb)
	var lbl: Label = box.get_child(0)
	var col: Color = lk.menu_color("text")
	if mine and lk.theme_scheme() != "light":
		col = Color.WHITE
	if row.get_meta("error", false):
		col = Color("#e5484d")
	_font(lbl, 400, 17, col)

# ширина хмаринки: за текстом, але не ширше BUBBLE_W
func _fit_bubble(row: Node) -> void:
	var lbl: Label = row.get_child(0).get_child(0)
	var f: Font = lbl.get_theme_font("font")
	var w := 0.0
	for line in lbl.text.split("\n"):
		w = maxf(w, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x)
	lbl.custom_minimum_size.x = clampf(w + 4, 24, BUBBLE_W)

func _on_send() -> void:
	var text := _input.text.strip_edges()
	if text == "":
		return
	_input.clear()
	_remember("me", text)
	_add_bubble("me", text)
	var rid := _next_id
	_next_id += 1
	var lbl := _add_bubble("her", "…")
	lbl.set_meta("fresh", true)
	_bubbles[rid] = lbl
	var f := FileAccess.open(IN, FileAccess.READ_WRITE) if FileAccess.file_exists(IN) else FileAccess.open(IN, FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(JSON.stringify({"type": "message", "id": rid, "text": text, "char": _char_name}))
		f.close()
	_scroll_down()

func _scroll_down() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if _scroll:
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)

func _remember(who: String, text: String) -> void:
	_history.append({"who": who, "text": text})
	if _history.size() > 200:
		_history = _history.slice(-200)
	_save_history()

# ───────────── відповіді й стан бота ─────────────
func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.1:
		return
	_poll = 0.0
	_read_out()
	if _win and _win.visible:
		_restyle()
		_ticks += 1
		if _ticks % 10 == 0:
			_show_state()
			_refresh_character()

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
		var m = JSON.parse_string(line)
		if typeof(m) != TYPE_DICTIONARY or not m.has("id") or m["id"] == null:
			continue
		var rid := int(m["id"])
		var lbl: Label = _bubbles.get(rid)
		if lbl == null or not is_instance_valid(lbl):
			continue
		match str(m.get("type")):
			"delta":
				if lbl.get_meta("fresh", false):
					lbl.text = ""
					lbl.set_meta("fresh", false)
				lbl.text += str(m.get("text", ""))
				_fit_bubble(lbl.get_parent().get_parent())
				scroll = true
			"done":
				_remember("her", lbl.text)
				_bubbles.erase(rid)
			"error":
				lbl.text = str(m.get("text", ""))
				var row := lbl.get_parent().get_parent()
				row.set_meta("error", true)
				_style_bubble(row)
				_fit_bubble(row)
				_bubbles.erase(rid)
				scroll = true
	if scroll:
		_scroll_down()
	_show_state()

func _show_state() -> void:
	if _state_lbl == null:
		return
	var st := {}
	if FileAccess.file_exists(STATUS):
		var d = JSON.parse_string(FileAccess.get_file_as_string(STATUS))
		if typeof(d) == TYPE_DICTIONARY:
			st = d
	var state := str(st.get("state", "offline"))
	var txt: String = {
		"ready": lk._t("● онлайн · Claude", "● online · Claude"),
		"thinking": lk._t("● пише…", "● typing…"),
		"starting": lk._t("● прокидається…", "● waking up…"),
		"login": lk._t("● увійди в Claude: claude auth login", "● sign in: claude auth login"),
		"error": "● " + str(st.get("detail", "error")),
	}.get(state, lk._t("● офлайн (служба yw-chat не запущена)", "● offline (yw-chat service is not running)"))
	_state_lbl.text = txt
	var ok := state in ["ready", "thinking"]
	_font(_state_lbl, 400, 14, lk.menu_color("second") if ok else lk.menu_color("dim"))

# ───────────── героїня й історія ─────────────
func _refresh_character() -> void:
	var pet: Node = lk._pet()
	if pet == null:
		return
	var cid := str(pet.get("_selected_character_id"))
	if cid == _char_id:
		return
	_char_id = cid
	_char_name = lk._t("Твоя дружина", "Your Wife")   # у вбудованих героїнь немає імен — лише назви костюмів
	if pet.has_method("_all_characters") and pet.has_method("_character_display_name"):
		for c in pet._all_characters():
			var id = c.get("id") if (c is Dictionary or c is Object) else null
			if str(id) == cid:
				var dn := str(pet._character_display_name(c)).strip_edges()
				if dn != "":
					_char_name = dn
				break
	var f := FileAccess.open(CHAR, FileAccess.WRITE)
	if f:
		f.store_string(_char_name)
		f.close()
	if _name_lbl:
		_name_lbl.text = _char_name
	_load_history()

func _hist_file() -> String:
	return DIR + "history_%s.json" % _char_id.validate_filename()

func _load_history() -> void:
	_history = []
	if FileAccess.file_exists(_hist_file()):
		var d = JSON.parse_string(FileAccess.get_file_as_string(_hist_file()))
		if typeof(d) == TYPE_ARRAY:
			_history = d
	if _list:
		for c in _list.get_children():
			c.queue_free()
		_bubbles.clear()
		for m in _history:
			_add_bubble(m["who"], m["text"])

func _save_history() -> void:
	var f := FileAccess.open(_hist_file(), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_history))
		f.close()
