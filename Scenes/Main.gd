extends Node2D
class_name Main
## Main - Root scene controller for Messy
##
## Initializes all systems, manages scene structure, and handles
## high-level game flow. This is the entry point for the game.

# =============================================================================
# SCENE REFERENCES
# =============================================================================
var game_board: GameBoard
var round_manager: RoundManager
var chaos_system: ChaosParticleSystem
var box_orbit_controller: BoxOrbitController

# Spawners
var box_spawner: BoxSpawner
var guy_spawner: GuySpawner
var thing_spawner: ThingSpawner

# Controller
var player_controller: PlayerController

# UI layers
var game_hud: GameHUD
var stack_ui: StackUI  # The pancake-stack display, owned by Main.tscn (HUD/StackUI)
var post_round_panel: PostRoundPanel
var parameterization_panel: ParameterizationPanel
var screen_effects: ScreenEffects
var debug_overlay: GameDebugOverlay


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	print("game ready")
	_create_systems()
	print("created systems")
	_wire_dependencies()
	_connect_signals()
	
	# Start the game after a brief delay for setup
	await get_tree().create_timer(0.5).timeout
	print("starting game")
	_start_game()


func _create_systems() -> void:
	"""Instantiate all game systems."""
	
	# Create game board (visual play area)
	game_board = GameBoard.new()
	game_board.name = "GameBoard"
	add_child(game_board)
	
	# Create chaos particle system
	chaos_system = ChaosParticleSystem.new()
	chaos_system.name = "ChaosParticleSystem"
	add_child(chaos_system)
	
	# Create spawners
	box_spawner = BoxSpawner.new()
	box_spawner.name = "BoxSpawner"
	add_child(box_spawner)
	
	guy_spawner = GuySpawner.new()
	guy_spawner.name = "GuySpawner"
	add_child(guy_spawner)
	
	thing_spawner = ThingSpawner.new()
	thing_spawner.name = "ThingSpawner"
	add_child(thing_spawner)
	
	# Create player controller
	player_controller = PlayerController.new()
	player_controller.name = "Player"
	add_child(player_controller)
	
	# Create camera for player
	var camera = Camera2D.new()
	camera.name = "Camera2D"
	camera.enabled = true
	camera.zoom = Vector2(1.5, 1.5)
	player_controller.add_child(camera)
	
	# Create round manager
	round_manager = RoundManager.new()
	round_manager.name = "RoundManager"
	add_child(round_manager)

	# Create box orbit controller (task 38). Owns the tempo-synced inscribed
	# circle that all Boxes ride during ACTIVE phase.
	box_orbit_controller = BoxOrbitController.new()
	box_orbit_controller.name = "BoxOrbitController"
	add_child(box_orbit_controller)
	
	# Create UI layers
	game_hud = GameHUD.new()
	game_hud.name = "GameHUD"
	game_hud.layer = 10
	add_child(game_hud)

	# StackUI is authored in Main.tscn (HUD/StackUI Node2D with the
	# StackUI.gd script attached). It self-registers via SignalBus in
	# its own _ready(); Main only holds the reference for dependency
	# wiring below. See tasks/22-hud-authoring-convention.md.
	stack_ui = get_node_or_null("HUD/StackUI") as StackUI
	if stack_ui == null:
		push_error("Main: HUD/StackUI not found or wrong type. Check Main.tscn.")

	post_round_panel = PostRoundPanel.new()
	post_round_panel.name = "PostRoundPanel"
	post_round_panel.layer = 20
	add_child(post_round_panel)
	
	parameterization_panel = ParameterizationPanel.new()
	parameterization_panel.name = "ParameterizationPanel"
	parameterization_panel.layer = 20
	add_child(parameterization_panel)
	
	screen_effects = ScreenEffects.new()
	screen_effects.name = "ScreenEffects"
	screen_effects.layer = 30
	add_child(screen_effects)

	# Debug overlay (only useful in debug builds, but safe to instantiate always)
	debug_overlay = GameDebugOverlay.new()
	debug_overlay.name = "GameDebugOverlay"
	add_child(debug_overlay)


func _wire_dependencies() -> void:
	"""Connect systems to each other."""
	
	# Set up round manager with all dependencies
	round_manager.set_dependencies(
		game_board,
		player_controller,
		box_spawner,
		guy_spawner,
		chaos_system
	)
	
	# v4: ThingSpawner needs board + both other spawners. It also needs the
	# same Thing scene that BoxSpawner uses; pull from there to keep one
	# source of truth instead of duplicating an export.
	if thing_spawner:
		thing_spawner.set_dependencies(game_board, box_spawner, guy_spawner)
		if box_spawner and box_spawner.thing_scene:
			thing_spawner.thing_scene = box_spawner.thing_scene
	
	# Connect player to game board
	if player_controller and game_board:
		player_controller.set_game_board(game_board)

	# Wire orbit controller to the board (task 38) and let the player
	# controller know about it so corner-gated deposits (task 39) can read
	# polygon vertex positions and the snap radius. Then attach the corner
	# markers UI as a child of GameBoard so the markers draw in board-local
	# space; the markers only ever query the controller's public API.
	if box_orbit_controller and game_board:
		box_orbit_controller.set_game_board(game_board)
		var corner_markers := CornerMarkersUI.new()
		corner_markers.name = "CornerMarkers"
		corner_markers.setup(box_orbit_controller)
		game_board.add_child(corner_markers)
	if player_controller and box_orbit_controller:
		player_controller.set_box_orbit_controller(box_orbit_controller)

	# Connect player to stack UI
	if player_controller and stack_ui:
		player_controller.set_stack_ui(stack_ui)
	
	# Connect screen effects to camera
	var camera = player_controller.get_node_or_null("Camera2D")
	if camera:
		screen_effects.set_camera(camera)


func _connect_signals() -> void:
	"""Connect to high-level game signals."""
	SignalBus.game_over.connect(_on_game_over)
	SignalBus.endless_mode_unlocked.connect(_on_endless_unlocked)


# =============================================================================
# GAME FLOW
# =============================================================================
func _start_game() -> void:
	"""Begin a new game."""
	print("Starting Messy!")
	round_manager.start_game()


func _on_game_over(final_score: int, rounds_completed: int) -> void:
	"""Handle game completion."""
	print("Game Over! Final Score: %d, Rounds: %d" % [final_score, rounds_completed])
	# TODO: Show game over screen


func _on_endless_unlocked() -> void:
	"""Handle endless mode unlock."""
	print("Endless Mode Unlocked!")
	# TODO: Enable endless mode in menu


# =============================================================================
# DEBUG
# =============================================================================
func _input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_F1:
				# Debug: Print game state
				_print_debug_state()
			KEY_F2:
				# Debug: Skip to next round
				if GameState.phase == GameState.GamePhase.ACTIVE:
					round_manager._end_round("victory")
			KEY_F3:
				# Debug: Spawn a guy immediately
				if guy_spawner:
					guy_spawner._try_spawn_guy()
			KEY_F4:
				# Debug: Trigger a tantrum
				_debug_trigger_tantrum()
			KEY_F5:
				# Debug: Add stars
				GameState.stars_available += 3
				GameState.stars_earned += 3
			KEY_F6:
				# Debug: Print stack info
				_print_stack_debug()
			KEY_F7:
				# Debug: Replay the last narrator boundary beat (task 36).
				if NarratorDirector:
					NarratorDirector.replay_last_beat()


func _print_debug_state() -> void:
	print("=== MESSY DEBUG STATE ===")
	print("Phase: %s" % GameState.GamePhase.keys()[GameState.phase])
	print("Round: %d" % GameState.current_round)
	print("Score: %d (Total: %d)" % [GameState.round_score, GameState.total_score])
	print("Stars: %d available / %d earned" % [GameState.stars_available, GameState.stars_earned])
	print("Chaos Particles: %d (%.1f%% messy)" % [
		GameState.current_chaos_particles,
		GameState.get_messiness_ratio() * 100
	])
	print("Multiplier: x%.1f" % GameState.current_multiplier)
	print("Active Guys: %d" % guy_spawner.get_active_guy_count())
	print("Boxes: %d" % box_spawner.get_box_count())
	print("========================")


func _print_stack_debug() -> void:
	print("=== STACK DEBUG ===")
	print("Stack size: %d / %d" % [player_controller.get_stack_size(), PlayerController.MAX_STACK_SIZE])
	print("Near box: %s" % player_controller.is_near_box())
	var nearest = player_controller.get_nearest_box()
	if nearest:
		print("Nearest box type: %s" % nearest.thing_type_id)
	print("Stack contents:")
	for i in range(player_controller.thing_stack.size()):
		var thing = player_controller.thing_stack[i]
		if is_instance_valid(thing):
			print("  [%d] %s" % [i, thing.thing_type_id])
	print("===================")


func _debug_trigger_tantrum() -> void:
	"""Force a guy to have a tantrum for testing."""
	if guy_spawner and not guy_spawner.active_guys.is_empty():
		var guy = guy_spawner.active_guys[0]
		if is_instance_valid(guy):
			guy._enter_state(Guy.State.TANTRUM)
