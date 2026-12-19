extends Area2D
class_name Box
## Box - A container that holds Things of a specific type
##
## Boxes are positioned on the edges of the game board. Guys target them
## to take Things, and the player must return scattered Things to matching Boxes.
##
## Each managed Box projects Territory which decays over time or if impacted by
## Tantrums. Returning a Thing grows Territory. Guys inside territory chill out.


const TERRITORY_RADIUS_INITIAL := 80.0
const TERRITORY_RADIUS_MAX := 240.0
const TERRITORY_GROWTH_PER_RETURN := 14.0
const TERRITORY_DECAY_PER_SECOND := 4.0
const TERRITORY_TANTRUM_EROSION := 30.0
const TERRITORY_PULSE_SPEED := 2.0
const TERRITORY_RING_LAYERS := 3

# =============================================================================
# EXPORTS
# =============================================================================
@export var thing_type_id: String = "cyan_triangle"
@export var size: Vector2 = Vector2(48, 48)

# =============================================================================
# STATE
# =============================================================================
var thing_type: ThingTypes.ThingType
var things_inside: Array[Thing] = []
var is_empty: bool = true
var was_emptied_this_round: bool = false

# Territory state
var territory_radius: float = TERRITORY_RADIUS_INITIAL

# Visual
var _base_color: Color
var _glow_intensity: float = 0.0
var _reject_flash_intensity: float = 0.0
var _territory_pulse: float = 0.0

# Beat sync state
var _beat_pulse_intensity: float = 0.0
const _BEAT_PULSE_DECAY := 6.0      # Higher = snappier decay
const _BEAT_PULSE_DOWNBEAT := 1.0   # Pulse magnitude on bar-start ticks
const _BEAT_PULSE_BEAT := 0.6       # On non-downbeat 16ths
var _music_synced: bool = false     # Set true while a music subdivision tick has fired

# Orbit / corner snap state lives on BoxOrbitController — Boxes are dumb
# followers. The controller writes `global_position` each ACTIVE frame; the
# polygon-corner deposit gate (task 39) is read via
# BoxOrbitController.get_box_at_corner(idx), not via fields on the actor.


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	_setup_type()
	_setup_collision()
	_setup_visuals()
	_connect_signals()


func _setup_type() -> void:
	thing_type = ThingTypes.get_type(thing_type_id)
	if thing_type == null:
		push_error("Box: Invalid thing_type_id '%s'" % thing_type_id)
		thing_type = ThingTypes.get_type("cyan_triangle")
	
	_base_color = thing_type.color


func _setup_collision() -> void:
	collision_layer = 4  # boxes layer
	collision_mask = 2   # Detect things
	
	# Add collision shape if not present
	if get_node_or_null("CollisionShape2D") == null:
		var shape = CollisionShape2D.new()
		var rect = RectangleShape2D.new()
		rect.size = size
		shape.shape = rect
		add_child(shape)


func _setup_visuals() -> void:
	queue_redraw()


func _connect_signals() -> void:
	area_entered.connect(_on_area_entered)
	SignalBus.thing_returned_to_box.connect(_on_any_thing_returned)
	SignalBus.guy_entered_tantrum.connect(_on_any_guy_tantrum)
	SignalBus.music_subdivision.connect(_on_music_subdivision)


# =============================================================================
# DRAWING
# =============================================================================
func _draw() -> void:
	if thing_type == null:
		return
	
	if territory_radius > 0.0:
		_draw_territory_aura()
	
	var half_size = size * 0.5
	var rect = Rect2(-half_size, size)
	
	var bg_color = _base_color
	if is_empty:
		bg_color = bg_color.darkened(0.6)
		bg_color.a = 0.5
	else:
		bg_color = bg_color.darkened(0.3)
		bg_color.a = 0.8
	
	if _reject_flash_intensity > 0:
		var reject_color = Color.RED.lerp(Color.WHITE, 0.3)
		reject_color.a = _reject_flash_intensity * 0.8
		draw_rect(rect.grow(8), reject_color)
		bg_color = bg_color.lerp(Color.RED, _reject_flash_intensity * 0.5)
	
	if _glow_intensity > 0:
		var glow_color = _base_color.lightened(0.5)
		glow_color.a = _glow_intensity * 0.5
		draw_rect(rect.grow(4), glow_color)
	
	draw_rect(rect, bg_color)
	
	var border_color = _base_color if not is_empty else _base_color.darkened(0.4)
	draw_rect(rect, border_color, false, 3.0)
	
	var symbol_size = min(size.x, size.y) * 0.4
	var vertices = ThingTypes.get_shape_vertices(thing_type.shape)
	var scaled_vertices: PackedVector2Array = []
	
	for v in vertices:
		scaled_vertices.append(v * symbol_size * 0.5)
	
	var symbol_color = _base_color
	if is_empty:
		symbol_color.a = 0.3
	
	draw_colored_polygon(scaled_vertices, symbol_color)
	
	if things_inside.size() > 0:
		var font = ThemeDB.fallback_font
		var count_text = str(things_inside.size())
		var text_pos = half_size - Vector2(8, 6)
		draw_string(font, text_pos, count_text, HORIZONTAL_ALIGNMENT_RIGHT, -1, 18, Color.WHITE)


# =============================================================================
# THING MANAGEMENT
# =============================================================================
func add_thing(thing: Thing) -> void:
	if thing in things_inside:
		return
	
	things_inside.append(thing)
	thing.place_in_box(self)
	
	var was_empty = is_empty
	is_empty = false
	
	# Trigger restock event if was empty
	if was_empty:
		SignalBus.publish("box.restocked", {"box": self})
	
	SignalBus.publish("box.thing.added", {
		"box": self,
		"thing": thing,
		"count": things_inside.size()
	})
	
	# Visual feedback
	_flash_glow()
	queue_redraw()
	
	# Audio feedback
	SignalBus.publish("audio.sfx", {
		"sfx_id": "box_drop",
		"position": global_position
	})


func remove_thing(by_guy: Node2D = null) -> Thing:
	if things_inside.is_empty():
		return null
	
	var thing = things_inside.pop_back()
	
	# Calculate scatter position (random offset from box)
	var scatter_offset = Vector2(
		randf_range(-180, 180),
		randf_range(-180, 180)
	)
	var scatter_pos = global_position + scatter_offset
	
	thing.scatter_from_box(by_guy, scatter_pos)
	
	SignalBus.publish("box.thing.removed", {
		"box": self,
		"thing": thing,
		"count": things_inside.size()
	})
	
	# Check if now empty
	if things_inside.is_empty():
		is_empty = true
		was_emptied_this_round = true
		SignalBus.publish("box.emptied", {"box": self})
	
	queue_redraw()
	return thing


func has_things() -> bool:
	return not things_inside.is_empty()


func get_thing_count() -> int:
	return things_inside.size()


func get_thing_type_id() -> String:
	return thing_type_id


# =============================================================================
# COLLISION DETECTION
# =============================================================================
func _on_area_entered(area: Area2D) -> void:
	# Auto-collect things dropped nearby (only if they match)
	if area is Thing:
		var thing = area as Thing
		if thing.matches_box(self) and not thing.is_held_by_player and not thing.is_held_by_guy:
			add_thing(thing)


# =============================================================================
# VISUAL EFFECTS
# =============================================================================
func _draw_territory_aura() -> void:
	"""Draw concentric rings of decreasing alpha out to territory_radius.
	Modulated by both the smooth pulse phase and the beat-synced intensity.
	"""
	var pulse = sin(_territory_pulse) * 0.5 + 0.5  # 0..1 smooth carrier
	var beat_boost: float = _beat_pulse_intensity
	var combined: float = clampf(pulse + beat_boost * 0.6, 0.0, 1.0)
	var outer = territory_radius * (1.0 + combined * 0.08)
	
	var fill = _base_color
	fill.a = 0.10 + beat_boost * 0.06   # Brightness pumps on the beat too
	draw_circle(Vector2.ZERO, outer * 0.95, fill)


func _flash_glow() -> void:
	var tween = create_tween()
	tween.tween_property(self, "_glow_intensity", 1.0, 0.1)
	tween.tween_property(self, "_glow_intensity", 0.0, 0.3)
	tween.tween_callback(queue_redraw)


func flash_reject() -> void:
	"""Flash red/white when player attempts to drop wrong thing type."""
	# Kill any existing reject tween
	var tween = create_tween()
	# Quick flash up, slower fade out
	tween.tween_property(self, "_reject_flash_intensity", 1.0, 0.05)
	tween.tween_property(self, "_reject_flash_intensity", 0.0, 0.25)
	tween.tween_callback(queue_redraw)
	
	# Emit signal for audio/visual coordination
	SignalBus.publish("box.reject", {
		"box": self,
		"thing_type_id": thing_type_id
	})


func _process(delta: float) -> void:
	if not GameState.is_paused and GameState.phase == GameState.GamePhase.ACTIVE:
		var prev = territory_radius
		territory_radius = maxf(0.0, territory_radius - TERRITORY_DECAY_PER_SECOND * delta)
		
		if not _music_synced:
			_territory_pulse += delta * TERRITORY_PULSE_SPEED
		
		if _beat_pulse_intensity > 0.0:
			_beat_pulse_intensity = maxf(0.0,
				_beat_pulse_intensity - delta * _BEAT_PULSE_DECAY)
		if absf(territory_radius - prev) > 0.5:
			queue_redraw()
	
	if territory_radius > 0.0:
		queue_redraw()
	
	if _glow_intensity > 0 or _reject_flash_intensity > 0:
		queue_redraw()


# =============================================================================
# TERRITORY
# =============================================================================
func _on_any_thing_returned(_thing: Node2D, box: Node2D) -> void:
	if box != self:
		return
	territory_radius = minf(territory_radius + TERRITORY_GROWTH_PER_RETURN, TERRITORY_RADIUS_MAX)
	queue_redraw()


func _on_any_guy_tantrum(guy: Node2D) -> void:
	if guy == null or not is_instance_valid(guy):
		return
	if not (guy is Node2D):
		return
	var dist = (guy as Node2D).global_position.distance_to(global_position)
	if dist > territory_radius:
		return
	
	var erosion := TERRITORY_TANTRUM_EROSION
	if "preferred_thing_type_id" in guy and guy.preferred_thing_type_id == thing_type_id:
		erosion *= 1.5
	
	territory_radius = maxf(0.0, territory_radius - erosion)
	queue_redraw()


# =============================================================================
# MUSIC SYNC
# =============================================================================
func _on_music_subdivision(division: int, index: int, _bar: int, _absolute_index: int) -> void:
	"""
	On a 4/4 song this produces 16 ticks per bar; advancing pulse by
	(2*PI / 16) means one full sine cycle per bar, with a punchy boost
	on every tick and a bigger boost on downbeats (index % 4 == 0).
	"""
	if division != 4:
		return
	_music_synced = true
	# Advance the smooth carrier in lockstep with the music.
	_territory_pulse += TAU / 16.0
	# Punch the beat pulse: bigger on downbeats than off-beats.
	var is_downbeat: bool = (index % 4) == 0
	_beat_pulse_intensity = _BEAT_PULSE_DOWNBEAT if is_downbeat else _BEAT_PULSE_BEAT
	if territory_radius > 0.0:
		queue_redraw()


# =============================================================================
# ROUND MANAGEMENT
# =============================================================================
func reset_for_round() -> void:
	was_emptied_this_round = false
	territory_radius = TERRITORY_RADIUS_INITIAL
	queue_redraw()


func spawn_initial_things(count: int, thing_scene: PackedScene) -> void:
	"""Spawn initial things in this box at round start."""
	for i in range(count):
		var thing = thing_scene.instantiate() as Thing
		thing.thing_type_id = thing_type_id
		get_parent().add_child(thing)
		add_thing(thing)
