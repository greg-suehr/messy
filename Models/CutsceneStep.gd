extends Resource
class_name CutsceneStep
## Steps are executed sequentially by CutsceneController. When
## `wait_for_completion` is true, the controller awaits a step-specific
## completion signal (e.g. dialogue_completed) before advancing. When false,
## the step fires-and-forgets and the next step starts immediately.
##
## Parameter shapes per step_type:
##   ACTOR_MOVE      { actor_id: String, board_position: Vector2 (or board_tile: Vector2i),
##                     speed_multiplier: float }
##   DIALOGUE        { dialogue_id: String, npc_id: String (optional) }
##   CAMERA_MOVE     { zoom_level: float, duration: float,
##                     target_position: Vector2 (or board_tile: Vector2i),
##                     follow_actor_id: String (optional) }
##   WAIT            { wait_time: float }   (falls back to step.duration)
##   SIGNAL_EMIT     { signal_name: String, payload: Dictionary }
##   PARALLEL_GROUP  { steps: Array[CutsceneStep] }

enum StepType {
	ACTOR_MOVE,
	DIALOGUE,
	CAMERA_MOVE,
	WAIT,
	SIGNAL_EMIT,
	PARALLEL_GROUP,
}

@export var step_type: StepType
@export var duration: float = 0.0
@export var wait_for_completion: bool = true
@export var parameters: Dictionary = {}
