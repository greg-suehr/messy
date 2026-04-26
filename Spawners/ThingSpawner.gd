extends Node
class_name ThingSpawner
## ThingSpawner - Maintains a dynamic Available-Things-vs-Guys ratio.
## It does not handle initial stocking, which BoxSpawner manages.

# =============================================================================
# CONFIGURATION
# =============================================================================
@export var thing_scene: PackedScene

# Polling
const TOP_UP_INTERVAL := 1.0

# Ratio bounds
const TARGET_RATIO_FLOOR := 1.5
const TARGET_RATIO_CEIL := 3.0
const TOP_UP_TARGET_RATIO := 2.0
const MAX_TOP_UP_PER_TICK := 3

const EARLY_ROUND_MIN_THINGS_PER_BOX := 2

# =============================================================================
# STATE
# =============================================================================
var _game_board: GameBoard = null
var _box_spawner: BoxSpawner = null
var _guy_spawner: GuySpawner = null
var _is_active: bool = false
var _poll_timer: float = 0.0


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	_connect_signals()


func _connect_signals() -> void:
	SignalBus.round_active_started.connect(_on_round_active_started)
	SignalBus.round_ended.connect(_on_round_ended)


func set_dependencies(board: GameBoard, box_spawner: BoxSpawner, guy_spawner: GuySpawner) -> void:
	_game_board = board
	_box_spawner = box_spawner
	_guy_spawner = guy_spawner


# =============================================================================
# POLLING
# =============================================================================
func _process(delta: float) -> void:
	if not _is_active:
		return
	if GameState.is_paused:
		return
	if GameState.phase != GameState.GamePhase.ACTIVE:
		return
	
	_poll_timer += delta
	if _poll_timer < TOP_UP_INTERVAL:
		return
	_poll_timer = 0.0
	
	_evaluate_and_top_up()


func _evaluate_and_top_up() -> void:
	"""
	Counts Things and Guys, decides whether the ratio has fallen too low,
	and spawns the smallest number of Things needed to bring it back up.
	"""
	if _game_board == null or _box_spawner == null or _guy_spawner == null:
		return
	
	var thing_count = _count_things_in_circulation()
	var guy_count = _guy_spawner.get_active_guy_count()
	
	if guy_count <= 0:
		_ensure_minimum_per_box()
		return
	
	var current_ratio = float(thing_count) / float(guy_count)
	
	if current_ratio >= TARGET_RATIO_CEIL:
		return

	# TODO: determine if this makes things too easy
	#if current_ratio >= TARGET_RATIO_FLOOR:
	#	return
	
	var target_count = int(ceil(float(guy_count) * TOP_UP_TARGET_RATIO))
	var deficit = target_count - thing_count
	deficit = mini(deficit, MAX_TOP_UP_PER_TICK)
	
	if deficit <= 0:
		return
	
	for i in range(deficit):
		_spawn_one_thing()


func _ensure_minimum_per_box() -> void:
	for box in _box_spawner.spawned_boxes:
		if not is_instance_valid(box):
			continue
		var have = box.get_thing_count()
		var need = EARLY_ROUND_MIN_THINGS_PER_BOX - have
		for i in range(need):
			_spawn_thing_into_box(box)


# =============================================================================
# COUNTING
# =============================================================================
func _count_things_in_circulation() -> int:
	"""Count Things that are 'available' to the system.
	Things in Boxes, Things scattered on the board, Things held by Guys.
	"""
	if _game_board == null:
		return 0
	
	var n := 0
	for thing in _game_board.active_things:
		if not is_instance_valid(thing):
			continue
		if thing.is_held_by_player:
			continue
		n += 1
	return n


# =============================================================================
# SPAWNING
# =============================================================================
func _spawn_one_thing() -> void:
	"""Pick a Box (matching some currently-unlocked thing type) and add one
	Thing of that type. Prefer the least-stocked Box so we balance, not pile."""
	var box = _choose_target_box()
	if box != null:
		_spawn_thing_into_box(box)
	else:
		_spawn_thing_scattered()


func _choose_target_box() -> Box:
	"""Pick the box with the fewest things, breaking ties randomly."""
	if _box_spawner.spawned_boxes.is_empty():
		return null
	
	var lowest_count := INF
	var candidates: Array[Box] = []
	for box in _box_spawner.spawned_boxes:
		if not is_instance_valid(box):
			continue
		var c = box.get_thing_count()
		if c < lowest_count:
			lowest_count = c
			candidates.clear()
			candidates.append(box)
		elif c == lowest_count:
			candidates.append(box)
	
	if candidates.is_empty():
		return null
	return candidates[randi() % candidates.size()]


func _spawn_thing_into_box(box: Box) -> void:
	if box == null or not is_instance_valid(box):
		return
	if thing_scene == null:
		push_warning("ThingSpawner: thing_scene not set; cannot spawn")
		return
	
	var thing := thing_scene.instantiate() as Thing
	thing.thing_type_id = box.thing_type_id
	
	if _game_board:
		_game_board.add_child(thing)
	else:
		get_parent().add_child(thing)
	
	box.add_thing(thing)
	
	SignalBus.publish("thing.spawned", {
		"thing": thing,
		"thing_type_id": thing.thing_type_id
	})


func _spawn_thing_scattered() -> void:
	"""Safety: spawn at a random board position with a random unlocked type"""
	if thing_scene == null or _game_board == null:
		return
	
	var types = ThingTypes.get_types_for_round(GameState.current_round, GameState.param_thing_types)
	if types.is_empty():
		return
	var t = types[randi() % types.size()]
	
	var thing := thing_scene.instantiate() as Thing
	thing.thing_type_id = t.id
	thing.global_position = _game_board.get_random_board_position()
	_game_board.add_child(thing)
	
	SignalBus.publish("thing.spawned", {
		"thing": thing,
		"thing_type_id": thing.thing_type_id
	})


# =============================================================================
# LIFECYCLE
# =============================================================================
func _on_round_active_started(_round_number: int) -> void:
	_is_active = true
	_poll_timer = 0.0


func _on_round_ended(_round_number: int, _result: String) -> void:
	_is_active = false
