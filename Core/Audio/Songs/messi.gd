extends Node

const SONG_ID := "messi"
const BPM := 170.0
const BEATS_PER_BAR := 4

const STEM_DIR := "res://Assets/Audio/Music/Messi/"

var _round_stages: Array = []
var _round_stage_index: int = 0
var _round_elapsed: float = 0.0
var _round_active: bool = false

func _ready() -> void:
	var song := MusicSong.new()
	song.id = SONG_ID
	song.display_name = "Messi"
	song.bpm = BPM
	song.beats_per_bar = BEATS_PER_BAR
	
	song.stems = [
		_stem("chords_1",           "Messy-Chords-1-(Cl-El-Piano).ogg",        ["chords"]),
		_stem("chords_2",           "Messy-Chords-2-(Aurora-Waves).ogg",       ["chords", "lull"]),
		_stem("chords_3",           "Messy-Chords-3-(Bright-Synth).ogg",       ["chords"]),
		_stem("chords_4",           "Messy-Chords-4-(Massive-Arena).ogg",      ["chords"]),
		_stem("ostinato_1",         "Messy-Ostinato-1-(EC-Synth).ogg",         ["ostinato"]),
		_stem("ostinato_2",         "Messy-Ostinato-2-(Warm-Synth).ogg",       ["ostinato"]),
		_stem("percussion_1_short", "Messy-Percussion-1-Short-(Big-Room).ogg", ["percussion"]),
		_stem("percussion_1_long",  "Messy-Percussion-1-Long-(Big-Room).ogg",  ["percussion"]),
		_stem("percussion_2a",      "Messy-Percussion-2a-(Deep-Tech).ogg",     ["percussion"]),
		_stem("percussion_2b",      "Messy-Percussion-2b-(Deep-Tech).ogg",     ["percussion"]),
		_stem("melody_1a",          "Messy-Melody-1a-(Strings).ogg",           ["melody"]),
		_stem("melody_1b",          "Messy-Melody-1b-(Trumpet).ogg",           ["melody", "trumpet"]),
		_stem("fx_1",               "Messy-Effects-1-(Chip-Tune).ogg",         ["fx"]),
	]
	
	song.phases = [

		_phase("r1_s0", ["chords_1"],
			1200, 800,
			"R1 open. Just piano chords. Long fade-in to ease into the album."),
		_phase("r1_s1", ["chords_1", "percussion_1_short"],
			900, 700,
			"R1 +30s. Short percussion enters."),

		_phase("r2_s0", ["chords_1"],
			900, 700,
			"R2 open. Continuous clock — chords pick up wherever they are."),
		_phase("r2_s1", ["chords_1", "percussion_1_short"],
			800, 700,
			"R2 +10s. Percussion."),
		_phase("r2_s2", ["chords_1", "percussion_1_short", "ostinato_1"],
			700, 700,
			"R2 +25s. Ostinato locks in."),
		
		_phase("r3_s0", ["chords_1", "ostinato_1"],
			700, 700,
			"R3 open. Already 2 voices — chords + ostinato."),
		_phase("r3_s1", ["chords_1", "ostinato_1", "percussion_1_long"],
			600, 700,
			"R3 +8s. Long percussion replaces short."),
		_phase("r3_s2", ["chords_1", "ostinato_1", "percussion_1_long", "melody_1a"],
			600, 600,
			"R3 +22s. Strings — first melodic statement."),
		
		_phase("r4_s0", ["chords_1", "ostinato_1"],
			600, 700,
			"R4 open. Groove primed."),
		_phase("r4_s1", ["chords_1", "ostinato_1", "percussion_1_long"],
			500, 600,
			"R4 +6s. Engine on."),
		_phase("r4_s2", ["chords_1", "ostinato_1", "percussion_1_long", "melody_1a", "melody_1b"],
			500, 600,
			"R4 +18s. Strings + trumpet together — full melodic pair."),
		_phase("r4_s3", ["chords_1", "chords_2", "ostinato_1", "percussion_1_long", "melody_1a", "melody_1b"],
			500, 600,
			"R4 +35s. Aurora-waves chord layer joins."),
		
		_phase("r5_s0", ["chords_1", "ostinato_1"],
			500, 600,
			"R5 open. Lean even at peak — earned, not gifted."),
		_phase("r5_s1", ["chords_1", "ostinato_1", "percussion_1_long"],
			400, 500,
			"R5 +5s. Quick percussion entry."),
		_phase("r5_s2", ["chords_1", "chords_2", "ostinato_1", "percussion_1_long", "melody_1a"],
			400, 500,
			"R5 +15s. Chords_2 + strings. Density rising."),
		_phase("r5_s3", ["chords_1", "chords_2", "ostinato_1", "ostinato_2", "percussion_1_long", "melody_1a", "melody_1b"],
			400, 500,
			"R5 +30s. Ostinato_2 (accelerating) + trumpet. Approaching peak."),
		_phase("r5_s4", ["chords_2", "chords_3", "ostinato_1", "ostinato_2", "percussion_1_long", "percussion_2a", "melody_1b", "fx_1"],
			400, 400,
			"R5 +45s. Peak. Chords_1 drops out — Bright-Synth replaces it. Deep-tech perc + FX."),
		
		_phase("lull", ["chords_2"],
			1500, 1200,
			"Round-end / parameterization. Slow breath. Aurora-Waves chords alone."),
	]
	song.lull_phase_id = "lull"
	
	song.level_phase_map = {
		1: "r1_s0",
		2: "r2_s0",
		3: "r3_s0",
		4: "r4_s0",
		5: "r5_s0",
	}

	song.events = [
		_event("build_drop", 16, 0.0, ""),
	]
	
	song.reactive_rules = [
		MusicReactiveRule.new(
			"drop_perc_at_high_chaos",
			func(state: Dictionary) -> bool:
				return float(state.get("chaos_ratio", 0.0)) > 0.7,
			MusicReactiveRule.Action.DROP_VOICE,
			"percussion_1_long"
		),
		MusicReactiveRule.new(
			"drop_bright_synth_when_few_guys",
			func(state: Dictionary) -> bool:
				return int(state.get("guy_count", 0)) < 2,
			MusicReactiveRule.Action.DROP_VOICE,
			"chords_3"
		),
		MusicReactiveRule.new(
			"force_fx_at_extreme_chaos",
			func(state: Dictionary) -> bool:
				return float(state.get("chaos_ratio", 0.0)) > 0.85,
			MusicReactiveRule.Action.FORCE_VOICE,
			"fx_1"
		),
	]
	
	SongLibrary.register(song)
	
	_connect_scheduler_signals()

const ROUND_STAGE_TIMELINES := {
	1: [
		{ "at": 30.0, "phase": "r1_s1" },
	],
	2: [
		{ "at": 10.0, "phase": "r2_s1" },
		{ "at": 25.0, "phase": "r2_s2" },
	],
	3: [
		{ "at": 8.0,  "phase": "r3_s1" },
		{ "at": 22.0, "phase": "r3_s2" },
	],
	4: [
		{ "at": 6.0,  "phase": "r4_s1" },
		{ "at": 18.0, "phase": "r4_s2" },
		{ "at": 35.0, "phase": "r4_s3" },
	],
	5: [
		{ "at": 5.0,  "phase": "r5_s1" },
		{ "at": 15.0, "phase": "r5_s2" },
		{ "at": 30.0, "phase": "r5_s3" },
		{ "at": 45.0, "phase": "r5_s4" },
	],
}


func _connect_scheduler_signals() -> void:
	SignalBus.round_active_started.connect(_on_scheduler_round_active_started)
	SignalBus.round_ended.connect(_on_scheduler_round_ended)
	SignalBus.round_parameterization_started.connect(_on_scheduler_round_paused)
	SignalBus.game_over.connect(_on_scheduler_game_over)


func _on_scheduler_round_active_started(round_number: int) -> void:
	# Look up the timeline for this round; rounds past 5 reuse round 5.
	var lookup_round: int = round_number
	if not ROUND_STAGE_TIMELINES.has(lookup_round):
		var max_authored := 0
		for k in ROUND_STAGE_TIMELINES.keys():
			if int(k) > max_authored:
				max_authored = int(k)
		lookup_round = max_authored
	
	_round_stages = ROUND_STAGE_TIMELINES.get(lookup_round, []).duplicate()
	_round_stage_index = 0
	_round_elapsed = 0.0
	_round_active = true


func _on_scheduler_round_ended(_round_number: int, _result: String) -> void:
	_round_active = false
	_round_stages.clear()
	_round_stage_index = 0
	_round_elapsed = 0.0


func _on_scheduler_round_paused(_round_number: int) -> void:
	_round_active = false


func _on_scheduler_game_over(_final_score: int, _rounds_completed: int) -> void:
	_round_active = false
	_round_stages.clear()


func _process(delta: float) -> void:
	if not _round_active:
		return
	if _round_stage_index >= _round_stages.size():
		return
	
	_round_elapsed += delta
	
	while _round_stage_index < _round_stages.size():
		var stage: Dictionary = _round_stages[_round_stage_index]
		if _round_elapsed < float(stage["at"]):
			break
		var phase_id: String = stage["phase"]
		MusicDirector.set_phase(phase_id)
		_round_stage_index += 1

func _stem(id: String, file: String, tags: Array[String] = [],
		gain_db: float = 0.0, loop: bool = true) -> MusicStem:
	return MusicStem.new(id, STEM_DIR + file, gain_db, loop, tags)


func _phase(id: String, voices: Array[String], fade_in_ms: int = 250,
		fade_out_ms: int = 250, description: String = "") -> MusicPhase:
	return MusicPhase.new(id, voices, fade_in_ms, fade_out_ms, description)


func _event(id: String, bar: int, beat: float, voice_id: String = "",
		payload: Dictionary = {}) -> MusicSongEvent:
	return MusicSongEvent.new(id, bar, beat, voice_id, payload)
