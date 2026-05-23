extends CanvasLayer
class_name GameDebugOverlay

## GameDebugOverlay — In-game debug HUD for Messy.
##
## Toggle with F7 (configurable in DebugConfig.DEBUG_OVERLAY_KEY).
##
## Features:
##   - Performance panel: top-N most expensive PerfMon scopes
##   - Memory panel: node count, static/video mem, FPS, orphan nodes
##   - Game state summary: phase, round, score, chaos
##   - Only visible in debug builds

# =============================================================================
# STATE
# =============================================================================

var is_overlay_visible: bool = false

# Panel nodes
var root_control: Control
var perf_panel: PanelContainer
var perf_label: RichTextLabel
var mem_label: RichTextLabel
var game_state_label: RichTextLabel

# =============================================================================
# ENGINE CALLBACKS
# =============================================================================

func _ready() -> void:
	layer = 100  # Above everything
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	set_overlay_visible(false)

	# Connect to monitor signals
	var perf_mon = get_node_or_null("/root/PerfMon")
	if perf_mon and perf_mon.has_signal("profiling_updated"):
		perf_mon.profiling_updated.connect(_on_profiling_updated)

	var mem_mon = get_node_or_null("/root/MemMon")
	if mem_mon and mem_mon.has_signal("memory_updated"):
		mem_mon.memory_updated.connect(_on_memory_updated)


func _input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == DebugConfig.DEBUG_OVERLAY_KEY:
			set_overlay_visible(not is_overlay_visible)
			get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if not is_overlay_visible:
		return
	_update_game_state_panel()

# =============================================================================
# PUBLIC API
# =============================================================================

func set_overlay_visible(toggle: bool) -> void:
	is_overlay_visible = toggle
	if root_control:
		root_control.visible = toggle

# =============================================================================
# UI CONSTRUCTION
# =============================================================================

func _build_ui() -> void:
	root_control = Control.new()
	root_control.name = "DebugRoot"
	root_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_control)

	_build_perf_panel()


func _build_perf_panel() -> void:
	perf_panel = PanelContainer.new()
	perf_panel.name = "PerfPanel"
	perf_panel.anchors_preset = Control.PRESET_TOP_RIGHT
	perf_panel.anchor_left = 1.0
	perf_panel.anchor_right = 1.0
	perf_panel.anchor_top = 0.0
	perf_panel.anchor_bottom = 0.0
	perf_panel.offset_left = -300
	perf_panel.offset_right = -8
	perf_panel.offset_top = 8
	perf_panel.offset_bottom = 320
	perf_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Semi-transparent dark background
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.1, 0.85)
	style.border_color = Color(0.4, 0.35, 0.25, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(8)
	perf_panel.add_theme_stylebox_override("panel", style)

	var vbox = VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Header
	var header = Label.new()
	header.text = "MESSY DEBUG [F7]"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 11)
	header.add_theme_color_override("font_color", Color(0.9, 0.8, 0.5))
	vbox.add_child(header)

	# Separator
	vbox.add_child(HSeparator.new())

	# Scope timings
	perf_label = RichTextLabel.new()
	perf_label.bbcode_enabled = true
	perf_label.fit_content = true
	perf_label.scroll_active = false
	perf_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	perf_label.add_theme_font_size_override("normal_font_size", 10)
	perf_label.add_theme_font_size_override("bold_font_size", 10)
	perf_label.add_theme_color_override("default_color", Color(0.85, 0.85, 0.85))
	vbox.add_child(perf_label)

	# Separator
	vbox.add_child(HSeparator.new())

	# Memory stats
	mem_label = RichTextLabel.new()
	mem_label.bbcode_enabled = true
	mem_label.fit_content = true
	mem_label.scroll_active = false
	mem_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mem_label.add_theme_font_size_override("normal_font_size", 10)
	mem_label.add_theme_font_size_override("bold_font_size", 10)
	mem_label.add_theme_color_override("default_color", Color(0.75, 0.8, 0.85))
	vbox.add_child(mem_label)

	# Separator
	vbox.add_child(HSeparator.new())

	# Game state
	game_state_label = RichTextLabel.new()
	game_state_label.bbcode_enabled = true
	game_state_label.fit_content = true
	game_state_label.scroll_active = false
	game_state_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_state_label.add_theme_font_size_override("normal_font_size", 10)
	game_state_label.add_theme_font_size_override("bold_font_size", 10)
	game_state_label.add_theme_color_override("default_color", Color(0.7, 0.85, 0.7))
	vbox.add_child(game_state_label)

	perf_panel.add_child(vbox)
	root_control.add_child(perf_panel)

# =============================================================================
# UPDATE CALLBACKS
# =============================================================================

func _on_profiling_updated(data: Dictionary) -> void:
	if not is_overlay_visible or not perf_label:
		return

	# Sort scopes by avg_usec descending, take top N
	var entries: Array = []
	for scope_name in data.keys():
		var d = data[scope_name]
		entries.append({
			"name": scope_name,
			"avg": d.avg_usec,
			"max": d.max_usec,
			"last": d.last_usec,
		})

	entries.sort_custom(func(a, b): return a.avg > b.avg)

	var top_n = mini(entries.size(), DebugConfig.PERF_OVERLAY_TOP_N)
	var lines: PackedStringArray = []
	lines.append("[b]Top %d Scopes[/b]" % top_n)
	lines.append("")

	for i in range(top_n):
		var e = entries[i]
		# Color-code: green < 2ms, yellow 2-8ms, red > 8ms
		var color_tag: String
		if e.avg < 2000:
			color_tag = "color=#88cc88"
		elif e.avg < 8000:
			color_tag = "color=#cccc66"
		else:
			color_tag = "color=#cc6666"

		lines.append("[%s]%s[/color]" % [color_tag, e.name])
		lines.append("  avg: %.1f us | max: %d us | last: %d us" % [e.avg, e.max, e.last])

	if entries.size() == 0:
		lines.append("[color=#666666]No scopes recorded[/color]")

	perf_label.text = "\n".join(lines)


func _on_memory_updated(data: Dictionary) -> void:
	if not is_overlay_visible or not mem_label:
		return

	var lines: PackedStringArray = []
	lines.append("[b]Memory[/b]")
	lines.append("Nodes: %d  |  Orphans: %d" % [
		data.get("node_count", 0), data.get("orphan_nodes", 0)])
	lines.append("Static: %.1f MB  |  VRAM: %.1f MB" % [
		data.get("static_mem_mb", 0.0), data.get("video_mem_mb", 0.0)])
	lines.append("FPS: %d  |  Frame: %.1f ms" % [
		data.get("fps", 0), data.get("frame_time_msec", 0.0)])

	mem_label.text = "\n".join(lines)


func _update_game_state_panel() -> void:
	if not game_state_label:
		return

	var lines: PackedStringArray = []
	lines.append("[b]Game State[/b]")

	var phase_name: String = GameState.GamePhase.keys()[GameState.phase] if GameState.phase < GameState.GamePhase.size() else "?"
	lines.append("Phase: %s  |  Round: %d" % [phase_name, GameState.current_round])
	lines.append("Score: %d  |  Total: %d" % [GameState.round_score, GameState.total_score])
	lines.append("Stars: %d avail / %d earned" % [GameState.stars_available, GameState.stars_earned])

	# Chaos / messiness
	lines.append("Chaos: %d particles  |  Messy: %.0f%%" % [
		GameState.current_chaos_particles,
		GameState.get_messiness_ratio() * 100.0])

	game_state_label.text = "\n".join(lines)
