extends Node
## DialogueManager - Coordinates dialogue state and UI.
##
## Autoload. Listens to `dialogue.requested` on SignalBus and drives the
## DialogueUI through typed signals (`dialogue_started`, `dialogue_line_changed`,
## `dialogue_choice_presented`, `dialogue_ended`).
##
## Pausing strategy:
##   - `get_tree().paused = true` while dialogue is active. This is the simple,
##     correct option for Messy right now; DialogueManager and DialogueUI both
##     use `process_mode = PROCESS_MODE_ALWAYS` so they keep ticking. Once we
##     want background SFX or beat-driven UI flourishes during dialogue, swap
##     this for the SignalBus `simulation.paused` signal.
##   - PlayerController's physics is also disabled defensively in case some
##     gameplay system flips its own process_mode to ALWAYS.
##
## Authoring:
##   var greeting := DialogueDefinition.new()
##   greeting.dialogue_id = "intro_greeting"
##   greeting.add_line("start", "Narrator", "Welcome to Messy.")
##   greeting.set_line_next("start", "end")
##   DialogueManager.start_dialogue(greeting, "Narrator")

# =============================================================================
# SIGNALS
# =============================================================================
# These are local to DialogueManager so DialogueUI can connect directly without
# routing through SignalBus. Lifecycle events (started/completed) are *also*
# published onto SignalBus for cutscene awaiting and analytics.
signal dialogue_started(dialogue_data: DialogueDefinition, npc_id: String)
signal dialogue_line_changed(line: Dictionary)
signal dialogue_choice_presented(choices: Array)
signal dialogue_ended()

# =============================================================================
# CONSTANTS
# =============================================================================
const DEBOUNCE_MS := 150  # Min gap between dialogue starts to dodge double-fire.

# =============================================================================
# STATE
# =============================================================================
var current_dialogue: DialogueDefinition = null
var current_line: Dictionary = {}
var is_dialogue_active: bool = false
var was_paused_before_dialogue: bool = false
var current_npc_id: String = ""

var _last_dialogue_end_time: int = 0

# Runtime dialogue registry — used when dialogues are authored in code rather
# than as .tres files. NarrativeLibrary populates this at boot via
# DialogueManager.register_dialogue(). The lookup in _on_dialogue_requested
# checks this registry first, then falls back to res://Resources/Dialogue/.
var _registry: Dictionary = {}


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SignalBus.subscribe("dialogue.requested", _on_dialogue_requested, self)
	SignalBus.subscribe("dialogue.advance", _on_advance_requested, self)


# =============================================================================
# PUBLIC API
# =============================================================================
func start_dialogue(dialogue_data: DialogueDefinition, npc_id: String = "") -> void:
	if is_dialogue_active:
		push_warning("DialogueManager: dialogue already active, ignoring start")
		return

	if dialogue_data == null:
		push_error("DialogueManager: cannot start dialogue, dialogue_data is null")
		return

	if Time.get_ticks_msec() - _last_dialogue_end_time < DEBOUNCE_MS:
		return

	current_dialogue = dialogue_data
	current_npc_id = npc_id
	is_dialogue_active = true

	# Pause game and player movement.
	was_paused_before_dialogue = get_tree().paused
	get_tree().paused = true
	_set_player_input_enabled(false)

	var start_line: Dictionary = dialogue_data.get_start_line()
	if start_line.is_empty():
		push_error("DialogueManager: no 'start' line in dialogue '%s'" % dialogue_data.dialogue_id)
		end_dialogue()
		return

	dialogue_started.emit(dialogue_data, npc_id)
	SignalBus.publish("dialogue.started", {
		"dialogue_id": dialogue_data.dialogue_id,
		"npc_id": npc_id
	})
	_show_line(start_line)


func advance_dialogue() -> void:
	"""Move to the next line. No-op if a choice is currently presented."""
	if current_line.is_empty():
		return
	if current_line.get("choices", []).size() > 0:
		return  # Player must pick a choice first.

	var next_id: String = current_line.get("next_id", "")
	if next_id == "" or next_id == "end":
		end_dialogue()
		return

	var next_line: Dictionary = current_dialogue.get_line(next_id)
	if next_line.is_empty():
		push_error("DialogueManager: next line '%s' not found" % next_id)
		end_dialogue()
		return
	_show_line(next_line)


func select_choice(choice_index: int) -> void:
	if current_line.is_empty():
		return
	var choices: Array = current_line.get("choices", [])
	if choice_index < 0 or choice_index >= choices.size():
		return

	var choice: Dictionary = choices[choice_index]
	_process_triggers(choice.get("triggers", []))

	var next_id: String = choice.get("next_id", "")
	if next_id == "" or next_id == "end":
		end_dialogue()
		return

	var next_line: Dictionary = current_dialogue.get_line(next_id)
	if next_line.is_empty():
		push_error("DialogueManager: next line '%s' not found" % next_id)
		end_dialogue()
		return
	_show_line(next_line)


func end_dialogue() -> void:
	if not is_dialogue_active:
		return

	# Fire any triggers on the last shown line before we tear down.
	if not current_line.is_empty():
		_process_triggers(current_line.get("triggers", []))

	is_dialogue_active = false
	_last_dialogue_end_time = Time.get_ticks_msec()

	var ended_npc_id := current_npc_id
	var ended_dialogue_id := current_dialogue.dialogue_id if current_dialogue else ""

	current_dialogue = null
	current_line = {}
	current_npc_id = ""

	dialogue_ended.emit()

	# Restore pause/player state.
	get_tree().paused = was_paused_before_dialogue
	_set_player_input_enabled(true)

	SignalBus.publish("dialogue.completed", {
		"dialogue_id": ended_dialogue_id,
		"npc_id": ended_npc_id
	})


# =============================================================================
# INTERNAL
# =============================================================================
func _show_line(line: Dictionary) -> void:
	current_line = line
	_process_triggers(line.get("triggers", []))

	dialogue_line_changed.emit(line)

	var choices: Array = line.get("choices", [])
	if choices.size() > 0:
		var available_choices: Array = []
		for choice in choices:
			# All choices are available for now; requirement filtering is OOS.
			available_choices.append(choice)
		dialogue_choice_presented.emit(available_choices)


func _process_triggers(triggers: Array) -> void:
	"""Fan triggers out onto SignalBus so any interested system can react.

	Trigger format is a colon-delimited string, e.g. "quest_start:foo" or
	"relationship:narrator:+1". This keeps DialogueManager dumb about game
	systems — the payload is the raw trigger plus split components."""
	for trigger in triggers:
		var parts: PackedStringArray = (trigger as String).split(":")
		if parts.is_empty():
			continue
		var trigger_type: String = parts[0]
		SignalBus.publish("dialogue.trigger", {
			"type": trigger_type,
			"parts": parts,
			"raw": trigger
		})


func _set_player_input_enabled(enabled: bool) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player:
		player.set_physics_process(enabled)


# =============================================================================
# INPUT
# =============================================================================
func _unhandled_input(event: InputEvent) -> void:
	if not is_dialogue_active:
		return
	# Use action_primary (E/Space) to advance — matches the rest of Messy's
	# input vocabulary. Fall back to ui_accept for keyboard menus.
	if event.is_action_pressed("action_primary") or event.is_action_pressed("ui_accept"):
		if not current_line.is_empty() and current_line.get("choices", []).size() == 0:
			advance_dialogue()
			get_viewport().set_input_as_handled()


# =============================================================================
# SIGNAL BUS HANDLERS
# =============================================================================
func _on_dialogue_requested(payload: Dictionary) -> void:
	var dialogue_id: String = payload.get("dialogue_id", "")
	var npc_id: String = payload.get("npc_id", "")
	if dialogue_id == "":
		push_warning("DialogueManager: dialogue.requested without dialogue_id")
		return

	# 1) Check the runtime registry (code-authored dialogues registered via
	#    register_dialogue() — see NarrativeLibrary).
	if _registry.has(dialogue_id):
		start_dialogue(_registry[dialogue_id], npc_id)
		return

	# 2) Fall back to a .tres resource under res://Resources/Dialogue/.
	var dialogue_path := "res://Resources/Dialogue/%s.tres" % dialogue_id
	if ResourceLoader.exists(dialogue_path):
		var dialogue_data := load(dialogue_path) as DialogueDefinition
		start_dialogue(dialogue_data, npc_id)
		return

	push_warning("DialogueManager: dialogue '%s' not found (registry or %s)" % [dialogue_id, dialogue_path])


func register_dialogue(definition: DialogueDefinition) -> void:
	"""Register a code-authored DialogueDefinition for ID-based lookup.
	Call from your narrative library's _ready() or before requesting playback."""
	if definition == null or definition.dialogue_id == "":
		push_error("DialogueManager: cannot register dialogue with empty id")
		return
	_registry[definition.dialogue_id] = definition


func has_dialogue(dialogue_id: String) -> bool:
	if _registry.has(dialogue_id):
		return true
	return ResourceLoader.exists("res://Resources/Dialogue/%s.tres" % dialogue_id)


func _on_advance_requested(_payload: Dictionary) -> void:
	advance_dialogue()


# =============================================================================
# DEBUG
# =============================================================================
func get_dialogue_state() -> Dictionary:
	return {
		"is_active": is_dialogue_active,
		"dialogue_id": current_dialogue.dialogue_id if current_dialogue else "",
		"current_line": current_line,
		"npc_id": current_npc_id
	}
