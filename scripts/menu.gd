class_name GameMenu
extends Control

## The pause menu: Jogo, Luz, Qualidade and Controles. Every change is applied at once (the game
## keeps rendering behind the menu, so the light and quality can be judged live) and saved on close.

signal closed

const AMBER := Color(1.0, 0.8, 0.45)
const TEXT := Color(0.95, 0.93, 0.86)
const DIM := Color(0.72, 0.74, 0.66)

var game
var settings: Settings
var mobile := false
var tabs: TabContainer
var _rows: Array[Callable] = [] # refreshers
var _preset_buttons := {}
var _preset_label: Label
var _fps_label: Label
var _first: Control


func _init(game_, settings_: Settings, mobile_: bool) -> void:
	game = game_
	settings = settings_
	mobile = mobile_
	name = "Menu"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = _theme()
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.02, 0.0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(760, 540)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var title := _text(head, "Cipó Livre", 26, AMBER)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(head, "Pausado", 15, DIM)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(tabs)
	_game_tab()
	_light_tab()
	_quality_tab()
	_controls_tab()
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 10)
	box.add_child(foot)
	_fps_label = _text(foot, "", 14, DIM)
	_fps_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var back := _button(foot, "Continuar", func(): close())
	_first = back
	hide()


# ---------- building blocks ----------

func _theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	var panel := _box(Color(0.06, 0.08, 0.05, 0.94), 14, 22)
	panel.border_color = Color(AMBER, 0.35)
	panel.set_border_width_all(1)
	t.set_stylebox("panel", "PanelContainer", panel)
	for kind in ["Button", "OptionButton"]:
		t.set_stylebox("normal", kind, _box(Color(0.15, 0.19, 0.12), 8, 8))
		t.set_stylebox("hover", kind, _box(Color(0.23, 0.29, 0.17), 8, 8))
		t.set_stylebox("pressed", kind, _box(Color(0.5, 0.36, 0.12), 8, 8))
		t.set_stylebox("disabled", kind, _box(Color(0.1, 0.11, 0.09), 8, 8))
		var focus := _box(Color(0, 0, 0, 0), 8, 8)
		focus.border_color = AMBER
		focus.set_border_width_all(2)
		t.set_stylebox("focus", kind, focus)
		t.set_color("font_color", kind, TEXT)
		t.set_color("font_hover_color", kind, Color.WHITE)
		t.set_color("font_pressed_color", kind, Color.WHITE)
		t.set_color("font_disabled_color", kind, Color(TEXT, 0.35))
	t.set_stylebox("panel", "TabContainer", _box(Color(0.09, 0.11, 0.08, 0.9), 10, 16))
	t.set_stylebox("tab_selected", "TabContainer", _box(Color(0.22, 0.28, 0.16), 8, 10))
	t.set_stylebox("tab_unselected", "TabContainer", _box(Color(0.08, 0.1, 0.07), 8, 10))
	t.set_stylebox("tab_hovered", "TabContainer", _box(Color(0.16, 0.2, 0.12), 8, 10))
	t.set_color("font_selected_color", "TabContainer", AMBER)
	t.set_color("font_unselected_color", "TabContainer", DIM)
	t.set_color("font_hovered_color", "TabContainer", TEXT)
	var track := _box(Color(0.2, 0.24, 0.17), 3, 0)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	var filled := _box(Color(0.7, 0.52, 0.2), 3, 0)
	filled.content_margin_top = 3
	filled.content_margin_bottom = 3
	t.set_stylebox("grabber_area", "HSlider", filled)
	t.set_stylebox("grabber_area_highlight", "HSlider", filled)
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_color", "CheckButton", TEXT)
	t.set_color("font_hover_color", "CheckButton", Color.WHITE)
	t.set_stylebox("panel", "PopupMenu", _box(Color(0.08, 0.1, 0.07, 0.98), 8, 8))
	t.set_stylebox("hover", "PopupMenu", _box(Color(0.3, 0.24, 0.1), 6, 4))
	return t


func _box(c: Color, radius: int, margin: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin * 0.6
	s.content_margin_bottom = margin * 0.6
	return s


func _text(parent: Node, s: String, size := 16, color := TEXT) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _button(parent: Node, s: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = s
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _page(tab_name: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = tab_name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	scroll.add_child(v)
	return v


func _row(parent: Node, label: String, note := "") -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	parent.add_child(h)
	var l := _text(h, label)
	l.custom_minimum_size.x = 230
	if note != "":
		l.tooltip_text = note
		l.mouse_filter = Control.MOUSE_FILTER_PASS
	return h


func _section(parent: Node, s: String) -> void:
	var l := _text(parent, s, 14, AMBER)
	l.add_theme_constant_override("line_spacing", 0)


## a slider bound to getter/setter; `fmt` turns the value into its readout
func _slider(parent: Node, label: String, lo: float, hi: float, step_v: float, get_v: Callable, set_v: Callable, fmt: Callable, note := "") -> HSlider:
	var h := _row(parent, label, note)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step_v
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.y = 24
	h.add_child(s)
	var out := _text(h, "")
	out.custom_minimum_size.x = 80
	out.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var busy := [false]
	s.value_changed.connect(func(v):
		out.text = fmt.call(v)
		if not busy[0]:
			set_v.call(v))
	_rows.append(func():
		busy[0] = true
		s.value = get_v.call()
		out.text = fmt.call(s.value)
		busy[0] = false)
	return s


func _toggle(parent: Node, label: String, get_v: Callable, set_v: Callable, note := "") -> CheckButton:
	var h := _row(parent, label, note)
	var c := CheckButton.new()
	h.add_child(c)
	var busy := [false]
	c.toggled.connect(func(on):
		if not busy[0]:
			set_v.call(on))
	_rows.append(func():
		busy[0] = true
		c.button_pressed = get_v.call()
		busy[0] = false)
	if note != "":
		_text(h, note, 13, DIM)
	return c


## options: [[value, text], ...]
func _choice(parent: Node, label: String, options: Array, get_v: Callable, set_v: Callable) -> OptionButton:
	var h := _row(parent, label)
	var o := OptionButton.new()
	o.custom_minimum_size.x = 220
	for i in options.size():
		o.add_item(options[i][1], i)
	h.add_child(o)
	var busy := [false]
	o.item_selected.connect(func(i):
		if not busy[0]:
			set_v.call(options[i][0]))
	_rows.append(func():
		busy[0] = true
		var v = get_v.call()
		for i in options.size():
			if options[i][0] == v:
				o.select(i)
		busy[0] = false)
	return o


## a settings key: read it, write it and apply it
func _key(k: String) -> Array:
	var get_v := func(): return settings.get_value(k)
	var set_v := func(v):
		settings.set_value(k, v)
		game.apply_settings(k)
		_refresh_preset()
	return [get_v, set_v]


func _pct(v: float) -> String:
	return "%d%%" % roundi(v * 100.0)


# ---------- pages ----------

func _game_tab() -> void:
	var v := _page("Jogo")
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	v.add_child(buttons)
	_button(buttons, "Continuar", func(): close())
	_button(buttons, "Recomeçar", func():
		game.spawn()
		close())
	if not mobile:
		_button(buttons, "Sair do jogo", func(): game.get_tree().quit())
	_section(v, "SOM")
	var k := _key("sound")
	_toggle(v, "Som da floresta", k[0], k[1])
	k = _key("volume")
	_slider(v, "Volume", 0.0, 1.0, 0.05, k[0], k[1], _pct)
	_section(v, "A MATA")
	k = _key("npcs")
	_choice(v, "Outros indígenas", [[0, "Nenhum"], [1, "Poucos"], [2, "Muitos"]], k[0], k[1])
	_section(v, "ACHAR OS CIPÓS")
	k = _key("vine_glow")
	_toggle(v, "Destacar os cipós", k[0], k[1], "o cipó ao alcance pulsa; o próximo do caminho brilha")
	k = _key("vine_markers")
	_toggle(v, "Marcadores na tela", k[0], k[1], "losangos sobre os cipós, vistos através das folhas")
	_section(v, "CÂMERA")
	_toggle(v, "Olhos do caçador", func(): return game.pov, func(on): game.pov = on)
	k = _key("slow")
	_toggle(v, "Câmera lenta", k[0], k[1])
	k = _key("sensitivity")
	_slider(v, "Sensibilidade da câmera", 0.3, 2.5, 0.05, k[0], k[1], func(x): return "%s×" % ("%.2f" % x).replace(".", ","))
	k = _key("invert_y")
	_toggle(v, "Inverter o eixo vertical", k[0], k[1])
	_section(v, "TELA")
	if not mobile:
		k = _key("fullscreen")
		_toggle(v, "Tela cheia", k[0], k[1])
	k = _key("hud")
	_toggle(v, "Mostrar o painel", k[0], k[1])
	_section(v, "RECORDES")
	var confirm := HBoxContainer.new()
	confirm.add_theme_constant_override("separation", 10)
	v.add_child(confirm)
	var ask := _button(confirm, "Zerar recordes", func(): pass)
	var sure := _button(confirm, "Sim, zerar", func(): pass)
	var note := _text(confirm, "", 14, DIM)
	sure.hide()
	ask.pressed.connect(func():
		sure.show()
		note.text = "mergulho, cipós seguidos, manobra e pontos")
	sure.pressed.connect(func():
		game.reset_records()
		sure.hide()
		note.text = "recordes zerados")


func _light_tab() -> void:
	var v := _page("Luz")
	var k := _key("hour")
	_slider(v, "Hora do dia", 6.2, 17.8, 0.05, k[0], k[1], func(h): return "%02d:%02d" % [int(h), int(fmod(h, 1.0) * 60.0)])
	k = _key("brightness")
	_slider(v, "Brilho", -2.0, 2.0, 0.1, k[0], k[1], func(x): return ("%+.1f EV" % x).replace(".", ","))
	k = _key("auto_exposure")
	var auto := _toggle(v, "Exposição automática", k[0], k[1], "só na versão de PC" if settings.basic else "o olho se acostuma ao escuro da mata")
	auto.disabled = settings.basic
	k = _key("contrast")
	_slider(v, "Contraste", 0.7, 1.3, 0.02, k[0], k[1], _pct)
	k = _key("saturation")
	_slider(v, "Saturação", 0.4, 1.6, 0.05, k[0], k[1], _pct)
	_section(v, "ATMOSFERA")
	k = _key("fog")
	_slider(v, "Neblina", 0.0, 2.5, 0.05, k[0], k[1], _pct)
	k = _key("sunrays")
	_slider(v, "Raios de sol", 0.0, 2.5, 0.05, k[0], k[1], _pct, "pedem a neblina volumétrica ligada")
	k = _key("wind")
	_slider(v, "Vento", 0.0, 2.5, 0.05, k[0], k[1], _pct)
	var b := HBoxContainer.new()
	v.add_child(b)
	_button(b, "Restaurar a luz padrão", func():
		settings.reset_light()
		game.apply_settings()
		refresh())


func _quality_tab() -> void:
	var v := _page("Qualidade")
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	for p in Settings.PRESETS:
		var btn := _button(h, Settings.PRESET_NAMES[p], func():
			settings.apply_preset(p)
			game.apply_settings()
			refresh())
		btn.toggle_mode = true
		btn.custom_minimum_size.x = 90
		_preset_buttons[p] = btn
	_preset_label = _text(h, "", 14, DIM)
	_section(v, "IMAGEM")
	var k := _key("scale")
	_slider(v, "Resolução 3D", 0.5, 1.0, 0.05, k[0], k[1], _pct, "a imagem é ampliada com FSR")
	k = _key("dynamic")
	_toggle(v, "Resolução dinâmica", k[0], k[1], "baixa a resolução quando o quadro pesa")
	k = _key("aa")
	var aa := [["off", "Desligada"], ["msaa2", "MSAA 2x"], ["msaa4", "MSAA 4x"]]
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		aa.append_array([["taa", "TAA"], ["fsr2", "FSR 2 (temporal)"]])
	_choice(v, "Suavização de bordas", aa, k[0], k[1])
	k = _key("fps_limit")
	_choice(v, "Limite de quadros", [[0, "Sem limite"], [30, "30 fps"], [60, "60 fps"], [120, "120 fps"]], k[0], k[1])
	k = _key("vsync")
	_toggle(v, "Sincronia vertical (VSync)", k[0], k[1])
	_section(v, "LUZ E SOMBRA")
	k = _key("shadows")
	_choice(v, "Sombras", [[0, "Desligadas"], [1, "Baixas"], [2, "Médias"], [3, "Altas"]], k[0], k[1])
	k = _key("ssao")
	var basic: bool = settings.basic
	var ssao := _toggle(v, "Oclusão de ambiente (SSAO)", k[0], k[1], "só na versão de PC" if basic else "")
	k = _key("volumetric")
	var vol := _toggle(v, "Neblina volumétrica", k[0], k[1], "só na versão de PC" if basic else "raios de sol entre as copas")
	if basic:
		ssao.disabled = true
		vol.disabled = true
	k = _key("glow")
	_toggle(v, "Brilho difuso (bloom)", k[0], k[1])
	k = _key("water")
	_choice(v, "Reflexos na água", [[0, "Baixos"], [1, "Médios"], [2, "Altos"], [3, "Máximos"]], k[0], k[1])
	_section(v, "DESEMPENHO")
	k = _key("detail")
	_choice(v, "Detalhe dos modelos (LOD)", [[0, "Baixo"], [1, "Médio"], [2, "Alto"], [3, "Máximo"]], k[0], k[1])
	k = _key("occlusion")
	var occ := _toggle(v, "Oclusão pelo relevo", k[0], k[1], "não desenha o que os morros escondem" if not OS.has_feature("web") else "não disponível no navegador")
	occ.disabled = OS.has_feature("web")
	k = _key("textures")
	_choice(v, "Texturas das folhas", [[0, "Leves"], [1, "Nítidas"]], k[0], k[1])
	_text(v, "As texturas mudam ao abrir o jogo de novo.", 13, DIM)
	_section(v, "FLORESTA")
	k = _key("forest")
	_slider(v, "Densidade das árvores", 0.3, 1.0, 0.05, k[0], k[1], _pct)
	k = _key("plants")
	_slider(v, "Vegetação rasteira", 0.0, 1.0, 0.05, k[0], k[1], _pct)
	k = _key("leaf_dist")
	_slider(v, "Distância das copas", 60.0, 160.0, 5.0, k[0], k[1], func(x): return "%d m" % x)


func _controls_tab() -> void:
	var v := _page("Controles")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	var rows := [
		["", "Teclado e mouse", "Controle"],
		["Andar", "WASD / setas", "analógico esquerdo"],
		["Correr · grupar no ar", "Shift", "L3 ou gatilho direito"],
		["Andar devagar", "Alt, ou C alterna", "—"],
		["Pular · mortal · soltar", "Espaço", "A"],
		["Agarrar e subir no cipó", "E", "X ou RB"],
		["Descer no cipó", "Q", "B ou LB"],
		["Mortal de costas", "S + Espaço", "trás + A"],
		["Parafuso", "A/D no ar", "esquerda/direita no ar"],
		["Câmera", "mouse · roda aproxima", "analógico direito"],
		["Olhos do caçador", "V", "R3"],
		["Recomeçar", "R", "Back"],
		["Hora do dia", "[ ]", "—"],
		["Câmera lenta · pausa", "T · P", "—"],
		["Tela cheia", "F11", "—"],
		["Menu", "Esc", "Start"],
	]
	for i in rows.size():
		for j in 3:
			_text(grid, rows[i][j], 15, AMBER if i == 0 or j == 0 else TEXT)
	if mobile:
		_text(v, "\nNo celular: o polegar esquerdo move (empurre até a borda para correr), o direito gira a câmera; os botões mudam conforme o momento.", 14, DIM).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


# ---------- state ----------

func refresh() -> void:
	for r in _rows:
		r.call()
	_refresh_preset()


func _refresh_preset() -> void:
	var cur: String = settings.get_value("preset")
	for p in _preset_buttons:
		_preset_buttons[p].set_pressed_no_signal(p == cur)
	_preset_label.text = "  Personalizada" if cur == "personalizada" else ""


func open() -> void:
	refresh()
	show()
	_first.grab_focus()


func close() -> void:
	hide()
	settings.save_file()
	closed.emit()


func _process(_dt: float) -> void:
	if visible:
		_fps_label.text = "%d fps · resolução 3D %d%%" % [Engine.get_frames_per_second(), roundi(get_viewport().scaling_3d_scale * 100.0)]


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu"):
		close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("tab_next"):
		tabs.current_tab = (tabs.current_tab + 1) % tabs.get_tab_count()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("tab_prev"):
		tabs.current_tab = (tabs.current_tab + tabs.get_tab_count() - 1) % tabs.get_tab_count()
		get_viewport().set_input_as_handled()
