extends Resource
class_name Cutscene

@export var cutscene_id: String = ""
@export var steps: Array[CutsceneStep] = []
@export var blocks_player_input: bool = true
@export var blocks_simulation: bool = true
