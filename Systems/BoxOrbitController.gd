extends Node
class_name BoxOrbitController
## BoxOrbitController - Drives the tempo-synced inscribed-circle orbit for Boxes.
##
## The gameboard is a polygon inscribed in a perfect circle; all active Boxes
## ride that single circle, rotating at a rate driven by the current song's
## BPM. The polygon vertices and the circle radius are owned by GameBoard
## (see GameBoard.get_polygon_corners / get_inscribed_circle_radius) so the
## orbit, the player deposit gate (task 39), Guy interception (task 40), and
## any visual border work all read the same geometry.
##
## Owned by Main (child Node). Reads:
##   - GameBoard.get_board_center / get_inscribed_circle_radius / get_polygon_corners
##   - MusicDirector.current_bpm() (cached; refreshed on music_tempo_changed)
##   - GameState.phase / is_paused for the pause gate
##
## Writes:
##   - Box.global_position each ACTIVE frame.
##
## Boxes carry no orbit state. The controller keeps per-slot orbit offset
## and corner-snap status internally; PlayerController and the markers UI
## query via get_box_at_corner() / get_corner_positions() / get_corner_snap_radius().
##
## What this is NOT:
##   - It does NOT compute angular position inside Box.gd. Boxes stay ignorant
##     of orbit math — they own visuals, territory, and beat-pulse only.
##   - It does NOT subscribe to music_beat / music_subdivision for the smooth
##     motion. Those signals are discrete; the orbit is continuous. Discrete
##     signals stay reserved for visual punctuation in Box.gd.
##   - It does NOT draw. The corner markers live in UI/CornerMarkersUI.gd and
##     subscribe to this controller's public API.

# =============================================================================
# CONFIGURATION
# =============================================================================
## How many bars complete one full revolution around the circle. Exposed for
## the upgrade tree (task 17) to mutate later — faster orbits cycle the player
## past each deposit point more often but reduce dwell at any single point.
@export var bars_per_revolution: float = 8.0

## Margin (px) between the inscribed circle and the board edge. Keeps the box
## body from clipping the border line. Tunable from the inspector.
@export var edge_margin_px: float = 32.0

## Beats per bar fallback used when MusicDirector hasn't supplied a song yet.
## The real value comes from MusicSong.beats_per_bar via MusicDirector once
## the song is loaded; this only matters during the boot/intro window.
@export var fallback_beats_per_bar: int = 4

## Corner-snap radius in pixels. A box is "at" a corner when its position is
## within this distance of one of the polygon vertices. Read by task 39's
## deposit gate via get_box_at_corner().
@export var corner_snap_radius_px: float = 24.0


# =============================================================================
# STATE
# =============================================================================
var _game_board: GameBoard = null

# Cached tempo. Updated on `music.tempo` events; we never poll MusicDirector
# per frame (defeats the point of the signal — see task 37 acceptance).
var _bpm: float = 0.0
var _beats_per_bar: int = 4

# Continuous orbit phase in radians.
var _orbit_phase: float = 0.0

# Per-slot records. Controller-owned; NOT mirrored to Box. Each entry:
#   {
#     "box": Box,           # the actor riding this slot
#     "offset": float,      # phase offset (radians) around the shared circle
#     "at_corner": bool,    # currently snapped to a polygon vertex?
#     "corner_idx": int,    # which vertex (-1 when not snapped)
#   }
# Slots are assigned in spawn order and never reshuffled mid-round, so
# removing a Box does not renumber survivors (task 38 acceptance).
var _slots: Array = []

# Frozen at round.setup so corner geometry and slot orbit_offsets agree on N
# from the very first frame (bug fix: previously the corner count grew with
# _slotted_boxes.size() while orbit_offset was computed off this constant —
# the two disagreed during setup and snap classification flickered).
var _slot_count_for_layout: int = 0

# Reverse lookup populated by _update_corner_flags(): corner_idx -> Box. Lets
# PlayerController and the markers UI answer "who is on corner k?" in O(1)
# without re-walking _slots.
var _box_at_corner: Dictionary = {}


# =============================================================================
# INITIALIZATION
# =============================================================================
func _ready() -> void:
	_connect_signals()
	_refresh_bpm_from_director()


func _connect_signals() -> void:
	SignalBus.round_setup_started.connect(_on_round_setup_started)
	SignalBus.box_spawned.connect(_on_box_spawned)
	SignalBus.music_tempo_changed.connect(_on_music_tempo_changed)


func set_game_board(board: GameBoard) -> void:
	_game_board = board


# =============================================================================
# SIGNAL HANDLERS
# =============================================================================
func _on_round_setup_started(_round_number: int) -> void:
	# Clear slot records so the next batch of boxes gets fresh assignments.
	# We don't reset _orbit_phase — preserving it across rounds keeps the
	# visual continuous if the same song carries through.
	_slots.clear()
	_box_at_corner.clear()
	# Freeze the slot count for both the orbit_offset math AND the corner
	# geometry. GameState.param_box_count is the BoxSpawner's target count;
	# matching it here means N is stable from the first frame of setup.
	_slot_count_for_layout = max(1, GameState.param_box_count)


func _on_box_spawned(box: Node2D, _thing_type_id: String) -> void:
	if not (box is Box):
		return
	var b := box as Box
	# Idempotent: ignore duplicate signals for the same box.
	for slot in _slots:
		if slot["box"] == b:
			return
	# Assign a stable slot in order of spawn. orbit_offset is i * TAU / N where
	# N is the *planned* slot count for this round, so all boxes are evenly
	# distributed even if the final spawned count is short.
	var i := _slots.size()
	var offset := float(i) * TAU / float(max(1, _slot_count_for_layout))
	_slots.append({
		"box": b,
		"offset": offset,
		"at_corner": false,
		"corner_idx": -1,
	})


func _on_music_tempo_changed(bpm: float, _song_id: String) -> void:
	_bpm = bpm
	# Pull beats_per_bar via MusicDirector — needed alongside BPM to convert
	# bars→time. We re-poll on tempo change since that's also when a song /
	# phase transition may have swapped the meter.
	if MusicDirector != null:
		_beats_per_bar = max(1, _read_beats_per_bar())


func _refresh_bpm_from_director() -> void:
	if MusicDirector == null:
		return
	_bpm = MusicDirector.current_bpm()
	_beats_per_bar = max(1, _read_beats_per_bar())


func _read_beats_per_bar() -> int:
	# Duck-typed read; MusicDirector doesn't expose this as a public accessor
	# yet. When the task-37 follow-up adds current_beats_per_bar() (or carries
	# it in the music_tempo_changed payload), replace this branch.
	if MusicDirector == null:
		return fallback_beats_per_bar
	if "_current_song" in MusicDirector and MusicDirector._current_song != null:
		var song = MusicDirector._current_song
		if "beats_per_bar" in song:
			return int(song.beats_per_bar)
	return fallback_beats_per_bar


# =============================================================================
# PROCESS
# =============================================================================
func _process(delta: float) -> void:
	if _game_board == null:
		return
	# Pause gate: boxes hold position when paused or outside ACTIVE phase.
	# Setup / Resolution / Parameterization all leave boxes where they were
	# at the moment of transition (or at spawner placement, for SETUP).
	if GameState.is_paused:
		return
	if GameState.phase != GameState.GamePhase.ACTIVE:
		return

	var omega := _angular_velocity_rad_per_s()
	if omega == 0.0:
		# No tempo yet (boot window) — sit still rather than divide-by-zero.
		_update_corner_flags()
		return
	_orbit_phase += omega * delta
	if _orbit_phase > TAU:
		_orbit_phase = fmod(_orbit_phase, TAU)

	var center := _game_board.get_board_center()
	var radius := _game_board.get_inscribed_circle_radius(edge_margin_px)

	for slot in _slots:
		var b: Box = slot["box"]
		if not is_instance_valid(b):
			continue
		var angle := _orbit_phase + float(slot["offset"])
		b.global_position = center + Vector2.RIGHT.rotated(angle) * radius

	_update_corner_flags()


func _angular_velocity_rad_per_s() -> float:
	if _bpm <= 0.0 or bars_per_revolution <= 0.0:
		return 0.0
	# One revolution per `bars_per_revolution` bars.
	# bars_per_second = (bpm / 60) / beats_per_bar
	# omega = TAU * bars_per_second / bars_per_revolution
	var bps := _bpm / 60.0
	var bars_per_second := bps / float(_beats_per_bar)
	return TAU * bars_per_second / bars_per_revolution


# =============================================================================
# CORNERS
# =============================================================================
func get_corner_positions() -> Array[Vector2]:
	"""Polygon vertices in world space, delegated to GameBoard.

	N is the planned slot count for this round (frozen at round.setup), so
	the polygon shape is stable from the first frame — boxes spawning in
	don't grow or shrink the polygon underfoot. Corner 0 sits at +X to match
	the orbit phase convention, so a slot at phase = k*TAU/N lands exactly
	on corner k.
	"""
	if _game_board == null:
		var empty: Array[Vector2] = []
		return empty
	return _game_board.get_polygon_corners(_slot_count_for_layout, edge_margin_px)


func _update_corner_flags() -> void:
	"""Per-frame: for each slot, compute which polygon vertex (if any) the
	box is within snap radius of. Cheap: N*M with N, M small. Also rebuilds
	the _box_at_corner reverse index so corner queries stay O(1)."""
	var corners := get_corner_positions()
	_box_at_corner.clear()
	if corners.is_empty():
		for slot in _slots:
			slot["at_corner"] = false
			slot["corner_idx"] = -1
		return
	var snap_sq := corner_snap_radius_px * corner_snap_radius_px
	for slot in _slots:
		var b: Box = slot["box"]
		if not is_instance_valid(b):
			slot["at_corner"] = false
			slot["corner_idx"] = -1
			continue
		var best_idx := -1
		var best_dist := snap_sq
		for i in range(corners.size()):
			var d := b.global_position.distance_squared_to(corners[i])
			if d <= best_dist:
				best_dist = d
				best_idx = i
		slot["corner_idx"] = best_idx
		slot["at_corner"] = best_idx >= 0
		# First-come-first-served: if two boxes both snap to the same corner
		# this frame (shouldn't happen given even spacing, but defensive), the
		# earlier slot wins. The later one is still flagged at_corner so its
		# slot record stays accurate.
		if best_idx >= 0 and not _box_at_corner.has(best_idx):
			_box_at_corner[best_idx] = b


# =============================================================================
# PUBLIC API
# =============================================================================
func get_box_at_corner(corner_idx: int) -> Box:
	"""The Box currently snapped to corner `corner_idx`, or null if none.
	Replaces the old per-Box `is_at_corner` / `current_corner_index` fields
	that lived on the actor. Consumers: PlayerController deposit gate,
	CornerMarkersUI."""
	if not _box_at_corner.has(corner_idx):
		return null
	var b: Box = _box_at_corner[corner_idx]
	if not is_instance_valid(b):
		return null
	return b


func get_corner_snap_radius() -> float:
	return corner_snap_radius_px


func get_orbit_phase() -> float:
	return _orbit_phase


func get_orbit_center() -> Vector2:
	if _game_board == null:
		return Vector2.ZERO
	return _game_board.get_board_center()


func get_orbit_radius() -> float:
	if _game_board == null:
		return 0.0
	return _game_board.get_inscribed_circle_radius(edge_margin_px)
