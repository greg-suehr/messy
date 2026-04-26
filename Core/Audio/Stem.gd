extends RefCounted
class_name MusicStem
## Stem - data description of one voice in a song.

# =============================================================================
# IDENTITY
# =============================================================================
var id: String = ""               # e.g. "chords_1", "percussion_1_long"
var path: String = ""             # res:// path to the .ogg file

# =============================================================================
# PLAYBACK HINTS
# =============================================================================
var gain_db: float = 0.0          # Per-stem trim, applied on top of active volume_db
var loop: bool = true             # Most stems loop with the song; one-shots can disable
var bus: String = "Music"         # Audio bus name; defaults to "Music"

var tags: Array[String] = []


func _init(p_id: String = "", p_path: String = "", p_gain_db: float = 0.0,
		p_loop: bool = true, p_tags: Array[String] = []) -> void:
	id = p_id
	path = p_path
	gain_db = p_gain_db
	loop = p_loop
	tags = p_tags


func _to_string() -> String:
	return "Stem(%s @ %s)" % [id, path]
