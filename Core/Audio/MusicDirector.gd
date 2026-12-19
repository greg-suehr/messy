extends Node
## MusicDirector - The single class the rest of the game talks to about music.
##
## Responsibilities:
##   - Own the master clock (in beats) and emit beat/subdivision/bar signals.
##   - Load a song from SongLibrary and tell StemPlayer to start it.
##   - Track the authored phase, advance it on round transitions.
##   - Apply reactive rules over the authored phase to compute the live
##     active voice set, then diff and fade via StemPlayer.
##   - Fire authored song events when the clock crosses their position.
##
## Public API:
##   start_song(song_id)                    -- load + play
##   stop_song()
##   advance_phase()                        -- step to the next phase in the song
##   set_phase(phase_id)                    -- jump to a specific phase
##   set_phase_for_round(round_number)      -- read level_phase_map and set
##   activate_lull_phase()                  -- if the song defines one
##   current_bar() / current_beat_in_bar() / current_clock_beats()
##   current_bpm()                          -- live BPM (0.0 if nothing playing).
##                                             Also fires SignalBus.music_tempo_changed
##                                             on song-start and phase change so
##                                             subscribers (e.g. BoxOrbitController)
##                                             can cache without polling.
##                                             Note: phase BPM override is supported
##                                             by the API contract but not yet
##                                             authorable on MusicPhase.

# =============================================================================
# CONSTANTS
# =============================================================================
const SUBDIVISIONS := [2, 4]   # 8th notes, 16th notes
const BEAT_EPSILON := 0.0001
const RECOMPUTE_DEBOUNCE_FRAMES := 1

enum PhaseAlignment {
	IMMEDIATE,    # Apply on the next deferred recompute (1 frame).
	NEXT_BAR,     # Wait until the master clock crosses the next bar line.
}

# =============================================================================
# CHILD COMPONENTS
# =============================================================================
var _stem_player: MusicStemPlayer = null


# =============================================================================
# PLAYBACK STATE
# =============================================================================
var _current_song: MusicSong = null
var _current_phase: MusicPhase = null
var _is_playing: bool = false
var _previous_phase: MusicPhase = null 


# =============================================================================
# CLOCK STATE
# =============================================================================
var _clock_beats: float = 0.0
var _prev_clock_beats: float = 0.0

var _last_beat_index: int = -1
var _last_bar_index: int = -1
var _last_subdivision_indices: Dictionary = {}  # division -> last emitted absolute index


# =============================================================================
# REACTIVE STATE
# =============================================================================
var _state_chaos_ratio: float = 0.0
var _state_chaos_particles: int = 0
var _state_guy_count: int = 0
var _state_round_number: int = 0
var _state_tantrum_count_round: int = 0
var _state_territory_ratio: float = 0.0

var _pending_phase: MusicPhase = null
var _recompute_pending: bool = false


# =============================================================================
# INIT
# =============================================================================
func _ready() -> void:
	_stem_player = MusicStemPlayer.new()
	_stem_player.name = "StemPlayer"
	add_child(_stem_player)
	_connect_signals()


func _connect_signals() -> void:
	SignalBus.round_setup_started.connect(_on_round_setup_started)
	SignalBus.round_active_started.connect(_on_round_active_started)
	SignalBus.round_ended.connect(_on_round_ended)
	SignalBus.round_parameterization_started.connect(_on_round_parameterization_started)
	
	SignalBus.game_started.connect(_on_game_started)
	SignalBus.game_over.connect(_on_game_over)
	
	SignalBus.chaos_level_changed.connect(_on_chaos_level_changed)
	SignalBus.guy_spawned.connect(_on_guy_spawned)
	SignalBus.guy_despawned.connect(_on_guy_despawned)
	SignalBus.guy_left_board.connect(_on_guy_left_board)
	SignalBus.guy_entered_tantrum.connect(_on_guy_entered_tantrum)


# =============================================================================
# DEFAULT SONG
# =============================================================================
var _default_song_id: String = "messi"

func set_default_song(song_id: String) -> void:
	_default_song_id = song_id


# =============================================================================
# SONG LIFECYCLE
# =============================================================================
func start_song(song_id: String) -> void:
	"""Load a song from the library and start playback in the round-1 phase."""
	var song := SongLibrary.get_song(song_id)
	if song == null:
		return
	
	_current_song = song
	_reset_clock()
	
	var phase: MusicPhase = null
	if _state_round_number > 0:
		phase = song.get_phase_for_round(_state_round_number)
	if phase == null and song.phases.size() > 0:
		phase = song.phases[0]
	_current_phase = phase
	
	var initial_voices := _compute_active_set()
	_stem_player.start_song(song, initial_voices)
	_is_playing = true
	
	SignalBus.publish("music.song.started", { "song_id": song.id })
	if phase != null:
		SignalBus.publish("music.phase.changed", {
			"song_id": song.id, "phase_id": phase.id
		})
	_publish_tempo()


func stop_song() -> void:
	_is_playing = false
	if _stem_player != null:
		_stem_player.stop_song()
	_current_song = null
	_current_phase = null
	_reset_clock()


# =============================================================================
# PHASE CONTROL
# =============================================================================
func advance_phase() -> void:
	"""Step to the next phase listed in the song. No-op past the end."""
	if _current_song == null or _current_phase == null:
		return
	var idx := _current_song.phases.find(_current_phase)
	if idx < 0 or idx >= _current_song.phases.size() - 1:
		return
	_set_phase_internal(_current_song.phases[idx + 1])


func set_phase(phase_id: String, alignment: int = PhaseAlignment.IMMEDIATE) -> void:
	if _current_song == null:
		return
	var phase := _current_song.get_phase(phase_id)
	if phase == null:
		push_warning("MusicDirector: no phase '%s' in song '%s'" % [phase_id, _current_song.id])
		return
	_set_phase_internal(phase, alignment)


func set_phase_for_round(round_number: int) -> void:
	if _current_song == null:
		return
	var phase := _current_song.get_phase_for_round(round_number)
	if phase == null:
		return
	_set_phase_internal(phase)


func activate_lull_phase() -> void:
	"""Slide into the song's lull phase, aligned to the next bar so the
	transition lands on a musical boundary regardless of when the round
	ended (early, late, mid-bar, doesn't matter)."""
	if _current_song == null or _current_song.lull_phase_id == "":
		return
	var phase := _current_song.get_phase(_current_song.lull_phase_id)
	if phase == null:
		return
	_set_phase_internal(phase, PhaseAlignment.NEXT_BAR)


func _set_phase_internal(phase: MusicPhase, alignment: int = PhaseAlignment.IMMEDIATE) -> void:
	if phase == _current_phase and _pending_phase == null:
		return
	
	if alignment == PhaseAlignment.NEXT_BAR and _is_playing and _current_song != null:
		_pending_phase = phase
		return
	
	_apply_phase(phase)

func _apply_phase(phase: MusicPhase) -> void:
	_previous_phase = _current_phase
	_current_phase = phase
	_pending_phase = null
	if _current_song != null:
		SignalBus.publish("music.phase.changed", {
			"song_id": _current_song.id, "phase_id": phase.id
		})
	_publish_tempo()
	_request_recompute()


func _publish_tempo() -> void:
	"""Emit `music.tempo` with the current resolved BPM. Always after the
	corresponding `music.song.started` or `music.phase.changed` so subscribers
	get a stable post-state to react to."""
	if _current_song == null:
		return
	SignalBus.publish("music.tempo", {
		"bpm": current_bpm(),
		"song_id": _current_song.id
	})

# =============================================================================
# ACTIVE SET COMPUTATION
# =============================================================================
func _compute_active_set() -> Array[String]:
	"""Take the authored phase voices, apply reactive rules, return final set."""
	var result: Array[String] = []
	if _current_phase != null:
		for v in _current_phase.active_voices:
			if v not in result:
				result.append(v)
	
	if _current_song == null:
		return result
	
	var state := _build_state_snapshot()
	for rule in _current_song.reactive_rules:
		var mutation = rule.evaluate(state)
		if mutation == null:
			continue
		var act: int = mutation["action"]
		var vid: String = mutation["voice_id"]
		match act:
			MusicReactiveRule.Action.DROP_VOICE:
				result.erase(vid)
			MusicReactiveRule.Action.FORCE_VOICE:
				if vid not in result:
					result.append(vid)
	return result


func _build_state_snapshot() -> Dictionary:
	return {
		"chaos_ratio": _state_chaos_ratio,
		"chaos_particles": _state_chaos_particles,
		"guy_count": _state_guy_count,
		"round_number": _state_round_number,
		"tantrum_count_round": _state_tantrum_count_round,
		"territory_ratio": _state_territory_ratio,
	}


func _request_recompute() -> void:
	"""Coalesce many state changes per frame into a single recompute."""
	if _recompute_pending:
		return
	_recompute_pending = true
	call_deferred("_do_recompute")


func _do_recompute() -> void:
	_recompute_pending = false
	if not _is_playing or _stem_player == null or _current_song == null:
		return
	var desired := _compute_active_set()
	var current_active := _stem_player.get_active_voice_ids()
	
	var fade_in: int = _current_phase.fade_in_ms if _current_phase != null else 250
	var fade_out: int = _previous_phase.fade_out_ms if _previous_phase != null \
		else (_current_phase.fade_out_ms if _current_phase != null else 250)
	
	for voice_id in desired:
		if voice_id not in current_active:
			_stem_player.set_voice_active(voice_id, true, fade_in)
			SignalBus.publish("music.voice.added", {
				"song_id": _current_song.id, "voice_id": voice_id
			})
	for voice_id in current_active:
		if voice_id not in desired:
			_stem_player.set_voice_active(voice_id, false, fade_out)
			SignalBus.publish("music.voice.removed", {
				"song_id": _current_song.id, "voice_id": voice_id
			})


# =============================================================================
# MASTER CLOCK
# =============================================================================
func _process(delta: float) -> void:
	if not _is_playing or _current_song == null:
		return
	
	_prev_clock_beats = _clock_beats
	var beats_per_second := _current_song.bpm / 60.0
	_clock_beats += delta * beats_per_second
	
	# If a song length is authored, wrap the clock at that point.
	if _current_song.length_beats > 0.0 and _clock_beats >= _current_song.length_beats:
		_clock_beats = fmod(_clock_beats, _current_song.length_beats)
		# After a wrap, indices reset so next-frame emissions trigger
		# correctly from the start of the song.
		_last_beat_index = -1
		_last_bar_index = -1
		_last_subdivision_indices.clear()
	
	_emit_beat_signals_if_crossed()
	_fire_song_events_if_crossed(_prev_clock_beats, _clock_beats)


func _emit_beat_signals_if_crossed() -> void:
	var beats_per_bar := _current_song.beats_per_bar
	# Beat (quarter note in 4/4)
	var beat_idx := int(_clock_beats)
	if beat_idx != _last_beat_index:
		_last_beat_index = beat_idx
		var bar := int(beat_idx / beats_per_bar)
		var beat_in_bar := int(beat_idx % beats_per_bar)
		SignalBus.publish("music.beat", {
			"beat_index": beat_in_bar,
			"bar": bar,
			"absolute_beat": beat_idx
		})
		if bar != _last_bar_index:
			_last_bar_index = bar
			SignalBus.publish("music.bar", { "bar": bar })
			if _pending_phase != null:
				_apply_phase(_pending_phase)
	
	# Subdivisions
	for division in SUBDIVISIONS:
		var abs_sub_idx := int(_clock_beats * division)
		var prev_idx: int = _last_subdivision_indices.get(division, -1)
		if abs_sub_idx != prev_idx:
			_last_subdivision_indices[division] = abs_sub_idx
			var bar := int((abs_sub_idx / division) / beats_per_bar)
			var index_in_bar := int(abs_sub_idx % (division * beats_per_bar))
			SignalBus.publish("music.subdivision", {
				"division": division,
				"index": index_in_bar,
				"bar": bar,
				"absolute_index": abs_sub_idx
			})


func _fire_song_events_if_crossed(prev_beat: float, curr_beat: float) -> void:
	if _current_song.events.is_empty():
		return
	var bpb := _current_song.beats_per_bar
	var wrapped: bool = curr_beat < prev_beat   # song loop happened this frame
	for ev in _current_song.events:
		var ev_beat := ev.absolute_beat(bpb)
		var crossed := false
		if wrapped:
			var length: float = _current_song.length_beats
			if length > 0.0:
				crossed = (ev_beat > prev_beat - BEAT_EPSILON) \
					or (ev_beat <= curr_beat + BEAT_EPSILON)
			else:
				crossed = ev_beat <= curr_beat + BEAT_EPSILON
		else:
			crossed = ev_beat > prev_beat - BEAT_EPSILON \
				and ev_beat <= curr_beat + BEAT_EPSILON
		if crossed:
			SignalBus.publish("music.song.event", {
				"song_id": _current_song.id,
				"event_id": ev.id,
				"voice_id": ev.voice_id,
				"payload": ev.payload
			})


func _reset_clock() -> void:
	_clock_beats = 0.0
	_prev_clock_beats = 0.0
	_last_beat_index = -1
	_last_bar_index = -1
	_last_subdivision_indices.clear()


# =============================================================================
# QUERIES
# =============================================================================
func current_clock_beats() -> float:
	return _clock_beats


func current_bar() -> int:
	if _current_song == null:
		return 0
	return int(_clock_beats) / _current_song.beats_per_bar


func current_beat_in_bar() -> int:
	if _current_song == null:
		return 0
	return int(_clock_beats) % _current_song.beats_per_bar


func current_song_id() -> String:
	return _current_song.id if _current_song != null else ""


func current_phase_id() -> String:
	return _current_phase.id if _current_phase != null else ""


func current_bpm() -> float:
	"""Resolved BPM. Returns 0.0 when nothing is playing.

	If a future MusicPhase ever exposes a tempo override, resolve it here so
	callers don't need to combine song + phase themselves. Today only the song
	carries BPM (see _process beats_per_second computation)."""
	if _current_song == null:
		return 0.0
	return float(_current_song.bpm)


func is_playing() -> bool:
	return _is_playing


# =============================================================================
# SIGNAL HANDLERS
# =============================================================================
func _on_round_setup_started(round_number: int) -> void:
	_state_round_number = round_number
	_state_tantrum_count_round = 0
	if _current_song != null and _is_playing:
		var phase := _current_song.get_phase_for_round(round_number)
		if phase != null:
			_set_phase_internal(phase, PhaseAlignment.NEXT_BAR)


func _on_game_started() -> void:
	# Auto-start the default song if registered. Safe to call even if
	# already playing — start_song stops the prior song first.
	if _default_song_id != "" and SongLibrary.has_song(_default_song_id):
		start_song(_default_song_id)


func _on_game_over(_final_score: int, _rounds_completed: int) -> void:
	stop_song()


func _on_round_active_started(round_number: int) -> void:
	_state_round_number = round_number


func _on_round_ended(_round_number: int, _result: String) -> void:
	activate_lull_phase()


func _on_round_parameterization_started(_round_number: int) -> void:
	activate_lull_phase()


func _on_chaos_level_changed(particle_count: int, messiness_ratio: float) -> void:
	_state_chaos_particles = particle_count
	_state_chaos_ratio = messiness_ratio
	_request_recompute()


func _on_guy_spawned(_guy: Node2D, _guy_type_id: String) -> void:
	_state_guy_count += 1
	_request_recompute()


func _on_guy_despawned(_guy: Node2D) -> void:
	_state_guy_count = max(0, _state_guy_count - 1)
	_request_recompute()


func _on_guy_left_board(_guy: Node2D) -> void:
	pass


func _on_guy_entered_tantrum(_guy: Node2D) -> void:
	_state_tantrum_count_round += 1
	_request_recompute()

func update_territory_ratio(ratio: float) -> void:
	_state_territory_ratio = clampf(ratio, 0.0, 1.0)
	_request_recompute()
