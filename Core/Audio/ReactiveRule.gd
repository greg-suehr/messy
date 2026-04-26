extends RefCounted
class_name MusicReactiveRule
## ReactiveRule - conditional override applied to the authored voice set.
##
## Rules are evaluated every time MusicDirector recomputes the active set.
##   1. Authored phase produces a base set of voice ids.
##   2. Each ReactiveRule inspects a snapshot of game state.
##   3. If the predicate is true, the rule mutates the set (drop or force-on).
##   4. The diff against currently-playing voices is faded in/out.

# =============================================================================
# ACTION TYPES
# =============================================================================
enum Action {
	DROP_VOICE,    # Remove voice_id from active set if present
	FORCE_VOICE,   # Add voice_id to active set if not present
}

# =============================================================================
# IDENTITY
# =============================================================================
var id: String = ""              # e.g. "drop_perc_at_high_chaos"

# =============================================================================
# CONDITION
# =============================================================================
# Predicate signature: func(state: Dictionary) -> bool
# state will contain at minimum:
#   - chaos_ratio: float (0.0 to 1.0)
#   - chaos_particles: int
#   - guy_count: int
#   - round_number: int
#   - tantrum_count_round: int  (best-effort; 0 if not tracked)
#   - territory_ratio: float    (0.0 to 1.0; 1.0 means boxes fully secure)
var predicate: Callable

# =============================================================================
# ACTION
# =============================================================================
var action: int = Action.DROP_VOICE
var voice_id: String = ""


func _init(p_id: String = "", p_predicate: Callable = Callable(),
		p_action: int = Action.DROP_VOICE, p_voice_id: String = "") -> void:
	id = p_id
	predicate = p_predicate
	action = p_action
	voice_id = p_voice_id


func evaluate(state: Dictionary):
	if not predicate.is_valid():
		return null
	var fired: bool = false
	if predicate.call(state):
		fired = true
	if not fired:
		return null
	return { "action": action, "voice_id": voice_id }


func _to_string() -> String:
	var act = "DROP" if action == Action.DROP_VOICE else "FORCE"
	return "Rule(%s: %s %s)" % [id, act, voice_id]
