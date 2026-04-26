extends Node
## AudioManager - SFX system for Messy.
##
## SFX-only. The music side that used to live here (layered tracks +
## BPM-driven pitch_scale) was removed: tempo is now fixed per song and
## owned by MusicDirector, and pitching keyed instruments to vary tempo
## detuned everything. See res://Core/Audio/MusicDirector.gd for the
## new dynamic music system.
##
## What this class still does:
##   - Pool of AudioStreamPlayer nodes for one-shot SFX.
##   - Listens to SignalBus.audio_sfx_requested and plays the matching file.
##
## The old audio_music_layer_add / remove / tempo_change signals are kept
## as deprecated stubs in SignalBus so any stale call sites don't crash;
## this manager no longer subscribes to them.

# =============================================================================
# STATE
# =============================================================================
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_pool_size := 8

# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	_setup_sfx_pool()
	_connect_signals()


func _setup_sfx_pool() -> void:
	for i in range(_sfx_pool_size):
		var player := AudioStreamPlayer.new()
		player.bus = "SFX"
		add_child(player)
		_sfx_pool.append(player)


func _connect_signals() -> void:
	SignalBus.audio_sfx_requested.connect(_on_sfx_requested)


# =============================================================================
# SFX PLAYBACK
# =============================================================================
func play_sfx(sfx_id: String, _position := Vector2.ZERO) -> void:
	var stream := _get_sfx_stream(sfx_id)
	if stream == null:
		return
	
	var player := _get_available_sfx_player()
	if player == null:
		return
	
	player.stream = stream
	player.play()


func _get_available_sfx_player() -> AudioStreamPlayer:
	for player in _sfx_pool:
		if not player.playing:
			return player
	# All busy — return oldest (it will be interrupted)
	return _sfx_pool[0]


func _get_sfx_stream(sfx_id: String) -> AudioStream:
	# TODO: load from a manifest once the SFX library is finalized.
	var path := "res://assets/audio/sfx_%s.wav" % sfx_id
	if ResourceLoader.exists(path):
		return load(path)
	return null


# =============================================================================
# SIGNAL HANDLERS
# =============================================================================
func _on_sfx_requested(sfx_id: String, position: Vector2) -> void:
	play_sfx(sfx_id, position)
