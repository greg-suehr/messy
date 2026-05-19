extends Node
## CutsceneController - Sequential executor for Cutscene resources.
##
## Autoload. Steps run one at a time; if `wait_for_completion=true` the
## controller awaits the appropriate completion signal (typed SignalBus signal
## for dialogue/actor-move, a timer for WAIT, a frame for fire-and-forget
## signals) before advancing.
##
## Position resolution
##   Messy plays out on a single GameBoard, not a room-based map. ACTOR_MOVE
##   and CAMERA_MOVE accept either:
##     - target_position: Vector2 (world coords), or
##     - board_tile: Vector2i (tile-grid coords, resolved through GameBoard).
##   The reference implementation's room_id/local_tile/EstateMap path is gone.
##
## ACTOR_MOVE
##   Currently a stub. CutsceneController publishes
##   `cutscene.actor.move.requested` onto SignalBus with the resolved payload;
##   no system listens yet. Future work (Guys/Boss-Guy/Things/Boxes wiring)
##   will subscribe and animate the actor, then publish
##   `cutscene.actor.move.completed` to unblock the await. Until that ships,
##   ACTOR_MOVE steps fall through after one frame so cutscenes don't hang.
##
## See `tasks/24-implement-cutscene-engine.md` for the full spec; some of the
## acceptance criteria (NPC spawning, actor lookup) are intentionally deferred.

# =============================================================================
# STATE
# =============================================================================
var active_cutscene: Cutscene = null
var current_step_index: int = 0
var is_playing: bool = false
var step_in_progress: bool = false


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	add_to_group("cutscene")
	process_mode = Node.PROCESS_MODE_ALWAYS


# =============================================================================
# PUBLIC API
# =============================================================================
func play_cutscene(cutscene: Cutscene) -> void:
	if is_playing:
		push_warning("CutsceneController: already playing '%s', ignoring new cutscene '%s'" % [
			active_cutscene.cutscene_id if active_cutscene else "<unknown>",
			cutscene.cutscene_id
		])
		return
	if cutscene == null:
		push_error("CutsceneController: cannot play null cutscene")
		return

	active_cutscene = cutscene
	current_step_index = 0
	is_playing = true

	if cutscene.blocks_player_input:
		SignalBus.publish("player.input.blocked", {"is_blocked": true})
	if cutscene.blocks_simulation:
		SignalBus.publish("simulation.paused", {"is_paused": true})

	SignalBus.publish("cutscene.started", {"cutscene_id": cutscene.cutscene_id})
	_execute_next_step()


func skip_cutscene() -> void:
	if not is_playing:
		return
	var cutscene_id := active_cutscene.cutscene_id if active_cutscene else ""
	_complete_cutscene(true)
	if cutscene_id != "":
		SignalBus.publish("cutscene.skipped", {"cutscene_id": cutscene_id})


# =============================================================================
# STEP DISPATCH
# =============================================================================
func _execute_next_step() -> void:
	if active_cutscene == null:
		return
	if current_step_index >= active_cutscene.steps.size():
		_complete_cutscene(false)
		return

	var step: CutsceneStep = active_cutscene.steps[current_step_index]
	step_in_progress = true

	match step.step_type:
		CutsceneStep.StepType.ACTOR_MOVE:
			await _execute_actor_move(step)
		CutsceneStep.StepType.DIALOGUE:
			await _execute_dialogue(step)
		CutsceneStep.StepType.CAMERA_MOVE:
			await _execute_camera_move(step)
		CutsceneStep.StepType.WAIT:
			await _execute_wait(step)
		CutsceneStep.StepType.SIGNAL_EMIT:
			await _execute_signal_emit(step)
		CutsceneStep.StepType.PARALLEL_GROUP:
			await _execute_parallel_group(step)

	_on_step_completed()


func _on_step_completed() -> void:
	step_in_progress = false
	current_step_index += 1
	_execute_next_step()


func _complete_cutscene(_skipped: bool) -> void:
	if active_cutscene == null:
		return
	var cutscene_id := active_cutscene.cutscene_id
	var blocks_input := active_cutscene.blocks_player_input
	var blocks_sim := active_cutscene.blocks_simulation

	await _restore_camera_to_player()

	if blocks_input:
		SignalBus.publish("player.input.blocked", {"is_blocked": false})
	if blocks_sim:
		SignalBus.publish("simulation.paused", {"is_paused": false})

	is_playing = false
	active_cutscene = null
	SignalBus.publish("cutscene.completed", {"cutscene_id": cutscene_id})


# =============================================================================
# STEP EXECUTORS
# =============================================================================
func _execute_actor_move(step: CutsceneStep) -> void:
	"""Stub. Publishes cutscene.actor.move.requested and unblocks after one
	frame (or awaits cutscene_actor_move_completed if a listener exists)."""
	var payload := _build_actor_move_payload(step)
	SignalBus.publish("cutscene.actor.move.requested", payload)

	if not step.wait_for_completion:
		await get_tree().process_frame
		return

	# Defer to listeners — but don't hang the cutscene if nothing handles it.
	# A short timeout means future actor-move integrations can post the
	# completed event and we'll catch it; otherwise we fall through cleanly.
	var timeout: float = max(step.duration, 0.5)
	var completed_signal: Signal = SignalBus.cutscene_actor_move_completed
	var timer := get_tree().create_timer(timeout)
	await _await_first(completed_signal, timer.timeout)


func _execute_dialogue(step: CutsceneStep) -> void:
	var dialogue_id: String = step.parameters.get("dialogue_id", "")
	var npc_id: String = step.parameters.get("npc_id", "")
	if dialogue_id == "":
		push_warning("CutsceneController: DIALOGUE step missing dialogue_id")
		await get_tree().process_frame
		return

	SignalBus.publish("dialogue.requested", {
		"dialogue_id": dialogue_id,
		"npc_id": npc_id,
		"cutscene_mode": true
	})

	if step.wait_for_completion:
		await SignalBus.dialogue_completed


func _execute_camera_move(step: CutsceneStep) -> void:
	"""Tween the player's Camera2D to a target position + zoom.
	`step.parameters.target_position` or `board_tile` selects the location."""
	var zoom_level: float = step.parameters.get("zoom_level", 0.7)
	var duration: float = step.parameters.get("duration", step.duration)
	var follow_actor_id: String = step.parameters.get("follow_actor_id", "")

	var camera := _get_player_camera()
	if camera == null:
		push_warning("CutsceneController: no player camera, skipping CAMERA_MOVE")
		await get_tree().process_frame
		return

	var target_position: Vector2 = _resolve_step_world_position(step, follow_actor_id)
	var player := get_tree().get_first_node_in_group("player") as Node2D

	if duration > 0.0:
		var start_offset: Vector2 = camera.position
		var start_zoom: float = camera.zoom.x
		var elapsed: float = 0.0
		while elapsed < duration:
			await get_tree().process_frame
			elapsed += get_process_delta_time()
			var t: float = clampf(elapsed / duration, 0.0, 1.0)
			var smooth_t: float = t * t * (3.0 - 2.0 * t)
			if player and camera.get_parent() == player:
				var world_target: Vector2 = (player.global_position + start_offset).lerp(target_position, smooth_t)
				camera.position = world_target - player.global_position
			var new_zoom: float = lerpf(start_zoom, zoom_level, smooth_t)
			camera.zoom = Vector2(new_zoom, new_zoom)
	else:
		if player and camera.get_parent() == player:
			camera.position = target_position - player.global_position
		camera.zoom = Vector2(zoom_level, zoom_level)

	if step.wait_for_completion:
		await get_tree().process_frame


func _execute_wait(step: CutsceneStep) -> void:
	var wait_time: float = step.parameters.get("wait_time", step.duration)
	if wait_time > 0.0:
		await get_tree().create_timer(wait_time).timeout
	else:
		await get_tree().process_frame


func _execute_signal_emit(step: CutsceneStep) -> void:
	var signal_name: String = step.parameters.get("signal_name", "")
	var payload: Dictionary = step.parameters.get("payload", {})
	if signal_name == "":
		push_warning("CutsceneController: SIGNAL_EMIT missing signal_name")
		await get_tree().process_frame
		return
	SignalBus.publish(signal_name, payload)
	if step.wait_for_completion:
		await get_tree().process_frame


func _execute_parallel_group(step: CutsceneStep) -> void:
	"""Run nested steps concurrently. Each child step is spawned as a coroutine
	by calling the matching executor in a separate await chain; we collect the
	caller signals and wait on all of them if `wait_for_completion`."""
	var nested: Array = step.parameters.get("steps", [])
	if nested.is_empty():
		await get_tree().process_frame
		return

	var pending: Array[Signal] = []
	for raw_step in nested:
		if raw_step is CutsceneStep:
			var done_signal: Signal = _spawn_parallel_step(raw_step)
			pending.append(done_signal)

	if step.wait_for_completion:
		for sig in pending:
			await sig


# =============================================================================
# PARALLEL HELPERS
# =============================================================================
signal _parallel_step_done(token: int)
var _parallel_token_counter: int = 0

func _spawn_parallel_step(child_step: CutsceneStep) -> Signal:
	"""Kick off a single step on its own coroutine and return a signal that
	fires when it finishes. Used by PARALLEL_GROUP."""
	_parallel_token_counter += 1
	var token: int = _parallel_token_counter
	_run_parallel_step_coro(child_step, token)
	return _signal_for_token(token)


func _signal_for_token(_token: int) -> Signal:
	# The Signal returned is the shared `_parallel_step_done`, but awaiting it
	# yields the *next* emission — callers must filter by token themselves if
	# they care about ordering. For our use (await each in order, after all
	# were spawned), the per-token emission order is the same as spawn order
	# because all coroutines share this single signal.
	return _parallel_step_done


func _run_parallel_step_coro(child_step: CutsceneStep, token: int) -> void:
	match child_step.step_type:
		CutsceneStep.StepType.ACTOR_MOVE:
			await _execute_actor_move(child_step)
		CutsceneStep.StepType.DIALOGUE:
			await _execute_dialogue(child_step)
		CutsceneStep.StepType.CAMERA_MOVE:
			await _execute_camera_move(child_step)
		CutsceneStep.StepType.WAIT:
			await _execute_wait(child_step)
		CutsceneStep.StepType.SIGNAL_EMIT:
			await _execute_signal_emit(child_step)
		CutsceneStep.StepType.PARALLEL_GROUP:
			await _execute_parallel_group(child_step)
	_parallel_step_done.emit(token)


# =============================================================================
# CAMERA / POSITION HELPERS
# =============================================================================
func _get_player_camera() -> Camera2D:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return null
	return player.get_node_or_null("Camera2D") as Camera2D


func _resolve_step_world_position(step: CutsceneStep, follow_actor_id: String = "") -> Vector2:
	if follow_actor_id != "":
		var actor := _find_actor(follow_actor_id)
		if actor != null:
			return actor.global_position
	if step.parameters.has("board_tile"):
		return _board_tile_to_world(step.parameters["board_tile"] as Vector2i)
	return step.parameters.get("target_position", Vector2.ZERO)


func _board_tile_to_world(tile: Vector2i) -> Vector2:
	"""Resolve a board-tile coordinate to a world position using GameBoard.
	Board origin is centered on (0,0); tile (0,0) is the top-left cell."""
	var board := _find_game_board()
	var tile_size: int = GameBoard.TILE_SIZE if board else 32
	var pixel := Vector2(tile.x * tile_size, tile.y * tile_size)
	if board:
		# board_rect.position is the top-left of the board in world space.
		return board.board_rect.position + pixel + Vector2(tile_size, tile_size) * 0.5
	# No board yet — return raw pixel coords centered on origin.
	return pixel + Vector2(tile_size, tile_size) * 0.5


func _find_game_board() -> GameBoard:
	"""GameBoard is created by Scenes/Main.gd and lives as a child of Main.
	Walk the active scene looking for it. Cheap because Messy has one board."""
	var root := get_tree().current_scene
	if root == null:
		return null
	return _find_game_board_under(root)


func _find_game_board_under(node: Node) -> GameBoard:
	if node is GameBoard:
		return node
	for child in node.get_children():
		var found := _find_game_board_under(child)
		if found:
			return found
	return null


func _find_actor(actor_id: String) -> Node2D:
	"""Stub. Future work: look up Guys/Boxes/Things by an authored actor_id
	(possibly via a registry on GameState or a `cutscene_actor` group)."""
	# Players are *never* moved via cutscene per the brief, but they're easy to
	# find so we support them as a sanity case.
	if actor_id == "player":
		return get_tree().get_first_node_in_group("player") as Node2D
	return null


func _build_actor_move_payload(step: CutsceneStep) -> Dictionary:
	var payload: Dictionary = {
		"actor_id": step.parameters.get("actor_id", ""),
		"speed_multiplier": step.parameters.get("speed_multiplier", 1.0)
	}
	if step.parameters.has("board_tile"):
		payload["board_tile"] = step.parameters["board_tile"]
		payload["target_position"] = _board_tile_to_world(step.parameters["board_tile"] as Vector2i)
	else:
		payload["target_position"] = step.parameters.get("target_position", Vector2.ZERO)
	return payload


func _restore_camera_to_player() -> void:
	var camera := _get_player_camera()
	if camera == null:
		return

	var transition_duration: float = 0.5
	var default_zoom: float = 1.5  # Matches Scenes/Main.gd camera setup.

	if camera.position != Vector2.ZERO or camera.zoom.x != default_zoom:
		var start_offset := camera.position
		var start_zoom := camera.zoom.x
		var elapsed: float = 0.0
		while elapsed < transition_duration:
			await get_tree().process_frame
			elapsed += get_process_delta_time()
			var t: float = clampf(elapsed / transition_duration, 0.0, 1.0)
			var smooth_t: float = t * t * (3.0 - 2.0 * t)
			camera.position = start_offset.lerp(Vector2.ZERO, smooth_t)
			camera.zoom = Vector2.ONE * lerpf(start_zoom, default_zoom, smooth_t)

	camera.position = Vector2.ZERO
	camera.zoom = Vector2(default_zoom, default_zoom)


# =============================================================================
# UTILITY
# =============================================================================
var _await_first_fired: bool = false

func _await_first(a: Signal, b: Signal) -> void:
	"""Await whichever of two signals fires first. Used so an unhandled
	ACTOR_MOVE step still unblocks the cutscene via a timer fallback.
	Both inbound signals are routed through tiny shims with matching arity."""
	_await_first_fired = false
	# Shims need to accept the inbound signal's exact arity. For our use:
	#   - SignalBus.cutscene_actor_move_completed(actor_id: String)
	#   - SceneTreeTimer.timeout()  (zero args)
	# We assume the caller passes those two — if you add a new signal, add a
	# matching shim.
	a.connect(_await_first_shim_one, CONNECT_ONE_SHOT)
	b.connect(_await_first_shim_zero, CONNECT_ONE_SHOT)
	while not _await_first_fired:
		await get_tree().process_frame
	if a.is_connected(_await_first_shim_one):
		a.disconnect(_await_first_shim_one)
	if b.is_connected(_await_first_shim_zero):
		b.disconnect(_await_first_shim_zero)


func _await_first_shim_one(_arg) -> void:
	_await_first_fired = true


func _await_first_shim_zero() -> void:
	_await_first_fired = true
