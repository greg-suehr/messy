extends Node
class_name MusicStemPlayer
## StemPlayer - Owns one AudioStreamPlayer per stem of the currently loaded song.
##
## Responsibilities:
##   - Load every stem when start_song() is called.
##   - Start every stem playing simultaneously, sample-locked. Inactive
##     voices are muted (volume_db = -80) rather than stopped, so when
##     they unmute they pick up at the correct sample-position relative
##     to all other stems.
##   - Fade voices in and out via volume_db tweens.
##   - Set the loop flag at runtime on AudioStreamOggVorbis (and similar)
##     so import settings don't matter.

# =============================================================================
# CONSTANTS
# =============================================================================
const MUTE_DB := -80.0


# =============================================================================
# STATE
# =============================================================================
var _current_song: MusicSong = null
var _players: Dictionary = {}        # voice_id -> AudioStreamPlayer
var _active_voices: Dictionary = {}  # voice_id -> bool (true = currently audible)
var _active_tweens: Dictionary = {}  # voice_id -> Tween (kill before re-tweening)


# =============================================================================
# SONG LIFECYCLE
# =============================================================================
func start_song(song: MusicSong, initial_active_voices: Array[String]) -> void:
	"""
	Load every stem of `song`, start them all playing simultaneously.
	Voices listed in `initial_active_voices` are audible; the rest are muted.
	"""
	stop_song()
	_current_song = song
	if song == null:
		push_error("StemPlayer: start_song called with null song")
		return
	
	for stem in song.stems:
		var player := _build_player(stem)
		if player == null:
			continue
		add_child(player)
		_players[stem.id] = player
		_active_voices[stem.id] = false  # Initialize all as muted
	
	# Decide each voice's starting volume BEFORE play() so we don't get
	# a single-frame blast of every stem at full gain.
	for voice_id in _players.keys():
		var p: AudioStreamPlayer = _players[voice_id]
		if voice_id in initial_active_voices:
			p.volume_db = _stem_audible_db(voice_id)
			_active_voices[voice_id] = true
		else:
			p.volume_db = MUTE_DB
			_active_voices[voice_id] = false
	
	# Start all stems simultaneously. They will stay sample-locked because
	# they were all started in the same frame from playback position 0.
	for p in _players.values():
		p.play()


func stop_song() -> void:
	"""Stop and free every voice player."""
	for tween in _active_tweens.values():
		if tween != null and tween.is_valid():
			tween.kill()
	_active_tweens.clear()
	
	for p in _players.values():
		if is_instance_valid(p):
			p.stop()
			p.queue_free()
	_players.clear()
	_active_voices.clear()
	_current_song = null


# =============================================================================
# VOICE TOGGLES
# =============================================================================
func set_voice_active(voice_id: String, active: bool, fade_ms: int = 250) -> void:
	"""
	Fade a voice in (active=true) or out (active=false) over fade_ms.
	No-op if the voice is already in the requested state.
	"""
	if not _players.has(voice_id):
		return
	var was_active: bool = _active_voices.get(voice_id, false)
	if was_active == active:
		return
	_active_voices[voice_id] = active
	
	var player: AudioStreamPlayer = _players[voice_id]
	var target_db: float = _stem_audible_db(voice_id) if active else MUTE_DB
	
	# Kill any in-flight tween on this voice before starting a new one.
	if _active_tweens.has(voice_id):
		var old: Tween = _active_tweens[voice_id]
		if old != null and old.is_valid():
			old.kill()
	
	var tween := create_tween()
	tween.tween_property(player, "volume_db", target_db, max(fade_ms, 1) / 1000.0)
	_active_tweens[voice_id] = tween


func is_voice_active(voice_id: String) -> bool:
	return _active_voices.get(voice_id, false)


func get_active_voice_ids() -> Array[String]:
	var out: Array[String] = []
	for vid in _active_voices.keys():
		if _active_voices[vid]:
			out.append(vid)
	return out


func get_anchor_playback_position() -> float:
	"""
	Returns the playback position (in seconds) of one stem, for use as
	a clock anchor if we ever want to switch from delta-accumulated
	clock to audio-derived clock. We pick the first registered stem.
	Returns -1.0 if no stems loaded.
	"""
	for p in _players.values():
		if is_instance_valid(p) and p.playing:
			return p.get_playback_position()
	return -1.0


# =============================================================================
# INTERNAL
# =============================================================================
func _build_player(stem: MusicStem) -> AudioStreamPlayer:
	if not ResourceLoader.exists(stem.path):	
		push_warning("StemPlayer: stem file missing for '%s' at %s — voice will be silent" % [
			stem.id, stem.path
		])

		var silent := AudioStreamPlayer.new()
		silent.name = "Stem_%s_missing" % stem.id
		silent.bus = stem.bus
		silent.volume_db = MUTE_DB
		return silent
	
	var stream: AudioStream = load(stem.path)
	if stream == null:
		push_error("StemPlayer: failed to load stream at %s" % stem.path)
		return null
	
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = stem.loop
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = stem.loop
	elif stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD if stem.loop else AudioStreamWAV.LOOP_DISABLED
	
	var player := AudioStreamPlayer.new()
	player.name = "Stem_%s" % stem.id
	player.stream = stream
	player.bus = stem.bus
	player.volume_db = MUTE_DB
	return player


func _stem_audible_db(voice_id: String) -> float:
	if _current_song == null:
		return 0.0
	var stem := _current_song.get_stem(voice_id)
	if stem == null:
		return 0.0
	return stem.gain_db
