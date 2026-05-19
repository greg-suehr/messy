extends Resource
class_name DialogueDefinition
## Each dialogue is a graph of lines keyed by string IDs. `start` is the
## entry point; lines link by `next_id` or by `choices[*].next_id`. The
## terminal sentinel is `"end"` (or an empty next_id).
##
##   lines: Dictionary[String, Dictionary]
##     speaker_name: String
##     text: String
##     portrait_path: String
##     next_id: String              # "" or "end"
##     choices: Array[Dictionary]   # { text, next_id, triggers, requirements }
##     triggers: Array[String]      # fired when the line is shown
##
## Triggers are passthrough strings (e.g. "quest_start:foo", which DialogueManager
## publishes them onto SignalBus and other systems decide what to do.

@export var dialogue_id: String = ""
@export var lines: Dictionary = {}  # String -> Dictionary

class DialogueLine:
	var speaker_name: String = ""
	var portrait_path: String = ""
	var text: String = ""
	var choices: Array = []
	var next_id: String = ""
	var triggers: Array[String] = []

	func _init(p_speaker: String = "", p_text: String = "", p_portrait: String = "") -> void:
		speaker_name = p_speaker
		text = p_text
		portrait_path = p_portrait

	func to_dict() -> Dictionary:
		var choice_dicts: Array = []
		for choice in choices:
			if choice is DialogueChoice:
				choice_dicts.append(choice.to_dict())
			else:
				choice_dicts.append(choice)
		return {
			"speaker_name": speaker_name,
			"portrait_path": portrait_path,
			"text": text,
			"choices": choice_dicts,
			"next_id": next_id,
			"triggers": triggers
		}


class DialogueChoice:
	var text: String = ""
	var next_id: String = ""
	var requirements: Dictionary = {}
	var triggers: Array[String] = []

	func _init(p_text: String = "", p_next: String = "") -> void:
		text = p_text
		next_id = p_next

	func is_available() -> bool:
		# TODO: implement more choice gating in Dialogue system
		return true

	func to_dict() -> Dictionary:
		return {
			"text": text,
			"next_id": next_id,
			"requirements": requirements,
			"triggers": triggers
		}


# =============================================================================
# LINE ACCESS
# =============================================================================
func get_line(line_id: String) -> Dictionary:
	return lines.get(line_id, {})


func get_start_line() -> Dictionary:
	return get_line("start")


# =============================================================================
# AUTHORING HELPERS
# =============================================================================
func add_line(line_id: String, speaker: String, text: String, portrait: String = "") -> Dictionary:
	var line_dict: Dictionary = {
		"speaker_name": speaker,
		"text": text,
		"portrait_path": portrait,
		"next_id": "",
		"choices": [],
		"triggers": []
	}
	lines[line_id] = line_dict
	return line_dict


func set_line_next(line_id: String, next_line_id: String) -> void:
	"""Set the next_id for a line. Convenience over poking the dict directly."""
	var line: Dictionary = get_line(line_id)
	if line.is_empty():
		push_error("DialogueDefinition: Cannot set next on missing line '%s'" % line_id)
		return
	line["next_id"] = next_line_id


func add_choice_to_line(line_id: String, choice_text: String, next_line_id: String, requirements: Dictionary = {}) -> Dictionary:
	var line: Dictionary = get_line(line_id)
	if line.is_empty():
		push_error("DialogueDefinition: Cannot add choice to missing line '%s'" % line_id)
		return {}
	var choice_dict: Dictionary = {
		"text": choice_text,
		"next_id": next_line_id,
		"requirements": requirements,
		"triggers": []
	}
	if not line.has("choices"):
		line["choices"] = []
	line["choices"].append(choice_dict)
	return choice_dict


func add_trigger_to_line(line_id: String, trigger: String) -> void:
	var line: Dictionary = get_line(line_id)
	if line.is_empty():
		push_error("DialogueDefinition: Cannot add trigger to missing line '%s'" % line_id)
		return
	if not line.has("triggers"):
		line["triggers"] = []
	line["triggers"].append(trigger)


func add_trigger_to_choice(line_id: String, choice_index: int, trigger: String) -> void:
	var line: Dictionary = get_line(line_id)
	if line.is_empty():
		push_error("DialogueDefinition: Cannot add trigger to missing line '%s'" % line_id)
		return
	if not line.has("choices") or choice_index >= line["choices"].size():
		push_error("DialogueDefinition: Invalid choice index %d for line '%s'" % [choice_index, line_id])
		return
	var choice: Dictionary = line["choices"][choice_index]
	if not choice.has("triggers"):
		choice["triggers"] = []
	choice["triggers"].append(trigger)


# =============================================================================
# VALIDATION
# =============================================================================
func validate() -> bool:
	if dialogue_id.is_empty():
		push_error("DialogueDefinition: dialogue_id is empty")
		return false

	if not lines.has("start"):
		push_error("DialogueDefinition: Missing 'start' line")
		return false

	# Check all next_id references resolve
	for line_id in lines.keys():
		var line: Dictionary = lines[line_id]
		if line.has("next_id") and not line["next_id"].is_empty():
			if line["next_id"] != "end" and not lines.has(line["next_id"]):
				push_warning("DialogueDefinition: Line '%s' references missing next_id '%s'" % [line_id, line["next_id"]])
		if line.has("choices"):
			for choice in line["choices"]:
				if choice.has("next_id") and not choice["next_id"].is_empty():
					if choice["next_id"] != "end" and not lines.has(choice["next_id"]):
						push_warning("DialogueDefinition: Choice in line '%s' references missing next_id '%s'" % [line_id, choice["next_id"]])
	return true
