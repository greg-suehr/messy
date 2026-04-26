extends RefCounted
class_name MusicPhase
## Phase - data description of one arrangement state for a song.

# =============================================================================
# IDENTITY
# =============================================================================
var id: String = ""                       # e.g. "intro", "groove", "build"

# =============================================================================
# VOICE SET
# =============================================================================
var active_voices: Array[String] = []     # Stem ids that should be audible

# =============================================================================
# TRANSITION HINTS
# =============================================================================
var fade_in_ms: int = 250                 # Fade time when adding voices entering this phase
var fade_out_ms: int = 250                # Fade time when removing voices leaving this phase

# =============================================================================
# OPTIONAL METADATA
# =============================================================================
var description: String = ""              # Designer-facing note, never displayed

func _init(p_id: String = "", p_active_voices: Array[String] = [],
		p_fade_in_ms: int = 250, p_fade_out_ms: int = 250,
		p_description: String = "") -> void:
	id = p_id
	active_voices = p_active_voices
	fade_in_ms = p_fade_in_ms
	fade_out_ms = p_fade_out_ms
	description = p_description


func has_voice(voice_id: String) -> bool:
	return voice_id in active_voices


func _to_string() -> String:
	return "Phase(%s, voices=%s)" % [id, str(active_voices)]
