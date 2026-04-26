extends RefCounted
class_name MusicSong
## Song - declarative description of one piece of music.
##
## A Song is a bundle of:
##   - bpm + time signature (the master clock parameters)
##   - stems (which audio files exist)
##   - phases (which voices are active at each authored arrangement state)
##   - events (named timestamps that fire signals)
##   - reactive_rules (conditional overrides on the active set)
##   - level_phase_map (which phase to use on each level number)

# =============================================================================
# IDENTITY
# =============================================================================
var id: String = ""
var display_name: String = ""

# =============================================================================
# CLOCK PARAMETERS
# =============================================================================
var bpm: float = 120.0
var beats_per_bar: int = 4

# =============================================================================
# CONTENT
# =============================================================================
var stems: Array[MusicStem] = []
var phases: Array[MusicPhase] = []
var events: Array[MusicSongEvent] = []
var reactive_rules: Array[MusicReactiveRule] = []

# =============================================================================
# LEVEL PROGRESSION
# =============================================================================
# Maps round number (1-indexed, matching GameState.current_round) to a
# phase id. Authors specify this per song, giving them compositional
# control over how the arrangement unfolds across rounds.
#
# Example: { 1: "intro", 2: "groove", 3: "build", 4: "peak", 5: "peak" }
#
# Rounds beyond the last mapped key fall back to the final mapped phase.
# The "lull" phase is NOT in this map, it's activated by round end signals.
var level_phase_map: Dictionary = {}

var lull_phase_id: String = ""


# =============================================================================
# LOOKUP HELPERS
# =============================================================================
func get_stem(stem_id: String) -> MusicStem:
	for s in stems:
		if s.id == stem_id:
			return s
	return null


func get_phase(phase_id: String) -> MusicPhase:
	for p in phases:
		if p.id == phase_id:
			return p
	return null


func get_phase_for_round(round_number: int) -> MusicPhase:
	# Direct hit
	if level_phase_map.has(round_number):
		return get_phase(level_phase_map[round_number])
	# Fall back to the highest mapped round <= round_number
	var keys: Array = level_phase_map.keys()
	keys.sort()
	var fallback_id: String = ""
	for k in keys:
		if int(k) <= round_number:
			fallback_id = level_phase_map[k]
		else:
			break
	if fallback_id != "":
		return get_phase(fallback_id)
	# No mapping at all — return the first phase, or null
	if phases.size() > 0:
		return phases[0]
	return null


var length_beats: float = 0.0

func _to_string() -> String:
	return "Song(%s, bpm=%.1f, %d stems, %d phases)" % [
		id, bpm, stems.size(), phases.size()
	]
