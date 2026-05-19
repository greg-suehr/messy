extends Node
## NarrativeLibrary — Dialogue resource registry and cutscene factories.
##
## Autoload. On `_ready()` it scans res://Resources/Dialogue/ and registers
## every DialogueDefinition .tres with DialogueManager for ID-based lookup.
## Cutscene factory methods remain here as code, one authored sequence each.
##
## Adding a new dialogue:
##   1. Create res://Resources/Dialogue/<your_id>.tres, type DialogueDefinition.
##   2. Set dialogue_id = "<your_id>" in the resource inspector.
##   3. That's it — NarrativeLibrary picks it up automatically at boot.
##
## Adding a new cutscene:
##   1. Add a `static func build_<name>_cutscene() -> Cutscene` below.
##   2. Reference the matching dialogue_id in the DIALOGUE step parameters.

const DIALOGUE_DIR := "res://Resources/Dialogue/"
const NARRATOR := "Narrator"


func _ready() -> void:
	_register_all_dialogues()


# =============================================================================
# REGISTRY
# =============================================================================
func _register_all_dialogues() -> void:
	var dir := DirAccess.open(DIALOGUE_DIR)
	if dir == null:
		push_warning("NarrativeLibrary: dialogue directory not found — %s" % DIALOGUE_DIR)
		return

	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var path := DIALOGUE_DIR + file_name
			var resource: Resource = load(path)
			if resource is DialogueDefinition:
				resource.validate()
				DialogueManager.register_dialogue(resource)
			else:
				push_warning("NarrativeLibrary: '%s' is not a DialogueDefinition, skipping" % path)
		file_name = dir.get_next()
	dir.list_dir_end()


# =============================================================================
# CUTSCENES
# =============================================================================
static func build_intro_cutscene() -> Cutscene:
	"""Blocks simulation so RoundManager doesn't start ticking until the player
	closes the dialogue. Dialogue content lives in Resources/Dialogue/new_game.tres."""
	var cs := Cutscene.new()
	cs.cutscene_id = "game_intro"
	cs.blocks_player_input = true
	cs.blocks_simulation = true

	var wait_step := CutsceneStep.new()
	wait_step.step_type = CutsceneStep.StepType.WAIT
	wait_step.parameters = {"wait_time": 0.6}
	wait_step.wait_for_completion = true
	cs.steps.append(wait_step)

	var dialogue_step := CutsceneStep.new()
	dialogue_step.step_type = CutsceneStep.StepType.DIALOGUE
	dialogue_step.parameters = {
		"dialogue_id": "new_game",
		"npc_id": NARRATOR,
	}
	dialogue_step.wait_for_completion = true
	cs.steps.append(dialogue_step)

	return cs
