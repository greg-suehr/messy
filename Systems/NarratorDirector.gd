extends Node
## NarratorDirector - Plays narrator dialogue at round boundaries.
##
## Autoload. Subscribes to round_ended and round_parameterization_ended and
## maps `(round_number, boundary)` → dialogue id via an authored table.
## Publishes `dialogue.requested` so the existing DialogueManager handles the
## playback (debounce, pause, UI). Stays entirely out of RoundManager's flow.
##
## Boundary types:
##   "round_end" — fires once `round.ended` arrives (victory or failure).
##   "param_end" — fires once `round.param.ended` arrives, just before the
##                 next setup phase kicks in.
##
## Authoring: today the dialogues are built inline as DialogueDefinitions and
## registered with DialogueManager at boot. When task 24 finalises the
## DialogueDefinition .tres format we'll migrate the bodies into
## res://Resources/Dialogue/narrator_*.tres and keep this file as routing.
##
## Debug: F7 in Main.gd replays the most recent narrator beat.

const NARRATOR_NPC := "Narrator"
const NARRATOR_PORTRAIT := "res://Assets/Images/Portraits/Narrator.png"

# Mood is a hint to a future DialogueUI / portrait picker. DialogueManager
# itself doesn't read it; we pass it via `ui.narrator` for any subscriber that
# wants to flavour audio or visuals.
const DEFAULT_MOOD := "neutral"

# (round_number, boundary) → dialogue_id. A missing entry is a silent boundary
# — that's intentional, the plan only calls for narrator beats in early rounds.
const DIALOGUE_MAP: Dictionary = {
	"1:round_end": "narrator_r1_round_end",
	"1:param_end": "narrator_r1_param_end",
	"2:round_end": "narrator_r2_round_end",
	"2:param_end": "narrator_r2_param_end",
	# Round-3 round-end is the "you'll need this" beat handing over the bat.
	# Content body is owned by task 50; we reserve the id slot here so the
	# routing is in place when task 50 lands the prose.
	"3:round_end": "narrator_r3_round_end",
}

# Inline-authored dialogue bodies. Each is registered with DialogueManager in
# _ready() so dialogue.requested can resolve them. Mood is per-line metadata
# emitted alongside the dialogue line via `ui.narrator`.
var _authored: Array[Dictionary] = [
	{
		"id": "narrator_r1_round_end",
		"mood": "encouraging",
		"lines": ["Oh — you actually did that. Huh."],
	},
	{
		"id": "narrator_r1_param_end",
		"mood": "wry",
		"lines": ["Pick something. Anything. We're going again."],
	},
	{
		"id": "narrator_r2_round_end",
		"mood": "neutral",
		"lines": ["More of them this time. You noticed?"],
	},
	{
		"id": "narrator_r2_param_end",
		"mood": "alarmed",
		"lines": ["They're getting comfortable. Don't get comfortable."],
	},
	{
		"id": "narrator_r3_round_end",
		"mood": "wry",
		# Task 50 will replace this body with the full bat handoff scene.
		"lines": ["You're going to need something. Hold on."],
	},
]

# Cache of the most recently *requested* beat so the F7 debug key can replay it
# without recomputing the boundary mapping. Set even if DialogueManager
# debounced or dropped the request — replay still tries.
var _last_beat_dialogue_id: String = ""
var _last_beat_mood: String = ""


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	_register_authored_dialogues()
	SignalBus.round_ended.connect(_on_round_ended)
	SignalBus.round_parameterization_ended.connect(_on_param_ended)


func _register_authored_dialogues() -> void:
	"""Build each inline-authored dialogue at runtime and hand it to the
	DialogueManager registry. Done once at autoload boot — no per-beat cost.
	DialogueManager is an autoload, so it should always be non-null at this
	point; we still guard against test harnesses that strip autoloads."""
	if DialogueManager == null:
		return
	for entry in _authored:
		var dialogue := _build_dialogue(entry)
		if dialogue == null:
			continue
		DialogueManager.register_dialogue(dialogue)


func _build_dialogue(entry: Dictionary) -> DialogueDefinition:
	"""Builds: start → line_1 → line_2 → ... → end.
	`start` carries the first line's text; subsequent lines are line_1+."""
	var def := DialogueDefinition.new()
	def.dialogue_id = String(entry.get("id", ""))
	if def.dialogue_id.is_empty():
		return null
	var lines: Array = entry.get("lines", [])
	if lines.is_empty():
		return null
	# First line is "start" (DialogueManager looks for this id specifically).
	def.add_line("start", NARRATOR_NPC, String(lines[0]), NARRATOR_PORTRAIT)
	# Remaining lines are line_1, line_2, ...
	for i in range(1, lines.size()):
		var line_id := "line_%d" % i
		def.add_line(line_id, NARRATOR_NPC, String(lines[i]), NARRATOR_PORTRAIT)
	# Chain `start` → first follow-up (or end if single-line).
	def.set_line_next("start", "line_1" if lines.size() > 1 else "end")
	# Chain remaining lines.
	for i in range(1, lines.size()):
		var next_id := ("line_%d" % (i + 1)) if i < lines.size() - 1 else "end"
		def.set_line_next("line_%d" % i, next_id)
	return def


# =============================================================================
# SIGNAL HANDLERS
# =============================================================================
func _on_round_ended(round_number: int, _result: String) -> void:
	_play_beat_for(round_number, "round_end")


func _on_param_ended(round_number: int) -> void:
	_play_beat_for(round_number, "param_end")


# =============================================================================
# DISPATCH
# =============================================================================
func _play_beat_for(round_number: int, boundary: String) -> void:
	"""Look up the (round, boundary) entry and publish dialogue.requested.

	No-op if there's no entry — silent boundaries are fine.
	If a dialogue is already active, the request is dropped (not queued) per
	task 36 acceptance criteria: DialogueManager's 150ms debounce handles
	bursty boundaries; we add explicit drop intent on top so a late-round
	silent boundary doesn't accidentally queue behind a still-typing line.
	"""
	var key := "%d:%s" % [round_number, boundary]
	if not DIALOGUE_MAP.has(key):
		return
	var dialogue_id: String = DIALOGUE_MAP[key]
	if dialogue_id.is_empty():
		return

	# Drop (don't queue) if a beat is currently playing.
	if DialogueManager != null and DialogueManager.is_dialogue_active:
		return

	var mood := _mood_for(dialogue_id)
	_last_beat_dialogue_id = dialogue_id
	_last_beat_mood = mood

	# Mood hint for the DialogueUI / portrait picker (task 24 followup).
	if not mood.is_empty():
		SignalBus.publish("ui.narrator", {
			"text": "",
			"mood": mood,
		})

	SignalBus.publish("dialogue.requested", {
		"dialogue_id": dialogue_id,
		"npc_id": NARRATOR_NPC,
		"cutscene_mode": false,
	})


func _mood_for(dialogue_id: String) -> String:
	for entry in _authored:
		if String(entry.get("id", "")) == dialogue_id:
			return String(entry.get("mood", DEFAULT_MOOD))
	return DEFAULT_MOOD


# =============================================================================
# DEBUG
# =============================================================================
func replay_last_beat() -> void:
	"""Re-publishes the most recently requested beat. Wired to F7 in Main.gd.
	If nothing has been played yet, no-ops (and prints a hint)."""
	if _last_beat_dialogue_id.is_empty():
		print("[NarratorDirector] no previous beat to replay")
		return
	if DialogueManager != null and DialogueManager.is_dialogue_active:
		print("[NarratorDirector] dialogue active — replay dropped")
		return
	print("[NarratorDirector] replay %s" % _last_beat_dialogue_id)
	SignalBus.publish("dialogue.requested", {
		"dialogue_id": _last_beat_dialogue_id,
		"npc_id": NARRATOR_NPC,
		"cutscene_mode": false,
	})
