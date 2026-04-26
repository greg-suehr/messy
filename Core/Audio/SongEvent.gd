extends RefCounted
class_name MusicSongEvent
## SongEvent - authored stem event that fires at a specific musical position.
##
## Position is expressed in bars + beat (with sub-beat precision). The
## absolute beat position used by the clock is computed as:
##   (bar * beats_per_bar) + beat
## where beats_per_bar comes from the parent song.

# =============================================================================
# IDENTITY
# =============================================================================
var id: String = ""                # e.g. "trumpet_hit", "build_drop"

# =============================================================================
# POSITION
# =============================================================================
var bar: int = 0                   # 0-indexed bar number
var beat: float = 0.0              # Beat within the bar, 0.0 inclusive to beats_per_bar exclusive

var voice_id: String = ""

var payload: Dictionary = {}


func _init(p_id: String = "", p_bar: int = 0, p_beat: float = 0.0,
		p_voice_id: String = "", p_payload: Dictionary = {}) -> void:
	id = p_id
	bar = p_bar
	beat = p_beat
	voice_id = p_voice_id
	payload = p_payload


## Absolute beat position given a bar length.
func absolute_beat(beats_per_bar: int) -> float:
	return float(bar * beats_per_bar) + beat


func _to_string() -> String:
	return "SongEvent(%s @ bar %d beat %.2f)" % [id, bar, beat]
