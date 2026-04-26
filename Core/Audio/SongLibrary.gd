extends Node
## SongLibrary - registry of all available songs.

# =============================================================================
# REGISTRY
# =============================================================================
var _songs: Dictionary = {}   # id -> MusicSong


func _ready() -> void:
	# Songs register themselves, isn't that nice?
	pass


# =============================================================================
# REGISTRATION
# =============================================================================
func register(song: MusicSong) -> void:
	if song == null:
		push_error("SongLibrary: cannot register null song")
		return
	if song.id == "":
		push_error("SongLibrary: cannot register song with empty id")
		return
	if _songs.has(song.id):
		push_warning("SongLibrary: song '%s' already registered, overwriting" % song.id)
	_songs[song.id] = song


# =============================================================================
# LOOKUP
# =============================================================================
func get_song(song_id: String) -> MusicSong:
	if not _songs.has(song_id):
		push_error("SongLibrary: no song with id '%s'" % song_id)
		return null
	return _songs[song_id]


func has_song(song_id: String) -> bool:
	return _songs.has(song_id)


func all_song_ids() -> Array:
	return _songs.keys()
