extends Node
# your-wife-niri-chat: вікна «Пам'ять», «Новий персонаж» та «Історія чатів».
# (Без OptionButton: під Wine його список — окреме X-вікно без назви, яке niri-pin вважає меню гри.
#  Вибір — кнопками-«чипами».)

var m: Node                     # mod.gd

# джерела: id, назва, чи вже працює в моді
const SOURCES := [
	["claude", "Claude", true], ["chatgpt", "ChatGPT", true], ["gemini", "Gemini", true],
	["deepseek", "DeepSeek", false], ["grok", "Grok", false], ["mistral", "Mistral", false],
	["ollama", "Ollama (локальні моделі)", false],
]
const CHARACTERS := [
	["tsundere", "Цундере"], ["deredere", "Дередере"], ["custom", "Свій промпт"], ["edit", "Базовий + переписати"],
]

var _mem_win: Window
var _src_box: VBoxContainer
var _src_pick: Control
var _src_sig := ""
var _new_win: Window
var _hist_win: Window

func close_all() -> void:
	for w in [_mem_win, _new_win, _hist_win]:
		if w:
			w.hide()

func _fresh(old: Window) -> void:
	if old:
		old.queue_free()

# ───────────── спільні елементи ─────────────
func _label(text: String, size := 16, dim := false, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	m.font(l, 400, size, m.lk.menu_color("dim") if dim else m.lk.menu_color("text"))
	return l

func _button(text: String, cb: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	m.style_button(b, primary)
	return b

# рядок «чипів»: options = [[id, підпис, доступний], ...]; selected — id (або масив id, якщо multi)
func _chips(options: Array, selected, on_change: Callable, multi := false) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	var state := {"sel": selected}
	var buttons := []
	var paint := func():
		for b in buttons:
			var on: bool = (b.get_meta("id") in state.sel) if multi else (b.get_meta("id") == state.sel)
			m.style_button(b, on)
	for o in options:
		var b := Button.new()
		b.text = str(o[1])
		b.set_meta("id", o[0])
		b.disabled = o.size() > 2 and not o[2]
		b.pressed.connect(func():
			if multi:
				var arr: Array = state.sel
				if arr.has(o[0]):
					arr.erase(o[0])
				else:
					arr.append(o[0])
			else:
				state.sel = o[0]
			paint.call()
			on_change.call(state.sel))
		buttons.append(b)
		flow.add_child(b)
	paint.call()
	return flow

func _scroll(child: Control, min_h := 0) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size.y = min_h
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s

# ───────────── «Пам'ять» ─────────────
func open_memory() -> void:
	_fresh(_mem_win)
	var r: Array = m.make_window("YW Пам'ять", m.lk._t("Пам'ять", "Memory"), Vector2i(620, 720))
	_mem_win = r[0]
	var col: VBoxContainer = r[1]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	col.add_child(_scroll(body))

	# ти
	body.add_child(m.section(m.lk._t("ТИ", "YOU")))
	var me := LineEdit.new()
	me.placeholder_text = m.lk._t("Як персонажі мають тебе називати (ім'я)", "What characters should call you")
	me.text = str(_profile().get("user_name", ""))
	me.custom_minimum_size.y = 40
	m.style_field(me)
	me.text_changed.connect(func(t): _save_profile({"user_name": t.strip_edges()}))
	body.add_child(me)

	# джерела
	body.add_child(m.section(m.lk._t("ДЖЕРЕЛА (ШІ)", "SOURCES (AI)")))
	_src_box = VBoxContainer.new()
	_src_box.add_theme_constant_override("separation", 6)
	body.add_child(_src_box)
	_src_sig = ""
	_fill_sources()
	body.add_child(_button(m.lk._t("+ Підключити джерело", "+ Connect a source"), func():
		_src_pick.visible = not _src_pick.visible))
	var pick := VBoxContainer.new()
	pick.visible = false
	pick.add_child(_label(m.lk._t("Вибери ШІ. Якщо потрібен вхід — відкриється термінал: увійди своїм акаунтом.",
		"Pick an AI. If you need to sign in, a terminal opens: sign in with your account."), 14, true, true))
	var opts := []
	for s in SOURCES:
		opts.append([s[0], s[1] + ("" if s[2] else m.lk._t("  (скоро)", "  (soon)")), s[2]])
	pick.add_child(_chips(opts, "", func(sid):
		m.command({"type": "connect", "source": sid})
		_src_pick.visible = false))
	_src_pick = pick
	body.add_child(pick)

	# персонажі
	body.add_child(m.section(m.lk._t("ПЕРСОНАЖІ", "CHARACTERS")))
	var active: String = m.active_pid()
	var list: Array = m.personas()
	if list.is_empty():
		body.add_child(_label(m.lk._t("Ще немає жодного персонажа.", "No characters yet."), 15, true))
	for p in list:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var is_on: bool = p["id"] == active
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nm := Label.new()
		nm.text = ("● " if is_on else "○ ") + str(p.get("name"))
		m.font(nm, 700, 17, m.lk.menu_color("hover_text") if is_on else m.lk.menu_color("text"))
		info.add_child(nm)
		var ch: String = {"tsundere": "цундере", "deredere": "дередере", "custom": "свій характер",
			"edit": "свій характер"}.get(str(p.get("character")), "")
		info.add_child(_label("%s · %d р. · %s · %s: %d" % [m.source_label(str(p.get("source"))), int(p.get("age", 0)),
			ch, m.lk._t("моделей", "models"), (p.get("models", []) as Array).size()], 13, true))
		row.add_child(info)
		if not is_on:
			var pid: String = p["id"]
			row.add_child(_button(m.lk._t("Зробити активним", "Make active"), func():
				m.set_active(pid)
				open_memory()))
		else:
			row.add_child(_label(m.lk._t("активний", "active"), 14, true))
		body.add_child(row)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	btns.add_child(_button(m.lk._t("+ Новий персонаж", "+ New character"), open_new_persona, true))
	btns.add_child(_button(m.lk._t("Історія чатів", "Chat history"), open_history))
	body.add_child(btns)
	m.show_window(_mem_win)

func _fill_sources() -> void:
	if _src_box == null or not is_instance_valid(_src_box):
		return
	var srcs: Dictionary = m.status.get("sources", {})
	var sig := JSON.stringify(srcs)
	if sig == _src_sig:
		return
	_src_sig = sig
	for c in _src_box.get_children():
		c.queue_free()
	var any := false
	for s in SOURCES:
		var st: Dictionary = srcs.get(s[0], {})
		if not st.get("connected", false) and not st.get("connecting", false):
			continue
		any = true
		var row := HBoxContainer.new()
		var t := "● %s — " % s[1]
		if st.get("connected", false):
			t += m.lk._t("підключено", "connected") if st.get("authed", true) != false else m.lk._t("вхід злетів — підключи ще раз", "signed out — connect again")
		else:
			t += m.lk._t("чекаю на вхід у терміналі…", "waiting for sign-in in the terminal…")
		var l := _label(t, 16)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		if st.get("connected", false):
			var sid: String = s[0]
			row.add_child(_button(m.lk._t("Відключити", "Disconnect"), func(): m.command({"type": "disconnect", "source": sid})))
		_src_box.add_child(row)
	if not any:
		_src_box.add_child(_label(m.lk._t("Жодного ще не підключено.", "None connected yet."), 15, true))

func on_status() -> void:
	if _mem_win and _mem_win.visible:
		_fill_sources()
	if _new_win and _new_win.visible and _new_src_sig != JSON.stringify(_connected()):
		_refresh_new_sources()

func _profile() -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string(m.DIR + "profile.json")) if FileAccess.file_exists(m.DIR + "profile.json") else null
	return d if typeof(d) == TYPE_DICTIONARY else {}

func _save_profile(upd: Dictionary) -> void:
	var p := _profile()
	p.merge(upd, true)
	var f := FileAccess.open(m.DIR + "profile.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(p))
	f.close()

func _connected() -> Array:
	var out := []
	var srcs: Dictionary = m.status.get("sources", {})
	for s in SOURCES:
		if srcs.get(s[0], {}).get("connected", false):
			out.append([s[0], s[1], true])
	return out

# ───────────── «Новий персонаж» ─────────────
var _np := {}
var _new_src_box: VBoxContainer
var _new_src_sig := ""
var _prompt_edit: TextEdit
var _base_row: Control
var _err: Label

func open_new_persona() -> void:
	_fresh(_new_win)
	var r: Array = m.make_window("YW Новий персонаж", m.lk._t("Новий персонаж", "New character"), Vector2i(640, 840))
	_new_win = r[0]
	var col: VBoxContainer = r[1]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	col.add_child(_scroll(body))
	var pet: Node = m.lk._pet()
	_np = {"source": "", "name": "", "age": 22, "character": "tsundere", "base": "tsundere",
		"models": [str(pet.get("_selected_character_id"))] if pet else []}

	body.add_child(m.section(m.lk._t("ДЖЕРЕЛО ЧАТУ (ШІ)", "CHAT SOURCE (AI)")))
	_new_src_box = VBoxContainer.new()
	body.add_child(_new_src_box)
	_refresh_new_sources()

	body.add_child(m.section(m.lk._t("ІМ'Я ПЕРСОНАЖА", "CHARACTER NAME")))
	var nm := LineEdit.new()
	nm.placeholder_text = m.lk._t("Напр. Аріна", "e.g. Arina")
	nm.custom_minimum_size.y = 40
	m.style_field(nm)
	nm.text_changed.connect(func(t): _np["name"] = t.strip_edges())
	body.add_child(nm)

	body.add_child(m.section(m.lk._t("ВІК", "AGE")))
	var age := SpinBox.new()
	age.min_value = 18                     # лише дорослі персонажі
	age.max_value = 120
	age.value = 22
	age.suffix = m.lk._t("років", "years")
	age.custom_minimum_size = Vector2(180, 40)
	age.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	m.style_field(age.get_line_edit())
	age.value_changed.connect(func(v): _np["age"] = int(v))
	body.add_child(age)

	body.add_child(m.section(m.lk._t("МОДЕЛЬКИ (можна кілька)", "MODELS (several allowed)")))
	var mopts := []
	for md in m.model_names():
		mopts.append([md["id"], md["name"], true])
	var models := _chips(mopts, _np["models"], func(sel): _np["models"] = sel, true)
	body.add_child(_scroll(models, 210))

	body.add_child(m.section(m.lk._t("ХАРАКТЕР (початковий — далі він змінюватиметься в розмовах)",
		"PERSONALITY (initial — it will evolve in conversations)")))
	body.add_child(_chips(CHARACTERS, "tsundere", _on_character))
	_base_row = VBoxContainer.new()
	_base_row.add_child(_label(m.lk._t("Базовий характер для редагування:", "Base personality to edit:"), 14, true))
	_base_row.add_child(_chips([["tsundere", "Цундере"], ["deredere", "Дередере"]], "tsundere", func(b):
		_np["base"] = b
		_prompt_edit.text = _template(b)))
	_base_row.visible = false
	body.add_child(_base_row)
	_prompt_edit = TextEdit.new()
	_prompt_edit.custom_minimum_size.y = 300
	_prompt_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_prompt_edit.placeholder_text = m.lk._t(
		"Опиши характер: хто вона, як говорить, що любить, межі… [Ім'я] замінюється на ім'я персонажа, [ім'я] — на твоє.",
		"Describe her: who she is, how she talks, what she likes, limits… [Ім'я] = her name, [ім'я] = yours.")
	m.style_field(_prompt_edit)
	_prompt_edit.add_theme_font_size_override("font_size", 14)
	_prompt_edit.visible = false
	body.add_child(_prompt_edit)

	_err = _label("", 14, false, true)
	_err.add_theme_color_override("font_color", Color("#e5484d"))
	col.add_child(_err)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	btns.add_theme_constant_override("separation", 8)
	btns.add_child(_button(m.lk._t("Скасувати", "Cancel"), func(): _new_win.hide()))
	btns.add_child(_button(m.lk._t("Створити", "Create"), _create, true))
	col.add_child(btns)
	m.show_window(_new_win)

func _refresh_new_sources() -> void:
	if _new_src_box == null or not is_instance_valid(_new_src_box):
		return
	for c in _new_src_box.get_children():
		c.queue_free()
	var con := _connected()
	_new_src_sig = JSON.stringify(con)
	if con.is_empty():
		_new_src_box.add_child(_label(m.lk._t("Спершу підключи джерело у вікні «Пам'ять».",
			"Connect a source in the Memory window first."), 15, true, true))
		_np["source"] = ""
		return
	if _np.get("source", "") == "" or not con.any(func(c): return c[0] == _np["source"]):
		_np["source"] = con[0][0]
	_new_src_box.add_child(_chips(con, _np["source"], func(s): _np["source"] = s))

func _template(name: String) -> String:
	var path: String = m.DIR + "prompts/%s.md" % name
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""

func _on_character(c: String) -> void:
	_np["character"] = c
	_base_row.visible = c == "edit"
	_prompt_edit.visible = c in ["custom", "edit"]
	if c == "edit" and _prompt_edit.text.strip_edges() == "":
		_prompt_edit.text = _template(_np["base"])
	if c == "custom" and _prompt_edit.text == _template(_np["base"]):
		_prompt_edit.text = ""

func _create() -> void:
	var e := ""
	if _np["source"] == "":
		e = m.lk._t("Вибери джерело (спершу підключи його в «Пам'ять»).", "Pick a source (connect one in Memory first).")
	elif _np["name"] == "":
		e = m.lk._t("Введи ім'я персонажа.", "Enter the character's name.")
	elif (_np["models"] as Array).is_empty():
		e = m.lk._t("Вибери хоча б одну модельку.", "Pick at least one model.")
	elif _np["character"] in ["custom", "edit"] and _prompt_edit.text.strip_edges() == "":
		e = m.lk._t("Напиши промпт характеру.", "Write the personality prompt.")
	_err.text = e
	if e != "":
		return
	var pid := "p%d" % int(Time.get_unix_time_from_system())
	var custom: bool = _np["character"] in ["custom", "edit"]
	m.save_persona({
		"id": pid, "name": _np["name"], "age": _np["age"], "source": _np["source"],
		"models": _np["models"], "character": "custom" if custom else _np["character"],
		"prompt": _prompt_edit.text if custom else "", "created": Time.get_unix_time_from_system(), "rev": 1,
	})
	m.set_active(pid)
	_new_win.hide()
	if _mem_win and _mem_win.visible:
		open_memory()
	if not (m._win and m._win.visible):
		m.toggle()

# ───────────── «Історія чатів» ─────────────
var _hist_list: VBoxContainer
var _hist_scroll: ScrollContainer

func open_history() -> void:
	_fresh(_hist_win)
	var r: Array = m.make_window("YW Історія", m.lk._t("Історія чатів", "Chat history"), Vector2i(820, 680))
	_hist_win = r[0]
	var col: VBoxContainer = r[1]
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 220
	left.add_theme_constant_override("separation", 6)
	row.add_child(left)
	_hist_list = VBoxContainer.new()
	_hist_list.add_theme_constant_override("separation", 8)
	_hist_scroll = _scroll(_hist_list)
	_hist_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_hist_scroll)
	var opts := []
	for p in m.personas():
		opts.append([p["id"], "%s  (%d)" % [p.get("name"), m.history(p["id"]).size()], true])
	if opts.is_empty():
		left.add_child(_label(m.lk._t("Персонажів ще немає.", "No characters yet."), 15, true))
	else:
		var first: String = m.active_pid() if m.active_pid() != "" else str(opts[0][0])
		var chips := _chips(opts, first, _show_history)
		chips.add_theme_constant_override("v_separation", 6)
		left.add_child(chips)
		_show_history(first)
	m.show_window(_hist_win)

func _show_history(pid: String) -> void:
	for c in _hist_list.get_children():
		c.queue_free()
	var h: Array = m.history(pid)
	var p: Dictionary = m.persona(pid)
	if h.is_empty():
		_hist_list.add_child(_label(m.lk._t("Тут ще порожньо.", "Nothing here yet."), 15, true))
	var last_day := ""
	for msg in h:
		var day := Time.get_date_string_from_unix_time(int(msg.get("t", 0)))
		if day != last_day:
			last_day = day
			var d := _label(day, 13, true)
			d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_hist_list.add_child(d)
		m.add_bubble(_hist_list, str(msg.get("who")), str(msg.get("text", "")), 420)
	# пам'ять персонажа — що вона запам'ятала і як змінилась
	var mem = JSON.parse_string(FileAccess.get_file_as_string(m.DIR + "personas/%s/memory.json" % pid)) \
		if FileAccess.file_exists(m.DIR + "personas/%s/memory.json" % pid) else null
	if typeof(mem) == TYPE_DICTIONARY and (not (mem.get("facts", []) as Array).is_empty() or str(mem.get("changes", "")) != ""):
		_hist_list.add_child(m.section(m.lk._t("ЩО %s ПАМ'ЯТАЄ" % str(p.get("name", "")).to_upper(), "WHAT SHE REMEMBERS")))
		var facts := ""
		for f in mem.get("facts", []):
			facts += "• " + str(f) + "\n"
		_hist_list.add_child(_label(facts.strip_edges(), 14, false, true))
		if str(mem.get("changes", "")) != "":
			_hist_list.add_child(m.section(m.lk._t("ЯК ЗМІНИВСЯ ХАРАКТЕР", "HOW SHE HAS CHANGED")))
			_hist_list.add_child(_label(str(mem.get("changes")), 14, false, true))
	await get_tree().process_frame
	await get_tree().process_frame
	_hist_scroll.scroll_vertical = int(_hist_scroll.get_v_scroll_bar().max_value)
