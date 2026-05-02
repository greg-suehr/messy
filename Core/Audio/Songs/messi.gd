extends Node

const SONG_ID := "messi"
const BPM := 170.0
const BEATS_PER_BAR := 4

const STEM_DIR := "res://Assets/Audio/Music/Messi/"

# Bar durations at 170 BPM (4 beats × 60/170 ≈ 1.41 s each):
#   2 bars ≈  2.82 s   (chords_4_intro)
#   4 bars ≈  5.65 s   (most loops)
#   8 bars ≈ 11.29 s   (percussion_2_long)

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
		# ── Chords (looping, 4 bars each) ──────────────────────────────────────
		_stem("chords_1",       "chords_1.ogg",       ["chords"]),
		_stem("chords_2",       "chords_2.ogg",       ["chords", "lull"]),
		_stem("chords_3",       "chords_3.ogg",       ["chords"]),
		_stem("chords_4_intro", "chords_4_intro.ogg", ["chords"],         0.0, false),  # 2-bar one-shot bridge
		_stem("chords_4",       "chords_4.ogg",       ["chords"]),
		# ── Ostinato (looping, 4 bars) ──────────────────────────────────────────
		_stem("ostinato_1",        "ostinato_1.ogg",        ["ostinato"]),
		# ── Percussion (looping) ────────────────────────────────────────────────
		_stem("percussion_1",      "percussion_1_short.ogg", ["percussion"]),  # 4 bars — short/long distinction retired
		_stem("percussion_2_short","percussion_2_short.ogg", ["percussion"]),  # 4 bars
		_stem("percussion_2_long", "percussion_2_long.ogg",  ["percussion"]),  # 8 bars
		# ── Melody (one-shot — not looped, never simultaneously active) ─────────
		_stem("melody_strings", "melody_strings.ogg", ["melody"],           0.0, false),
		_stem("melody_trumpet", "melody_trumpet.ogg", ["melody", "trumpet"],0.0, false),
		# ── Effects (one-shot, deliberate placement) ────────────────────────────
		_stem("effects_1", "effects_1.ogg", ["fx"], 0.0, false),
	]

	song.phases = [
		# ── Round 1 ─────────────────────────────────────────────────────────────
		# Soft opening. Solo piano → beat enters → strings play once to close.
		_phase("r1_s0", ["chords_1"],
			1200, 800,
			"R1 open. Solo piano. Long fade-in to ease in."),
		_phase("r1_s1", ["chords_1", "percussion_1"],
			900, 700,
			"R1 +30s. Beat enters."),
		_phase("r1_s2", ["chords_1", "percussion_1", "melody_strings"],
			700, 700,
			"R1 +50s. Strings play once — single melodic statement to close the round."),

		# ── Round 2 ─────────────────────────────────────────────────────────────
		# Ostinato locks the groove. Trumpet gets its first appearance.
		_phase("r2_s0", ["chords_1"],
			900, 700,
			"R2 open. Piano resumes."),
		_phase("r2_s1", ["chords_1", "percussion_1"],
			800, 700,
			"R2 +10s. Percussion."),
		_phase("r2_s2", ["chords_1", "ostinato_1", "percussion_1"],
			700, 700,
			"R2 +25s. Ostinato locks in."),
		_phase("r2_s3", ["chords_1", "ostinato_1", "percussion_1", "melody_trumpet"],
			600, 700,
			"R2 +40s. Trumpet plays once — first brass statement."),

		# ── Round 3 ─────────────────────────────────────────────────────────────
		# Chord colour shifts to chords_2. Strings return.
		_phase("r3_s0", ["chords_1", "ostinato_1"],
			700, 700,
			"R3 open. Piano + ostinato from the start."),
		_phase("r3_s1", ["chords_1", "ostinato_1", "percussion_1"],
			600, 700,
			"R3 +8s. Percussion."),
		_phase("r3_s2", ["chords_2", "ostinato_1", "percussion_1"],
			600, 700,
			"R3 +22s. Chord colour swaps to chords_2."),
		_phase("r3_s3", ["chords_2", "ostinato_1", "percussion_1", "melody_strings"],
			500, 600,
			"R3 +35s. Strings play once over the new chord colour."),

		# ── Round 4 ─────────────────────────────────────────────────────────────
		# Second percussion voice enters. Chords_3 (Bright Synth) arrives late.
		_phase("r4_s0", ["chords_2", "ostinato_1"],
			600, 700,
			"R4 open. Already warm — chords_2 + ostinato."),
		_phase("r4_s1", ["chords_2", "ostinato_1", "percussion_1"],
			500, 600,
			"R4 +6s. Percussion."),
		_phase("r4_s2", ["chords_2", "ostinato_1", "percussion_1", "percussion_2_short"],
			500, 600,
			"R4 +18s. Second percussion voice — density rising."),
		_phase("r4_s3", ["chords_2", "chords_3", "ostinato_1", "percussion_1", "percussion_2_short"],
			500, 600,
			"R4 +30s. Bright Synth joins — three-chord layer."),
		_phase("r4_s4", ["chords_2", "chords_3", "ostinato_1", "percussion_1", "percussion_2_short", "melody_trumpet"],
			500, 500,
			"R4 +42s. Trumpet plays once over the full ensemble."),

		# ── Round 5 ─────────────────────────────────────────────────────────────
		# Strings open early, then a 2-bar chords_4_intro bridges to the peak drop.
		# At 170 BPM, 2 bars ≈ 2.82 s — intro fires at t=28s, peak at t=31s.
		_phase("r5_s0", ["chords_2", "chords_3", "ostinato_1"],
			500, 600,
			"R5 open. Three voices primed — earned density from the start."),
		_phase("r5_s1", ["chords_2", "chords_3", "ostinato_1", "percussion_1", "percussion_2_short"],
			400, 500,
			"R5 +5s. Both percussion voices enter quickly."),
		_phase("r5_s2", ["chords_2", "chords_3", "ostinato_1", "percussion_1", "percussion_2_short", "melody_strings"],
			400, 500,
			"R5 +15s. Strings play once — melodic statement before the climax."),
		_phase("r5_s3", ["chords_3", "chords_4_intro", "ostinato_1", "percussion_1", "percussion_2_short"],
			300, 400,
			"R5 +28s. 2-bar chords_4_intro one-shot bridges to the peak; chords_2 fades out."),
		_phase("r5_s4", ["chords_4", "ostinato_1", "percussion_2_long", "effects_1"],
			300, 300,
			"R5 +31s. PEAK. Massive chord + 8-bar percussion + effects one-shot. Strip to essentials."),

		# ── Lull (parameterization / between rounds) ────────────────────────────
		_phase("lull", ["chords_2"],
			1500, 1200,
			"Round-end. Aurora-Waves chords alone — slow breath."),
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
			"percussion_1"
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
			"effects_1"
		),
	]

	SongLibrary.register(song)

	_connect_scheduler_signals()

const ROUND_STAGE_TIMELINES := {
	1: [
		{ "at": 30.0, "phase": "r1_s1" },
		{ "at": 50.0, "phase": "r1_s2" },
	],
	2: [
		{ "at": 10.0, "phase": "r2_s1" },
		{ "at": 25.0, "phase": "r2_s2" },
		{ "at": 40.0, "phase": "r2_s3" },
	],
	3: [
		{ "at": 8.0,  "phase": "r3_s1" },
		{ "at": 22.0, "phase": "r3_s2" },
		{ "at": 35.0, "phase": "r3_s3" },
	],
	4: [
		{ "at": 6.0,  "phase": "r4_s1" },
		{ "at": 18.0, "phase": "r4_s2" },
		{ "at": 30.0, "phase": "r4_s3" },
		{ "at": 42.0, "phase": "r4_s4" },
	],
	5: [
		{ "at": 5.0,  "phase": "r5_s1" },
		{ "at": 15.0, "phase": "r5_s2" },
		{ "at": 28.0, "phase": "r5_s3" },
		{ "at": 31.0, "phase": "r5_s4" },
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
