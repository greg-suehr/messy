extends Area2D
class_name Guy
## Guys spawn in the center of the board, target Boxes to acquire Things,
## and scatter them across the board.

# =============================================================================
# CONSTANTS
# =============================================================================
# Timing
const PATIENCE_LONGING_THRESHOLD := 20.0  # Seconds before entering Longing
const PATIENCE_TANTRUM_THRESHOLD := 30.0  # Seconds before Tantrum
const SPAWN_FADE_DURATION := 0.8  # Fade-in time
const BOUNCE_DURATION := 0.3  # Post-spawn bounce animation

const CARRYING_MAX_DURATION := 12.0

# Movement - Steering
const STEERING_ACCEL := 12.0           # How fast velocity converges on desired
const SEPARATION_RADIUS := 32.0        # Distance to start avoiding other guys
const SEPARATION_STRENGTH := 220.0     # Force pushing guys apart
const PLAYER_AVOIDANCE_RADIUS := 56.0  # Give the player a wider berth
const PLAYER_AVOIDANCE_STRENGTH := 260.0
const WALL_AVOIDANCE_MARGIN := 48.0    # Distance from board edge to start steering away
const WALL_AVOIDANCE_STRENGTH := 320.0

# Arrival
const ARRIVAL_SLOWDOWN_RADIUS := 60.0  # Within this distance, scale desired speed down
const BOX_ARRIVAL_RADIUS := 40.0       # Distance at which we consider ourselves "at" the box
const DROP_ARRIVAL_RADIUS := 28.0      # Distance at which we drop the carried Thing
const EXIT_ARRIVAL_RADIUS := 50.0      # Distance to exit before despawn

# Visual
const GUY_SIZE := 16.0
const LONGING_PULSE_SPEED := 4.0

# Territory system
const CLAIM_GRACE_PERIOD := 3.0

# =============================================================================
# ENUMS
# =============================================================================
enum State {
	SPAWNING,   # Fading in at spawn point
	SEEKING,    # Moving toward target box
	AT_BOX,     # At box, taking a thing
	CARRYING,   # Has thing, moving to drop point
	LONGING,    # Can't find thing, getting upset
	TANTRUM,    # Exploding into chaos particles
	LEAVING,    # Exiting the board
	INACTIVE    # Despawned
}

# =============================================================================
# EXPORTS
# =============================================================================
@export var guy_type_id: String = "normal"

# =============================================================================
# STATE
# =============================================================================
var state: State = State.INACTIVE
var guy_type: GuyTypes.GuyType

# Targeting
var preferred_thing_type_id: String = ""
var target_box: Box = null
var target_position: Vector2 = Vector2.ZERO
var exit_position: Vector2 = Vector2.ZERO

# Held thing
var held_thing: Thing = null

# Patience system
var patience_timer: float = 0.0
var is_longing: bool = false

# Territory claim
var is_claimed: bool = false
var _claim_grace_timer: float = 0.0
var _claiming_box: Box = null

# Carrying timeout
var _carry_timer: float = 0.0

# Movement
var _current_velocity: Vector2 = Vector2.ZERO

# Spawning animation
var _spawn_timer: float = 0.0
var _spawn_alpha: float = 0.0
var _bounce_scale: float = 1.0

# Visual effects
var _pulse_timer: float = 0.0
var _base_color: Color

# References
var _game_board: GameBoard = null
var _guy_spawner = null  # Reference to spawner for neighbor queries


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	_setup_type()
	_setup_collision()
	add_to_group("guys")


func _setup_type() -> void:
	guy_type = GuyTypes.get_type(guy_type_id)
	if guy_type == null:
		push_error("Guy: Invalid guy_type_id '%s'" % guy_type_id)
		guy_type = GuyTypes.get_type("normal")
	
	_base_color = guy_type.color


func _setup_collision() -> void:
	collision_layer = GameBoard.LAYER_GUYS
	collision_mask = GameBoard.LAYER_BOXES | GameBoard.LAYER_THINGS
	
	# Add collision shape if not present
	if get_node_or_null("CollisionShape2D") == null:
		var shape = CollisionShape2D.new()
		var circle = CircleShape2D.new()
		circle.radius = GUY_SIZE * 0.5
		shape.shape = circle
		add_child(shape)


func initialize(thing_type_id: String, box: Box, exit_pos: Vector2) -> void:
	"""Initialize the guy with targeting information."""
	preferred_thing_type_id = thing_type_id
	target_box = box
	exit_position = exit_pos
	
	_game_board = get_parent() as GameBoard
	if _game_board == null:
		_game_board = get_node_or_null("/root/Main/GameBoard")
	
	_guy_spawner = get_node_or_null("/root/Main/GuySpawner")
	
	if not SignalBus.box_restocked.is_connected(_on_any_box_restocked):
		SignalBus.box_restocked.connect(_on_any_box_restocked)
	
	_enter_state(State.SPAWNING)
	
	SignalBus.publish("guy.spawned", {
		"guy": self,
		"guy_type_id": guy_type_id
	})


func set_game_board(board: GameBoard) -> void:
	_game_board = board


# =============================================================================
# STATE MACHINE
# =============================================================================
func _enter_state(new_state: State) -> void:
	var _old_state = state
	state = new_state
	
	match new_state:
		State.SPAWNING:
			_spawn_timer = 0.0
			_spawn_alpha = 0.0
			_bounce_scale = 0.5
			modulate.a = 0.0
		
		State.SEEKING:
			patience_timer = 0.0
			is_longing = false
			if target_box and is_instance_valid(target_box):
				target_position = target_box.global_position
			SignalBus.publish("guy.targeting", {
				"guy": self,
				"box": target_box
			})
		
		State.AT_BOX:
			# Brief pause at box before taking thing
			pass
		
		State.CARRYING:
			# Fresh carry timer
			_carry_timer = 0.0
			# Calculate drop position (scatter far from box)
			
			if target_box and is_instance_valid(target_box):
				var method_selector = randi() % 3;
				if method_selector == 0:
					target_position = _scatter_near(target_box, guy_type.near_offset_range)
				elif method_selector == 1:
					target_position = _scatter_across(target_box, guy_type.across_jitter)
				else:
					target_position = _scatter_random()
			else:
				target_position = _scatter_random()
			
			if _game_board:
				target_position = _game_board.clamp_to_board(target_position, GUY_SIZE * 2.5)
		
		State.LONGING:
			is_longing = true
			_pulse_timer = 0.0
			SignalBus.publish("guy.longing", {
				"guy": self,
				"duration": PATIENCE_TANTRUM_THRESHOLD - patience_timer
			})
		
		State.TANTRUM:
			_trigger_tantrum()
		
		State.LEAVING:
			target_position = exit_position
			SignalBus.publish("guy.left", {"guy": self})
		
		State.INACTIVE:
			if SignalBus.box_restocked.is_connected(_on_any_box_restocked):
				SignalBus.box_restocked.disconnect(_on_any_box_restocked)
			SignalBus.publish("guy.despawned", {"guy": self})
			queue_free()


# =============================================================================
# PROCESS
# =============================================================================
func _process(delta: float) -> void:
	if GameState.is_paused:
		return
	
	match state:
		State.SEEKING, State.AT_BOX, State.CARRYING, State.LONGING, State.LEAVING:
			_update_claim(delta)
	
	match state:
		State.SPAWNING:
			_process_spawning(delta)
		State.SEEKING:
			_process_seeking(delta)
		State.AT_BOX:
			_process_at_box(delta)
		State.CARRYING:
			_process_carrying(delta)
		State.LONGING:
			_process_longing(delta)
		State.TANTRUM:
			pass  # Handled by animation
		State.LEAVING:
			_process_leaving(delta)
	
	queue_redraw()


func _process_spawning(delta: float) -> void:
	_spawn_timer += delta
	
	# Fade in
	var fade_progress = _spawn_timer / SPAWN_FADE_DURATION
	_spawn_alpha = clampf(fade_progress, 0.0, 1.0)
	modulate.a = _spawn_alpha
	
	# Bounce animation after fade completes
	if _spawn_timer > SPAWN_FADE_DURATION:
		var bounce_progress = (_spawn_timer - SPAWN_FADE_DURATION) / BOUNCE_DURATION
		if bounce_progress < 1.0:
			# Elastic bounce effect
			_bounce_scale = 1.0 + 0.3 * sin(bounce_progress * PI) * (1.0 - bounce_progress)
		else:
			_bounce_scale = 1.0
			_enter_state(State.SEEKING)


func _process_seeking(delta: float) -> void:
	# Update patience timer
	if not is_claimed:
		patience_timer += delta
	
	# Check for longing state
	if patience_timer >= PATIENCE_LONGING_THRESHOLD and not is_longing:
		_enter_state(State.LONGING)
		return
	
	# Refresh target_position from the (possibly moving) box every frame.
	if target_box and is_instance_valid(target_box):
		target_position = target_box.global_position
	
	_move_toward_target(delta, true)
	
	# Check if reached target box
	if target_box and is_instance_valid(target_box):
		var dist_to_box = global_position.distance_to(target_box.global_position)
		if dist_to_box < BOX_ARRIVAL_RADIUS:
			_enter_state(State.AT_BOX)


func _process_at_box(delta: float) -> void:
	# Continue patience timer while at box
	if not is_claimed:
		patience_timer += delta
	
	if patience_timer >= PATIENCE_LONGING_THRESHOLD and not is_longing:
		_enter_state(State.LONGING)
		return
	
	# Try to take a thing from the box
	if target_box and is_instance_valid(target_box):
		if target_box.has_things():
			var thing = target_box.remove_thing(self)
			if thing:
				_pick_up_thing(thing)
				_enter_state(State.CARRYING)
				return
		
		# Box is empty - immediately enter longing
		_enter_state(State.LONGING)
	else:
		# Box disappeared - find another or leave
		_find_new_target_or_leave()


func _process_carrying(delta: float) -> void:
	# Reset patience since we have a thing
	patience_timer = 0.0
	
	_carry_timer += delta
	if _carry_timer >= CARRYING_MAX_DURATION:
		_drop_thing()
		
		if randf() < 0.5:
			_find_new_target_or_leave()
		else:
			_enter_state(State.LEAVING)
		return
	
	_move_toward_target(delta, true)
	
	if held_thing and is_instance_valid(held_thing):
		held_thing.global_position = global_position + Vector2(0, -GUY_SIZE)
	
	var dist_to_target = global_position.distance_to(target_position)
	if dist_to_target < DROP_ARRIVAL_RADIUS:
		_drop_thing()
		
		if randf() < 0.7: # TODO: make tunable
			_find_new_target_or_leave()
		else:
			_enter_state(State.LEAVING)


func _process_longing(delta: float) -> void:
	if not is_claimed:
		patience_timer += delta
	_pulse_timer += delta
	
	var wander_dir = Vector2(
		sin(_pulse_timer * 3.0),
		cos(_pulse_timer * 2.5)
	).normalized()
	var desired = wander_dir * guy_type.move_speed * 0.3
	
	desired += _separation_force()
	desired += _wall_avoidance_force()
	
	var max_speed = guy_type.move_speed * 0.5
	desired = desired.limit_length(max_speed)
	_current_velocity = _current_velocity.lerp(desired, delta * STEERING_ACCEL)
	_current_velocity = _current_velocity.limit_length(max_speed)
	
	global_position += _current_velocity * delta
	if _game_board:
		global_position = _game_board.clamp_to_board(global_position, GUY_SIZE)
	
	# Check for tantrum
	if patience_timer >= PATIENCE_TANTRUM_THRESHOLD:
		_enter_state(State.TANTRUM)


func _process_leaving(delta: float) -> void:
	target_position = exit_position
	_move_toward_target(delta, false)
	
	if _game_board:
		var dist_to_exit = global_position.distance_to(exit_position)
		if not _game_board.is_inside_board(global_position) and dist_to_exit < EXIT_ARRIVAL_RADIUS:
			_enter_state(State.INACTIVE)


# =============================================================================
# STEERING MOVEMENT
# =============================================================================
func _move_toward_target(delta: float, do_board_clamp: bool) -> void:
	var max_speed = guy_type.move_speed
	
	var to_target = target_position - global_position
	var dist = to_target.length()
	var seek_force := Vector2.ZERO
	if dist > 0.5:
		var desired_speed = max_speed
		if dist < ARRIVAL_SLOWDOWN_RADIUS:
			desired_speed = max_speed * (dist / ARRIVAL_SLOWDOWN_RADIUS)
		seek_force = (to_target / dist) * desired_speed
	
	var separation = _separation_force()
	
	var wall_force := Vector2.ZERO
	if state != State.LEAVING:
		wall_force = _wall_avoidance_force()
	
	var desired_velocity = seek_force + separation + wall_force
	desired_velocity = desired_velocity.limit_length(max_speed)
	
	var lerp_t = 1.0 - exp(-STEERING_ACCEL * delta)
	_current_velocity = _current_velocity.lerp(desired_velocity, lerp_t)
	_current_velocity = _current_velocity.limit_length(max_speed)
	
	global_position += _current_velocity * delta
	
	if do_board_clamp and _game_board and state != State.LEAVING:
		global_position = _game_board.clamp_to_board(global_position, GUY_SIZE)


func _update_claim(delta: float) -> void:
	if _game_board == null:
		return
	
	var matching_box: Box = null
	for box in _game_board.active_boxes:
		if not is_instance_valid(box):
			continue
		if box.thing_type_id != preferred_thing_type_id:
			continue
			
		var radius: float = 0.0
		if "territory_radius" in box:
			radius = box.territory_radius
		if radius <= 0:
			continue
		if global_position.distance_to(box.global_position) <= radius:
			matching_box = box
			break 
	
	if matching_box != null:
		is_claimed = true
		_claim_grace_timer = 0.0
		_claiming_box = matching_box
	else:
		if is_claimed:
			_claim_grace_timer += delta
			if _claim_grace_timer >= CLAIM_GRACE_PERIOD:
				is_claimed = false
				_claiming_box = null
				_claim_grace_timer = 0.0


func _separation_force() -> Vector2:
	"""Push away from nearby guys and the player. Inverse-distance falloff."""
	var force = Vector2.ZERO
	
	# Avoid other guys
	var others: Array = []
	if _guy_spawner and "active_guys" in _guy_spawner:
		others = _guy_spawner.active_guys
	elif _game_board:
		others = _game_board.active_guys
	
	for other in others:
		if other == self or not is_instance_valid(other):
			continue
		
		var to_other = other.global_position - global_position
		var distance = to_other.length()
		
		if distance < SEPARATION_RADIUS and distance > 0.001:
			var strength = (1.0 - distance / SEPARATION_RADIUS) * SEPARATION_STRENGTH
			force -= (to_other / distance) * strength
	
	# Avoid player
	var player = _get_player()
	if player:
		var to_player = player.global_position - global_position
		var distance = to_player.length()
		
		if distance < PLAYER_AVOIDANCE_RADIUS and distance > 0.001:
			var strength = (1.0 - distance / PLAYER_AVOIDANCE_RADIUS) * PLAYER_AVOIDANCE_STRENGTH
			force -= (to_player / distance) * strength
	
	return force


func _wall_avoidance_force() -> Vector2:
	if _game_board == null:
		return Vector2.ZERO
	
	var rect: Rect2 = _game_board.board_rect
	if rect.size == Vector2.ZERO:
		return Vector2.ZERO
	
	var pos = global_position
	var dist_left = pos.x - rect.position.x
	var dist_right = rect.end.x - pos.x
	var dist_top = pos.y - rect.position.y
	var dist_bottom = rect.end.y - pos.y
	
	var force = Vector2.ZERO
	if dist_left < WALL_AVOIDANCE_MARGIN:
		force.x += (1.0 - max(dist_left, 0.0) / WALL_AVOIDANCE_MARGIN) * WALL_AVOIDANCE_STRENGTH
	if dist_right < WALL_AVOIDANCE_MARGIN:
		force.x -= (1.0 - max(dist_right, 0.0) / WALL_AVOIDANCE_MARGIN) * WALL_AVOIDANCE_STRENGTH
	if dist_top < WALL_AVOIDANCE_MARGIN:
		force.y += (1.0 - max(dist_top, 0.0) / WALL_AVOIDANCE_MARGIN) * WALL_AVOIDANCE_STRENGTH
	if dist_bottom < WALL_AVOIDANCE_MARGIN:
		force.y -= (1.0 - max(dist_bottom, 0.0) / WALL_AVOIDANCE_MARGIN) * WALL_AVOIDANCE_STRENGTH
	
	return force


func _get_player() -> Node2D:
	var players = get_tree().get_nodes_in_group("player")
	if not players.is_empty():
		return players[0] as Node2D
	return null


# =============================================================================
# THING MANAGEMENT
# =============================================================================
func _pick_up_thing(thing: Thing) -> void:
	held_thing = thing
	thing.pick_up_by_guy(self)
	
	SignalBus.publish("guy.took_thing", {
		"guy": self,
		"thing": thing,
		"box": target_box
	})
	
	SignalBus.publish("audio.sfx", {
		"sfx_id": "guy_take",
		"position": global_position
	})


func _drop_thing() -> void:
	if held_thing and is_instance_valid(held_thing):
		held_thing.drop_at(global_position)
		
		SignalBus.publish("guy.dropped_thing", {
			"guy": self,
			"thing": held_thing,
			"position": global_position
		})
		
		SignalBus.publish("audio.sfx", {
			"sfx_id": "guy_drop",
			"position": global_position
		})
		
		held_thing = null


func _find_new_target_or_leave() -> void:
	"""Find a new box to target, or leave the board."""
	if _game_board:
		var boxes = _game_board.get_boxes_of_type(preferred_thing_type_id)
		var valid_boxes: Array[Box] = []
		
		for box in boxes:
			if is_instance_valid(box) and box != target_box and box.has_things():
				valid_boxes.append(box)
		
		if not valid_boxes.is_empty():
			target_box = valid_boxes[randi() % valid_boxes.size()]
			_enter_state(State.SEEKING)
			return
	
	# No valid targets - leave
	_enter_state(State.LEAVING)


func _on_any_box_restocked(box: Node2D) -> void:
	if state != State.LONGING:
		return
	if box == null or not is_instance_valid(box):
		return
	if not (box is Box):
		return
	
	var as_box := box as Box
	if as_box.thing_type_id != preferred_thing_type_id:
		return
	if not as_box.has_things():
		return
	
	target_box = as_box
	_enter_state(State.SEEKING)
	
func _scatter_near(source_box: Box, offset_range: float = 100.0) -> Vector2:
	var offset = Vector2(randf_range(-offset_range, offset_range), randf_range(-offset_range, offset_range))
	return _game_board.clamp_to_board(source_box.global_position + offset, GUY_SIZE * 2.5)

func _scatter_across(source_box: Box, jitter: float = 150.0) -> Vector2:
	var board_center = _game_board.get_board_center()
	var opposite = board_center + (board_center - source_box.global_position)
	var jittered = opposite + Vector2(randf_range(-jitter, jitter), randf_range(-jitter, jitter))
	return _game_board.clamp_to_board(jittered, GUY_SIZE * 2.5)

func _scatter_random() -> Vector2:
	return _game_board.get_random_board_position()


# =============================================================================
# TANTRUM
# =============================================================================
func _trigger_tantrum() -> void:
	"""Trigger tantrum explosion and spawn chaos particles."""
	SignalBus.publish("guy.tantrum", {"guy": self})
	
	SignalBus.publish("audio.sfx", {
		"sfx_id": "tantrum",
		"position": global_position
	})
	
	# Screen shake
	SignalBus.publish("ui.shake", {
		"intensity": 0.5,
		"duration": 0.3
	})
	
	# Spawn chaos particles
	var particle_count = guy_type.tantrum_particles if guy_type else 3
	for i in range(particle_count):
		var offset = Vector2(
			randf_range(-30, 30),
			randf_range(-30, 30)
		)
		SignalBus.publish("guy.spawn.particle", {
			"position": global_position + offset,
			"source_guy": self
		})
	
	# Drop any held thing
	if held_thing and is_instance_valid(held_thing):
		_drop_thing()
	
	# Despawn after brief delay for visual effect
	var tween = create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.2)
	tween.tween_callback(func(): _enter_state(State.INACTIVE))


# =============================================================================
# DRAWING
# =============================================================================
func _draw() -> void:
	if guy_type == null:
		return
	
	var draw_color = _base_color
	var draw_size = GUY_SIZE * _bounce_scale
	
	if is_longing:
		var pulse = sin(_pulse_timer * LONGING_PULSE_SPEED) * 0.5 + 0.5
		draw_color = draw_color.lerp(Color.RED, pulse * 0.5)
		draw_size *= 1.0 + pulse * 0.2
	
	if is_claimed:
		draw_color = draw_color.lightened(0.25)
		var glow = _base_color
		glow.a = 0.35
		draw_circle(Vector2.ZERO, draw_size * 0.85, glow)
	
	draw_circle(Vector2.ZERO, draw_size * 0.5, draw_color)
	
	if _current_velocity.length() > 10:
		var dir_indicator = _current_velocity.normalized() * draw_size * 0.3
		draw_circle(dir_indicator, draw_size * 0.15, draw_color.darkened(0.3))
	
	var outline_color = draw_color.darkened(0.4)
	var outline_width := 2.0
	if is_claimed:
		outline_color = _base_color.lightened(0.4)
		outline_width = 3.0
	draw_arc(Vector2.ZERO, draw_size * 0.5, 0, TAU, 24, outline_color, outline_width, true)
	
	if is_longing and state == State.LONGING:
		var exclamation_pos = Vector2(0, -draw_size * 1.0)
		var font = ThemeDB.fallback_font
		draw_string(font, exclamation_pos, "!", HORIZONTAL_ALIGNMENT_CENTER, -1, 22, Color.YELLOW)
		
	if held_thing and is_instance_valid(held_thing):
		var carry_pos = Vector2(0, -draw_size * 0.6)
		draw_circle(carry_pos, 4, Color.WHITE)


# =============================================================================
# PUBLIC API
# =============================================================================
func get_state() -> State:
	return state


func get_patience_ratio() -> float:
	"""Returns 0.0 (just spawned) to 1.0 (about to tantrum)."""
	return clampf(patience_timer / PATIENCE_TANTRUM_THRESHOLD, 0.0, 1.0)


func is_carrying() -> bool:
	return held_thing != null and is_instance_valid(held_thing)
