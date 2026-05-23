extends CanvasLayer
## DialogueUI - Renders dialogue lines and choices for DialogueManager.
##
## Built procedurally (matches GameHUD/StackUI style — no .tscn dependency).
## Lives on a high CanvasLayer so it sits above gameplay UI. Listens to
## DialogueManager directly because both are autoloads and the signal
## connection only needs to happen once at boot.
##
## Visual style: warm dark panel against parchment text, matching the title
## screen palette. Typewriter effect is 0.03s/char; pressing
## `action_primary` skips to the full line.

const TYPEWRITER_SPEED := 0.03  # seconds per character
const CHOICES_REVEAL_DELAY := 0.4  # after typewriter finishes
const PANEL_HEIGHT := 320
const PANEL_MARGIN := 32
const PORTRAIT_SIZE := 240

# Messy color palette (see docs/design-colors.md) — synced with TitleScreen.
const COLOR_GRAPHITE := Color("2A2B2E")
const COLOR_CYAN := Color("1FD3D7")
const COLOR_PINK := Color("D952A8")
const COLOR_ORANGE := Color("FFA400")

const COLOR_PANEL_BG := Color(0.16, 0.16, 0.18, 0.96)   # graphite glass
const COLOR_PANEL_BORDER := COLOR_PINK
const COLOR_TEXT := Color(0.95, 0.92, 0.96)              # cool near-white
const COLOR_SPEAKER := COLOR_CYAN                        # speaker pops in cyan
const COLOR_CHOICE_BG := Color(0.18, 0.18, 0.22, 0.92)
# const COLOR_CHOICE_BORDER := COLOR_PINK.darkened(0.3)
const COLOR_CHOICE_BORDER := Color("97236F")

# =============================================================================
# UI NODES
# =============================================================================
var _root_control: Control
var _panel: PanelContainer
var _portrait: TextureRect
var _speaker_label: Label
var _dialogue_label: RichTextLabel
var _continue_indicator: Label
var _choices_container: VBoxContainer

# =============================================================================
# TYPEWRITER STATE
# =============================================================================
var _target_text: String = ""
var _current_char_index: int = 0
var _typewriter_timer: float = 0.0
var _is_typing: bool = false
var _portraits_cache: Dictionary = {}


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	layer = 100  # Above HUD, below scene transitions if any.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false

	DialogueManager.dialogue_started.connect(_on_dialogue_started)
	DialogueManager.dialogue_line_changed.connect(_on_line_changed)
	DialogueManager.dialogue_choice_presented.connect(_on_choices_presented)
	DialogueManager.dialogue_ended.connect(_on_dialogue_ended)


func _build_ui() -> void:
	_root_control = Control.new()
	_root_control.name = "Root"
	_root_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root_control)

	_panel = PanelContainer.new()
	_panel.name = "DialoguePanel"
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_panel.offset_left = PANEL_MARGIN
	_panel.offset_right = -PANEL_MARGIN
	_panel.offset_top = -(PANEL_HEIGHT + PANEL_MARGIN)
	_panel.offset_bottom = -PANEL_MARGIN
	_panel.add_theme_stylebox_override("panel", _make_panel_style())
	_root_control.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	_panel.add_child(margin)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 28)
	margin.add_child(hbox)

	_portrait = TextureRect.new()
	_portrait.name = "Portrait"
	_portrait.custom_minimum_size = Vector2(PORTRAIT_SIZE, PORTRAIT_SIZE)
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hbox.add_child(_portrait)

	var content_box := VBoxContainer.new()
	content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_box.add_theme_constant_override("separation", 8)
	hbox.add_child(content_box)

	_speaker_label = Label.new()
	_speaker_label.name = "Speaker"
	_speaker_label.add_theme_font_size_override("font_size", 32)
	_speaker_label.add_theme_color_override("font_color", COLOR_SPEAKER)
	content_box.add_child(_speaker_label)

	_dialogue_label = RichTextLabel.new()
	_dialogue_label.name = "Text"
	_dialogue_label.fit_content = true
	_dialogue_label.bbcode_enabled = true
	_dialogue_label.scroll_active = false
	_dialogue_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dialogue_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dialogue_label.add_theme_font_size_override("normal_font_size", 26)
	_dialogue_label.add_theme_color_override("default_color", COLOR_TEXT)
	content_box.add_child(_dialogue_label)

	_choices_container = VBoxContainer.new()
	_choices_container.name = "Choices"
	_choices_container.add_theme_constant_override("separation", 6)
	content_box.add_child(_choices_container)

	_continue_indicator = Label.new()
	_continue_indicator.name = "ContinueIndicator"
	_continue_indicator.text = "▼"
	_continue_indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_continue_indicator.add_theme_font_size_override("font_size", 26)
	_continue_indicator.add_theme_color_override("font_color", COLOR_CYAN)
	content_box.add_child(_continue_indicator)


func _make_panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_PANEL_BG
	style.border_color = COLOR_PANEL_BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	style.shadow_color = COLOR_PINK * Color(1, 1, 1, 0.2)
	style.shadow_size = 10
	return style


# =============================================================================
# DIALOGUE MANAGER HANDLERS
# =============================================================================
func _on_dialogue_started(_dialogue_data: DialogueDefinition, _npc_id: String) -> void:
	visible = true
	_clear_choices()


func _on_line_changed(line: Dictionary) -> void:
	_speaker_label.text = line.get("speaker_name", "")
	_set_portrait(line.get("speaker_name", ""), line.get("portrait_path", ""))
	_clear_choices()

	var has_choices: bool = line.get("choices", []).size() > 0
	_continue_indicator.visible = not has_choices

	_start_typewriter(line.get("text", ""))


func _on_choices_presented(choices: Array) -> void:
	_continue_indicator.visible = false
	_clear_choices()

	# Hold choices until the typewriter has caught up to give the player a
	# chance to read the full line before being asked to pick.
	if _is_typing:
		await get_tree().create_timer(CHOICES_REVEAL_DELAY).timeout

	for i in range(choices.size()):
		var choice: Dictionary = choices[i]
		var button := Button.new()
		button.text = choice.get("text", "")
		button.focus_mode = Control.FOCUS_ALL
		button.add_theme_font_size_override("font_size", 24)
		button.add_theme_color_override("font_color", COLOR_TEXT)
		button.add_theme_color_override("font_hover_color", COLOR_CYAN)
		button.add_theme_stylebox_override("normal", _make_choice_style(false))
		button.add_theme_stylebox_override("hover", _make_choice_style(true))
		button.add_theme_stylebox_override("focus", _make_choice_style(true))
		button.pressed.connect(_on_choice_selected.bind(i))
		_choices_container.add_child(button)

	if _choices_container.get_child_count() > 0:
		(_choices_container.get_child(0) as Control).grab_focus()


func _on_dialogue_ended() -> void:
	visible = false
	_clear_choices()
	_is_typing = false
	_dialogue_label.text = ""


func _on_choice_selected(choice_index: int) -> void:
	DialogueManager.select_choice(choice_index)


# =============================================================================
# TYPEWRITER
# =============================================================================
func _start_typewriter(text: String) -> void:
	_target_text = text
	_current_char_index = 0
	_typewriter_timer = 0.0
	_is_typing = true
	_dialogue_label.text = ""


func _process(delta: float) -> void:
	if not _is_typing:
		return
	_typewriter_timer += delta
	while _typewriter_timer >= TYPEWRITER_SPEED and _current_char_index < _target_text.length():
		_current_char_index += 1
		_dialogue_label.text = _target_text.substr(0, _current_char_index)
		_typewriter_timer -= TYPEWRITER_SPEED
	if _current_char_index >= _target_text.length():
		_is_typing = false
		_dialogue_label.text = _target_text


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _is_typing and (event.is_action_pressed("action_primary") or event.is_action_pressed("ui_accept")):
		_dialogue_label.text = _target_text
		_current_char_index = _target_text.length()
		_is_typing = false
		get_viewport().set_input_as_handled()


# =============================================================================
# HELPERS
# =============================================================================
func _make_choice_style(highlighted: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_CHOICE_BG.lightened(0.08) if highlighted else COLOR_CHOICE_BG
	style.border_color = COLOR_CYAN if highlighted else COLOR_CHOICE_BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	if highlighted:
		style.shadow_color = COLOR_CYAN * Color(1, 1, 1, 0.2)
		style.shadow_size = 4
	return style


func _set_portrait(speaker_name: String, custom_path: String = "") -> void:
	# Prefer an authored path first, fall back to the conventional location.
	if custom_path != "" and ResourceLoader.exists(custom_path):
		if not _portraits_cache.has(custom_path):
			_portraits_cache[custom_path] = load(custom_path)
		_portrait.texture = _portraits_cache[custom_path]
		_portrait.visible = true
		return

	if speaker_name != "":
		var derived := "res://Assets/Images/Portraits/%s.png" % speaker_name
		if ResourceLoader.exists(derived):
			if not _portraits_cache.has(derived):
				_portraits_cache[derived] = load(derived)
			_portrait.texture = _portraits_cache[derived]
			_portrait.visible = true
			return

	# No portrait found — collapse the slot so text expands.
	_portrait.texture = null
	_portrait.visible = false


func _clear_choices() -> void:
	for child in _choices_container.get_children():
		child.queue_free()
