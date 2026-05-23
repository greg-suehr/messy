extends Control
const HOVER_SCALE := 1.05
const NORMAL_SCALE := 1.0
const SCALE_TWEEN_DURATION := 0.15

const PARALLAX_SPEEDS := [0.1, 0.2, 0.3, 0.4]

const TITLE_MUSIC_SONG_ID := "messi"

# Messy color palette (see docs/design-colors.md)
const COLOR_GRAPHITE := Color("2A2B2E")
const COLOR_CYAN := Color("1FD3D7")
const COLOR_PINK := Color("D952A8")
const COLOR_ORANGE := Color("FFA400")
const COLOR_LIME := Color("C2E812")

const COLOR_BG := COLOR_GRAPHITE
const COLOR_PANEL_BORDER := COLOR_PINK
const COLOR_TEXT := Color(0.95, 0.92, 0.96)          # cool near-white
const COLOR_TEXT_DIM := Color(0.55, 0.55, 0.62)      # muted lavender-grey
const COLOR_TITLE_SHADOW := Color(0.12, 0.0, 0.18, 0.7)  # purple shadow
const COLOR_BUTTON_NORMAL := Color(0.16, 0.16, 0.20, 0.92)  # graphite glass
const COLOR_BUTTON_HOVER := Color(0.22, 0.20, 0.28, 0.96)   # lifted graphite

# SFX ids — AudioManager will look for res://assets/audio/sfx_<id>.wav. Missing
# files no-op (AudioManager silently returns null).
const SFX_SELECT := "select"
const SFX_CONFIRM := "confirm"
const SFX_BACK := "back"


# =============================================================================
# MENU STATES
# =============================================================================
enum MenuState {
	MAIN,
	LOAD_GAME,
	SETTINGS,
	CREDITS,
	CONFIRM_NEW_GAME,
}


# =============================================================================
# STATE
# =============================================================================
var current_state: int = MenuState.MAIN
var selected_index: int = 0
var can_input: bool = true
var _is_transitioning: bool = false

# UI references built in code below.
var _background_container: Control
var _parallax_layers: Array = []  # Array of [layer_a, layer_b] pairs
var _title_label: Label
var _menu_container: VBoxContainer
var _main_menu_buttons: Array[Button] = []

var _load_menu_panel: PanelContainer
var _settings_panel: PanelContainer
var _credits_panel: PanelContainer
var _confirm_dialog: PanelContainer

var _version_label: Label
var _fade_overlay: ColorRect

# Menu items with display text and click handler name.
var _main_menu_items: Array = [
	{"text": "Continue", "handler": "_on_continue_pressed", "requires_save": true},
	{"text": "New Game", "handler": "_on_new_game_pressed"},
	{"text": "Load Game", "handler": "_on_load_game_pressed"},
	{"text": "Settings", "handler": "_on_settings_pressed"},
	{"text": "Credits", "handler": "_on_credits_pressed"},
]


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_setup_background()
	_setup_title()
	_setup_main_menu()
	_setup_load_menu()
	_setup_settings_panel()
	_setup_credits_panel()
	_setup_confirm_dialog()
	_setup_version_label()
	_setup_fade_overlay()

	# Subscribe to cutscene completion so we can transition to gameplay once
	# the intro narrator finishes.
	SignalBus.cutscene_completed.connect(_on_cutscene_completed)

	# Start the menu music. MusicDirector takes care of fading and looping.
	# If it's already playing (e.g. after a scene reload) start_song restarts.
	if SongLibrary.has_song(TITLE_MUSIC_SONG_ID):
		MusicDirector.start_song(TITLE_MUSIC_SONG_ID)

	_update_menu_selection()


# =============================================================================
# BACKGROUND / PARALLAX
# =============================================================================
func _setup_background() -> void:
	_background_container = Control.new()
	_background_container.name = "BackgroundContainer"
	_background_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_background_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_background_container)
	move_child(_background_container, 0)

	# Solid base color so the parallax fallbacks blend nicely.
	var base := ColorRect.new()
	base.color = COLOR_BG
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_background_container.add_child(base)

	# Parallax layers. We try authored images first; if missing, we synthesize
	# a soft vertical gradient so the title screen still has *some* depth.
	for i in range(1, 5):
		var texture_path := "res://Assets/Images/Backgrounds/title_screen_%d.png" % i
		var texture: Texture2D
		if ResourceLoader.exists(texture_path):
			texture = load(texture_path)
		else:
			texture = _make_gradient_texture(i)

		var layer_a := TextureRect.new()
		var layer_b := TextureRect.new()
		for layer in [layer_a, layer_b]:
			layer.set_anchors_preset(Control.PRESET_FULL_RECT)
			layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			layer.texture = texture
			layer.modulate.a = 0.4 + 0.15 * i  # Deeper layers get more visible
			_background_container.add_child(layer)
		layer_b.position.x = float(texture.get_width())
		_parallax_layers.append([layer_a, layer_b])


func _make_gradient_texture(seed: int) -> Texture2D:
	var tex := GradientTexture2D.new()
	var gradient := Gradient.new()
	# Layered warm-dark colors keyed off the seed so each layer reads
	# distinctly. None of these are noisy — the goal is *texture*, not detail.
	var base := COLOR_BG
	var accent := COLOR_BG.lightened(0.08 + float(seed) * 0.04)
	gradient.colors = PackedColorArray([base, accent, base])
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(1, 1)
	tex.width = 1024
	tex.height = 1024
	return tex


func _process(delta: float) -> void:
	_update_parallax(delta)


func _update_parallax(delta: float) -> void:
	for i in range(_parallax_layers.size()):
		var pair: Array = _parallax_layers[i]
		var speed: float = PARALLAX_SPEEDS[i]
		var scroll_amount := delta * speed * 50.0
		var tex_width: float = 1.0
		if pair[0].texture:
			tex_width = float(pair[0].texture.get_width())

		for layer in pair:
			layer.position.x += scroll_amount
			if layer.position.x >= tex_width:
				layer.position.x -= tex_width * 2.0


# =============================================================================
# TITLE
# =============================================================================
func _setup_title() -> void:
	var title_container := VBoxContainer.new()
	title_container.name = "TitleContainer"
	title_container.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title_container.position = Vector2(-400, 40)
	title_container.custom_minimum_size = Vector2(800, 160)
	title_container.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(title_container)

	_title_label = Label.new()
	_title_label.text = "Messy"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 120)
	_title_label.add_theme_color_override("font_color", COLOR_TEXT)
	_title_label.add_theme_color_override("font_shadow_color", COLOR_TITLE_SHADOW)
	_title_label.add_theme_constant_override("shadow_offset_x", 4)
	_title_label.add_theme_constant_override("shadow_offset_y", 4)
	title_container.add_child(_title_label)


# =============================================================================
# MAIN MENU
# =============================================================================
func _setup_main_menu() -> void:
	_menu_container = VBoxContainer.new()
	_menu_container.name = "MenuContainer"
	_menu_container.set_anchors_preset(Control.PRESET_CENTER)
	_menu_container.position = Vector2(-220, -120)
	_menu_container.custom_minimum_size = Vector2(440, 500)
	_menu_container.add_theme_constant_override("separation", 16)
	add_child(_menu_container)

	for i in range(_main_menu_items.size()):
		var item: Dictionary = _main_menu_items[i]
		var button := _create_main_menu_button(item.get("text", ""), i)
		if item.get("requires_save", false):
			button.disabled = not SaveManager.has_saves()
		_menu_container.add_child(button)
		_main_menu_buttons.append(button)


func _create_main_menu_button(text: String, index: int) -> Button:
	"""Main menu button: routes presses through index dispatch and tracks
	hover/focus to drive the selection animation."""
	var button := _create_styled_button(text)
	button.custom_minimum_size = Vector2(440, 64)
	button.pressed.connect(_on_menu_button_pressed.bind(index))
	button.mouse_entered.connect(_on_button_hover.bind(index))
	button.focus_entered.connect(_on_button_focus.bind(index))
	return button


func _create_styled_button(text: String) -> Button:
	"""Bare styled button without index wiring. Use for back / confirm / cancel
	and other helpers where the caller wires the pressed handler directly."""
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 32)
	button.add_theme_color_override("font_color", COLOR_TEXT)
	button.add_theme_color_override("font_hover_color", COLOR_CYAN)
	button.add_theme_color_override("font_disabled_color", COLOR_TEXT_DIM)
	button.add_theme_stylebox_override("normal", _make_button_style(false))
	button.add_theme_stylebox_override("hover", _make_button_style(true))
	button.add_theme_stylebox_override("focus", _make_button_style(true))
	return button


func _make_button_style(highlighted: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_BUTTON_HOVER if highlighted else COLOR_BUTTON_NORMAL
	style.border_color = COLOR_CYAN if highlighted else COLOR_PINK.darkened(0.3)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	if highlighted:
		style.shadow_color = COLOR_CYAN * Color(1, 1, 1, 0.25)
		style.shadow_size = 6
	return style


# =============================================================================
# SUBMENUS (Load / Settings / Credits / Confirm)
# =============================================================================
func _setup_load_menu() -> void:
	_load_menu_panel = _create_submenu_panel("Load Game")
	_load_menu_panel.visible = false
	add_child(_load_menu_panel)


func _setup_settings_panel() -> void:
	_settings_panel = _create_submenu_panel("Settings")
	_settings_panel.visible = false
	add_child(_settings_panel)
	_populate_settings(_settings_panel.get_node("Margin/VBox/Content"))


func _setup_credits_panel() -> void:
	_credits_panel = _create_submenu_panel("Credits")
	_credits_panel.visible = false
	add_child(_credits_panel)
	_populate_credits(_credits_panel.get_node("Margin/VBox/Content"))


func _setup_confirm_dialog() -> void:
	_confirm_dialog = _create_submenu_panel("Start New Game?")
	_confirm_dialog.visible = false
	add_child(_confirm_dialog)

	var content := _confirm_dialog.get_node("Margin/VBox/Content")

	var message := Label.new()
	message.text = "Starting a new game won't delete your existing saves.\nYou can load them anytime from the Load Game menu."
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_font_size_override("font_size", 24)
	message.add_theme_color_override("font_color", COLOR_TEXT)
	content.add_child(message)

	var button_row := HBoxContainer.new()
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	button_row.add_theme_constant_override("separation", 40)

	var confirm_btn := _create_styled_button("Start New Game")
	confirm_btn.custom_minimum_size = Vector2(280, 60)
	confirm_btn.pressed.connect(_start_new_game)
	button_row.add_child(confirm_btn)

	var cancel_btn := _create_styled_button("Cancel")
	cancel_btn.custom_minimum_size = Vector2(180, 60)
	cancel_btn.pressed.connect(_close_submenu)
	button_row.add_child(cancel_btn)

	content.add_child(button_row)


func _create_submenu_panel(title_text: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = title_text.replace(" ", "").replace("?", "") + "Panel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(760, 520)
	panel.position = -panel.custom_minimum_size * 0.5
	panel.add_theme_stylebox_override("panel", _make_panel_style())

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.name = "VBox"
	vbox.add_theme_constant_override("separation", 20)
	margin.add_child(vbox)

	var header := HBoxContainer.new()
	header.name = "Header"

	var title := Label.new()
	title.text = title_text
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", COLOR_CYAN)
	header.add_child(title)

	var back_btn := _create_styled_button("Back")
	back_btn.custom_minimum_size = Vector2(140, 52)
	back_btn.pressed.connect(_close_submenu)
	header.add_child(back_btn)

	vbox.add_child(header)
	vbox.add_child(HSeparator.new())

	var content := VBoxContainer.new()
	content.name = "Content"
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	vbox.add_child(content)
	return panel


func _make_panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_GRAPHITE.lightened(0.06)
	style.bg_color.a = 0.96
	style.border_color = COLOR_PINK
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.shadow_color = COLOR_PINK * Color(1, 1, 1, 0.3)
	style.shadow_size = 12
	return style


func _populate_settings(content: Control) -> void:
	content.add_child(_create_slider_row("Master Volume", "Master"))
	content.add_child(_create_slider_row("Music Volume", "Music"))
	content.add_child(_create_slider_row("SFX Volume", "SFX"))

	var fullscreen_row := HBoxContainer.new()
	var fs_label := Label.new()
	fs_label.text = "Fullscreen"
	fs_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fs_label.add_theme_font_size_override("font_size", 24)
	fs_label.add_theme_color_override("font_color", COLOR_TEXT)
	fullscreen_row.add_child(fs_label)

	var fs_check := CheckButton.new()
	fs_check.button_pressed = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	fs_check.toggled.connect(_on_fullscreen_toggled)
	fullscreen_row.add_child(fs_check)
	content.add_child(fullscreen_row)


func _create_slider_row(label_text: String, bus_name: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)

	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size.x = 220
	label.add_theme_font_size_override("font_size", 24)
	label.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(label)

	var bus_idx := AudioServer.get_bus_index(bus_name)
	var initial_db: float = AudioServer.get_bus_volume_db(bus_idx) if bus_idx != -1 else 0.0
	# Convert dB to a 0..1 slider value (dB range -40 .. 0 -> 0 .. 1).
	var initial_value: float = clampf((initial_db + 40.0) / 40.0, 0.0, 1.0)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = initial_value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size.x = 220
	row.add_child(slider)

	var value_label := Label.new()
	value_label.text = "%d%%" % int(initial_value * 100.0)
	value_label.custom_minimum_size.x = 50
	value_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	row.add_child(value_label)

	slider.value_changed.connect(func(v: float) -> void:
		value_label.text = "%d%%" % int(v * 100.0)
		var idx := AudioServer.get_bus_index(bus_name)
		if idx != -1:
			# Map 0..1 -> -40..0 dB; 0 mutes the bus.
			if v <= 0.001:
				AudioServer.set_bus_mute(idx, true)
			else:
				AudioServer.set_bus_mute(idx, false)
				AudioServer.set_bus_volume_db(idx, lerpf(-40.0, 0.0, v))
	)
	return row


func _populate_credits(content: Control) -> void:
	var credits_text := RichTextLabel.new()
	credits_text.bbcode_enabled = true
	credits_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	credits_text.scroll_active = true
	credits_text.fit_content = true
	credits_text.add_theme_font_size_override("normal_font_size", 22)
	credits_text.add_theme_color_override("default_color", COLOR_TEXT)
	credits_text.text = """[center][b]MESSY[/b]

A synesthetic action game.

[b]Created by[/b]
Greg

[b]Music[/b]
Messi (original)

[b]Special Thanks[/b]
To everyone who keeps their floor clean.

Version 0.1 — Early Development
[/center]"""
	content.add_child(credits_text)


func _setup_version_label() -> void:
	_version_label = Label.new()
	_version_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_version_label.position = Vector2(-260, -40)
	_version_label.custom_minimum_size = Vector2(250, 30)
	_version_label.text = "v0.1 — Early Development"
	_version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_version_label.add_theme_font_size_override("font_size", 16)
	_version_label.add_theme_color_override("font_color", COLOR_LIME.darkened(0.25))
	add_child(_version_label)


func _setup_fade_overlay() -> void:
	_fade_overlay = ColorRect.new()
	_fade_overlay.color = Color(0, 0, 0, 0)
	_fade_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_overlay.z_index = 1000
	add_child(_fade_overlay)


# =============================================================================
# INPUT
# =============================================================================
func _input(event: InputEvent) -> void:
	if not can_input or _is_transitioning:
		return
	if event.is_action_pressed("ui_up") or event.is_action_pressed("move_up"):
		_navigate(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_down") or event.is_action_pressed("move_down"):
		_navigate(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("action_primary"):
		_confirm_selection()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("action_secondary"):
		_go_back()
		get_viewport().set_input_as_handled()


func _navigate(direction: int) -> void:
	if current_state != MenuState.MAIN:
		return
	if _main_menu_buttons.is_empty():
		return

	var new_index := selected_index + direction
	if new_index < 0:
		new_index = _main_menu_buttons.size() - 1
	elif new_index >= _main_menu_buttons.size():
		new_index = 0

	# Skip disabled buttons.
	var attempts := 0
	while _main_menu_buttons[new_index].disabled and attempts < _main_menu_buttons.size():
		new_index += direction
		if new_index < 0:
			new_index = _main_menu_buttons.size() - 1
		elif new_index >= _main_menu_buttons.size():
			new_index = 0
		attempts += 1

	if new_index != selected_index:
		selected_index = new_index
		_update_menu_selection()
		_play_sfx(SFX_SELECT)


func _confirm_selection() -> void:
	if current_state == MenuState.MAIN:
		_on_menu_button_pressed(selected_index)


func _go_back() -> void:
	if current_state == MenuState.MAIN:
		return
	_close_submenu()
	_play_sfx(SFX_BACK)


# =============================================================================
# SELECTION VISUALS
# =============================================================================
func _update_menu_selection() -> void:
	for i in range(_main_menu_buttons.size()):
		var button := _main_menu_buttons[i]
		button.pivot_offset = button.size * 0.5
		if i == selected_index and not button.disabled:
			button.grab_focus()
			_tween_scale(button, HOVER_SCALE)
		else:
			_tween_scale(button, NORMAL_SCALE)


func _tween_scale(node: Control, target_scale: float) -> void:
	var tween := create_tween()
	tween.tween_property(node, "scale", Vector2.ONE * target_scale, SCALE_TWEEN_DURATION) \
		.set_ease(Tween.EASE_OUT) \
		.set_trans(Tween.TRANS_BACK)


# =============================================================================
# BUTTON CALLBACKS
# =============================================================================
func _on_button_hover(index: int) -> void:
	if current_state != MenuState.MAIN:
		return
	if index < 0 or index >= _main_menu_buttons.size():
		return
	if _main_menu_buttons[index].disabled or index == selected_index:
		return
	selected_index = index
	_update_menu_selection()
	_play_sfx(SFX_SELECT)


func _on_button_focus(index: int) -> void:
	if current_state == MenuState.MAIN and index != selected_index:
		selected_index = index
		_update_menu_selection()


func _on_menu_button_pressed(index: int) -> void:
	# Negative indices are used by helper buttons (back/confirm/cancel) whose
	# real handler is connected separately; they're a no-op here.
	if index < 0 or index >= _main_menu_items.size():
		return
	var item: Dictionary = _main_menu_items[index]
	if item.get("requires_save", false) and not SaveManager.has_saves():
		return
	_play_sfx(SFX_CONFIRM)
	call(item.get("handler", ""))


func _on_continue_pressed() -> void:
	# SaveManager.load_most_recent() is a stub returning false; this branch is
	# unreachable while Continue is disabled. Kept for symmetry with the menu
	# model so the wiring is in place when saves land.
	if SaveManager.load_most_recent():
		_begin_transition_to_game()


func _on_new_game_pressed() -> void:
	if SaveManager.has_saves():
		_show_submenu(MenuState.CONFIRM_NEW_GAME, _confirm_dialog)
	else:
		_start_new_game()


func _on_load_game_pressed() -> void:
	_show_submenu(MenuState.LOAD_GAME, _load_menu_panel)
	_populate_load_menu()


func _on_settings_pressed() -> void:
	_show_submenu(MenuState.SETTINGS, _settings_panel)


func _on_credits_pressed() -> void:
	_show_submenu(MenuState.CREDITS, _credits_panel)


func _start_new_game() -> void:
	if _is_transitioning:
		return
	_play_sfx(SFX_CONFIRM)
	can_input = false
	_is_transitioning = true

	# Close any open submenu so it doesn't render over the cutscene.
	if current_state != MenuState.MAIN:
		_close_submenu_instant()

	# Fade to black before the intro cutscene so the narrator speaks over a
	# clean black screen rather than a frozen title screen.
	# Music fades in parallel with the visual; callback fires after both finish.
	var fade_tween := create_tween().set_parallel(true)
	fade_tween.tween_property(_fade_overlay, "color:a", 1.0, 0.8) \
		.set_ease(Tween.EASE_IN_OUT) \
		.set_trans(Tween.TRANS_SINE)
	var music_bus := AudioServer.get_bus_index("Music")
	if music_bus != -1:
		fade_tween.tween_method(func(db: float) -> void:
			AudioServer.set_bus_volume_db(music_bus, db)
		, AudioServer.get_bus_volume_db(music_bus), -30.0, 0.8)
	# Switch back to sequential for the callback so it fires after the fade.
	fade_tween.chain().tween_callback(_start_new_game_after_fade)


func _start_new_game_after_fade() -> void:
	# Hide the title-screen visuals so nothing peeks through.
	_menu_container.visible = false
	_title_label.visible = false

	# Reset GameState scalars per the brief — start a fresh run from round 0.
	# We do NOT call RoundManager.start_game() here because RoundManager isn't
	# in this scene (it's created by Main.gd). After the intro cutscene we
	# switch scenes; Main.gd's `_ready()` will call start_game() itself.
	GameState._reset_game_state()

	# Kick off the intro cutscene. It uses blocks_simulation, but no system
	# subscribes to simulation.paused yet, so practically it just plays the
	# Narrator dialogue and emits cutscene.completed when finished.
	var intro := NarrativeLibrary.build_intro_cutscene()
	CutsceneController.play_cutscene(intro)


# =============================================================================
# SUBMENU MANAGEMENT
# =============================================================================
func _show_submenu(state: int, panel: Control) -> void:
	current_state = state
	_menu_container.visible = false
	panel.visible = true
	panel.modulate.a = 0.0
	panel.pivot_offset = panel.size * 0.5
	panel.scale = Vector2(0.92, 0.92)

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(panel, "modulate:a", 1.0, 0.2)
	tween.tween_property(panel, "scale", Vector2.ONE, 0.2) \
		.set_ease(Tween.EASE_OUT) \
		.set_trans(Tween.TRANS_BACK)


func _close_submenu() -> void:
	var panel := _get_current_panel()
	if panel:
		var tween := create_tween()
		tween.set_parallel(true)
		tween.tween_property(panel, "modulate:a", 0.0, 0.15)
		tween.tween_property(panel, "scale", Vector2(0.92, 0.92), 0.15)
		tween.tween_callback(func() -> void: panel.visible = false)

	current_state = MenuState.MAIN
	_menu_container.visible = true
	_update_menu_selection()


func _close_submenu_instant() -> void:
	"""Used when transitioning out so submenu panels don't tween over the fade."""
	var panel := _get_current_panel()
	if panel:
		panel.visible = false
	current_state = MenuState.MAIN
	_menu_container.visible = true


func _get_current_panel() -> Control:
	match current_state:
		MenuState.LOAD_GAME:
			return _load_menu_panel
		MenuState.SETTINGS:
			return _settings_panel
		MenuState.CREDITS:
			return _credits_panel
		MenuState.CONFIRM_NEW_GAME:
			return _confirm_dialog
	return null


func _populate_load_menu() -> void:
	var content: Node = _load_menu_panel.get_node("Margin/VBox/Content")
	if content == null:
		return

	for child in content.get_children():
		child.queue_free()

	# SaveManager.get_save_list() is currently a stub that always returns [].
	# Render the empty-state label; once SaveManager is implemented the for
	# loop below will run instead.
	var saves: Array = SaveManager.get_save_list()
	if saves.is_empty():
		var empty := Label.new()
		empty.text = "No save files found."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_theme_color_override("font_color", COLOR_TEXT_DIM)
		content.add_child(empty)
		return

	for save_info in saves:
		content.add_child(_create_save_entry(save_info))


func _create_save_entry(save_info: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = 60
	panel.add_theme_stylebox_override("panel", _make_panel_style())

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 15)
	panel.add_child(hbox)

	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var name_label := Label.new()
	var display_name: String = "Autosave" if save_info.get("is_autosave", false) else save_info.get("slot_name", "Save")
	name_label.text = display_name
	name_label.add_theme_font_size_override("font_size", 18)
	name_label.add_theme_color_override("font_color", COLOR_TEXT)
	info_vbox.add_child(name_label)

	var detail_label := Label.new()
	detail_label.text = "Day %d | %s" % [save_info.get("day", 0), save_info.get("timestamp", "")]
	detail_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	info_vbox.add_child(detail_label)

	hbox.add_child(info_vbox)

	var load_btn := _create_styled_button("Load")
	load_btn.custom_minimum_size = Vector2(80, 40)
	load_btn.pressed.connect(_on_load_save_pressed.bind(save_info.get("slot_name", "")))
	hbox.add_child(load_btn)

	var delete_btn := _create_styled_button("Delete")
	delete_btn.custom_minimum_size = Vector2(80, 40)
	delete_btn.pressed.connect(_on_delete_save_pressed.bind(save_info.get("slot_name", "")))
	hbox.add_child(delete_btn)

	return panel


func _on_load_save_pressed(slot_name: String) -> void:
	can_input = false
	_play_sfx(SFX_CONFIRM)
	if SaveManager.load_game(slot_name):
		_begin_transition_to_game()
	else:
		can_input = true


func _on_delete_save_pressed(slot_name: String) -> void:
	if SaveManager.delete_save(slot_name):
		_play_sfx(SFX_BACK)
		_populate_load_menu()
		# Continue is at index 0 — update its disabled state.
		if not _main_menu_buttons.is_empty():
			_main_menu_buttons[0].disabled = not SaveManager.has_saves()


# =============================================================================
# SETTINGS CALLBACKS
# =============================================================================
func _on_fullscreen_toggled(pressed: bool) -> void:
	if pressed:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


# =============================================================================
# AUDIO
# =============================================================================
func _play_sfx(sfx_id: String) -> void:
	# Route through SignalBus so AudioManager handles pooling and missing-file
	# fallbacks. AudioManager loads from res://assets/audio/sfx_<id>.wav.
	SignalBus.publish("audio.sfx", {"sfx_id": sfx_id, "position": Vector2.ZERO})


# =============================================================================
# TRANSITION TO GAME
# =============================================================================
func _on_cutscene_completed(cutscene_id: String) -> void:
	if cutscene_id != "game_intro":
		return
	_begin_transition_to_game()


func _begin_transition_to_game() -> void:
	"""Fade audio + screen and change to the main game scene. Called after the
	intro cutscene has wrapped up — Main.gd handles spawning systems and
	starting the first round on its own."""
	if not _is_transitioning:
		_is_transitioning = true
		can_input = false

	# Fade music down so the scene change isn't jarring. MusicDirector will
	# restart the song on game.started in Main.tscn, so dropping the bus dB is
	# the cleanest hand-off.
	var music_bus := AudioServer.get_bus_index("Music")
	if music_bus != -1:
		var tween := create_tween()
		tween.tween_method(func(db: float) -> void:
			AudioServer.set_bus_volume_db(music_bus, db)
		, AudioServer.get_bus_volume_db(music_bus), -40.0, 1.0)

	var screen_tween := create_tween()
	screen_tween.tween_property(_fade_overlay, "color:a", 1.0, 0.5)
	screen_tween.tween_callback(_change_to_main_scene)


func _change_to_main_scene() -> void:
	var path := "res://Scenes/Main.tscn"
	if not ResourceLoader.exists(path):
		push_error("TitleScreen: Main scene not found at %s" % path)
		can_input = true
		_is_transitioning = false
		return
	get_tree().change_scene_to_file(path)
