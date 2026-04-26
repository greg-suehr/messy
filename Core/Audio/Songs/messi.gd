extends Node
## messi.gd - Song definition for "Messi" (170 BPM, the album's title track).
##
## Autoloaded *after* SongLibrary. On _ready it builds a MusicSong instance
## and registers it. To author a new song, copy this file, change the ids
## and paths, edit phases / level_phase_map / reactive_rules.
##
## Stem ids referenced from phases must match exactly. The actual .ogg
## file paths can be tweaked here without touching MusicDirector.

const SONG_ID := "messi"
const BPM := 170.0
const BEATS_PER_BAR := 4

# Adjust this path prefix to wherever your exported stems live.
const STEM_DIR := "res://Assets/Audio/Music/Messi/"


func _ready() -> void:
	var song := MusicSong.new()
	song.id = SONG_ID
	song.display_name = "Messi"
	song.bpm = BPM
	song.beats_per_bar = BEATS_PER_BAR
	
	# =========================================================================
	# STEMS
	# =========================================================================
	# Voice ids follow the plan: chords_1..chords_4, ostinato_1..ostinato_2,
	# percussion_1_long, melody_1a, melody_1b, trumpet_1, fx_1, fx_2.
	# Twelve voices total.
	song.stems = [
		_stem("chords_1",          "Messy-Chords-1-(Cl-El-Piano).ogg",        ["chords"]),
		_stem("chords_2",          "Messy-Chords-2-(Aurora-Waves).ogg",       ["chords"]),
		_stem("chords_3",          "Messy-Chords-3-(Bright-Synth).ogg",            ["chords"]),
		_stem("chords_4",          "Messy-Chords-4-(Massive-Arena).ogg",         ["chords", "lull"]),
		_stem("ostinato_1",        "Messy-Ostinato-1-(EC-Synth).ogg",                    ["ostinato"]),
		_stem("ostinato_2",        "Messy-Ostinato-2-(Warm-Synth).ogg",                    ["ostinato"]),
		_stem("percussion_1_long", "Messy-Percussion-1-Long-(Big-Room).ogg",             ["percussion"]),
		_stem("melody_1a",         "Messy-Melody-1a-(Strings).ogg",                     ["melody"]),
		_stem("melody_1b",         "Messy-Melody-1b-(Trumpet).ogg",                     ["melody"]),
		_stem("trumpet_1",         "Messy-Trumpet-1.ogg",                     ["trumpet", "stab"]),
		_stem("fx_1",              "Messy-Effects-1-(Chip-Tune).ogg",                          ["fx"]),
	]
	
	# =========================================================================
	# PHASES (authored arrangement)
	# =========================================================================
	song.phases = [
		_phase("intro",  ["chords_1"], 800, 600,
			"Just chords. The album opens, the round begins."),
		_phase("groove", ["chords_1", "ostinato_1", "percussion_1_long"], 500, 500,
			"Ostinato locks in, percussion enters."),
		_phase("build",  ["chords_1", "ostinato_1", "percussion_1_long",
				"chords_2", "melody_1a"], 400, 400,
			"Second chord layer + first melodic statement."),
		_phase("peak",   ["chords_2", "chords_3", "percussion_1_long",
				"ostinato_2", "melody_1b"], 300, 400,
			"Maximum density. Aurora-waves chords replace clavinet."),
		_phase("lull",   ["chords_4", "ostinato_2"], 1200, 800,
			"Round-end / parameterization music. Slow breath."),
	]
	song.lull_phase_id = "lull"
	
	# =========================================================================
	# LEVEL -> PHASE MAP
	# =========================================================================
	# Rounds 1-5 map to intro -> groove -> build -> peak -> peak.
	# Rounds beyond the last entry inherit the final mapped phase.
	song.level_phase_map = {
		1: "intro",
		2: "groove",
		3: "build",
		4: "peak",
		5: "peak",
	}
	
	# =========================================================================
	# AUTHORED EVENTS
	# =========================================================================
	# Example: a trumpet hit at bar 32 of any phase that has trumpet_1
	# audible. Gameplay can subscribe to "music.song.event" and watch for
	# event_id "trumpet_hit" to trigger a boss bullet pattern, a screen
	# flash, etc. Voice id is recorded so subscribers can ignore events
	# whose stem isn't audible.
	song.events = [
		_event("trumpet_hit", 32, 0.0, "trumpet_1"),
		_event("build_drop",  16, 0.0, ""),
	]
	
	# =========================================================================
	# REACTIVE RULES
	# =========================================================================
	# Rules layer on top of authored phase. Composer keeps control of
	# chord/melody arrangement; rules mutate percussion/fx based on game
	# state. Predicates are Callables — anything goes, but keep them pure.
	song.reactive_rules = [
		MusicReactiveRule.new(
			"drop_perc_at_high_chaos",
			func(state: Dictionary) -> bool:
				return float(state.get("chaos_ratio", 0.0)) > 0.7,
			MusicReactiveRule.Action.DROP_VOICE,
			"percussion_1_long"
		),
		MusicReactiveRule.new(
			"drop_aurora_when_few_guys",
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
			"fx_2"
		),
	]
	
	SongLibrary.register(song)


# =============================================================================
# HELPERS
# =============================================================================
func _stem(id: String, file: String, tags: Array[String] = [],
		gain_db: float = 0.0, loop: bool = true) -> MusicStem:
	return MusicStem.new(id, STEM_DIR + file, gain_db, loop, tags)


func _phase(id: String, voices: Array[String], fade_in_ms: int = 250,
		fade_out_ms: int = 250, description: String = "") -> MusicPhase:
	return MusicPhase.new(id, voices, fade_in_ms, fade_out_ms, description)


func _event(id: String, bar: int, beat: float, voice_id: String = "",
		payload: Dictionary = {}) -> MusicSongEvent:
	return MusicSongEvent.new(id, bar, beat, voice_id, payload)
