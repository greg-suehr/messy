extends Node
class_name MemoryMonitor

## MemoryMonitor — Periodic sampling of node count, memory, and VRAM usage.
##
## Autoload alias: MemMon
##
## Samples every DebugConfig.PROFILING_SAMPLE_INTERVAL frames and stores a
## rolling history window for trend analysis. Emits memory_updated each cycle.
## All work is gated behind DebugConfig.PROFILING_ENABLED.

# =============================================================================
# SIGNALS
# =============================================================================

## Emitted every sample interval with the latest snapshot.
## payload: { node_count, static_mem_mb, video_mem_mb, objects_count,
##            resources_count, orphan_nodes, fps, frame_time_msec,
##            physics_time_msec }
signal memory_updated(data: Dictionary)

## Emitted when static memory exceeds the warning threshold.
signal memory_warning(current_mb: float, threshold_mb: float)

# =============================================================================
# CONFIGURATION
# =============================================================================

## Memory warning threshold in MB. 0 = disabled.
@export var warning_threshold_mb: float = 512.0

# =============================================================================
# INTERNAL STATE
# =============================================================================

var _frame_counter: int = 0
var _history: Array[Dictionary] = []
var _history_cursor: int = 0

## Latest snapshot for overlay / external reads.
var latest: Dictionary = {}

# =============================================================================
# PUBLIC API
# =============================================================================

## Returns the most recent sample dictionary (same shape as memory_updated).
func get_latest() -> Dictionary:
	return latest


## Returns the full rolling history (oldest-first order).
func get_history() -> Array[Dictionary]:
	if _history.is_empty():
		return []
	var size = _history.size()
	var ordered: Array[Dictionary] = []
	var start = _history_cursor % size if _history_cursor >= size else 0
	var count = mini(_history_cursor, size)
	for i in range(count):
		ordered.append(_history[(start + i) % size])
	return ordered


## Returns a human-readable summary string.
func summary_text() -> String:
	if latest.is_empty():
		return "MemoryMonitor: no data yet"
	return "Nodes: %d | Mem: %.1f MB | VRAM: %.1f MB | Objects: %d | Orphans: %d" % [
		latest.get("node_count", 0),
		latest.get("static_mem_mb", 0.0),
		latest.get("video_mem_mb", 0.0),
		latest.get("objects_count", 0),
		latest.get("orphan_nodes", 0),
	]


## Forces an immediate sample outside the normal cadence.
func sample_now() -> Dictionary:
	return _take_sample()


## Resets all history.
func reset() -> void:
	_history.clear()
	_history_cursor = 0
	latest.clear()

# =============================================================================
# ENGINE CALLBACKS
# =============================================================================

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Pre-allocate history ring buffer
	_history.resize(DebugConfig.PROFILING_HISTORY_SIZE)
	for i in range(_history.size()):
		_history[i] = {}


func _process(_delta: float) -> void:
	if not DebugConfig.PROFILING_ENABLED:
		return

	_frame_counter += 1
	if _frame_counter >= DebugConfig.PROFILING_SAMPLE_INTERVAL:
		_frame_counter = 0
		_take_sample()

# =============================================================================
# INTERNALS
# =============================================================================

func _take_sample() -> Dictionary:
	var snapshot: Dictionary = {
		"timestamp_msec": Time.get_ticks_msec(),
		"node_count": _count_nodes(),
		"static_mem_mb": _get_static_memory_mb(),
		"video_mem_mb": _get_video_memory_mb(),
		"objects_count": Performance.get_monitor(Performance.OBJECT_COUNT),
		"resources_count": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		"orphan_nodes": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"fps": Engine.get_frames_per_second(),
		"frame_time_msec": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"physics_time_msec": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
	}

	# Store in ring buffer
	var idx = _history_cursor % _history.size()
	_history[idx] = snapshot
	_history_cursor += 1

	latest = snapshot
	emit_signal("memory_updated", snapshot)

	# Warn on high memory
	if warning_threshold_mb > 0 and snapshot.static_mem_mb > warning_threshold_mb:
		push_warning("[MemMon] Static memory %.1f MB exceeds threshold %.1f MB" % [
			snapshot.static_mem_mb, warning_threshold_mb])
		emit_signal("memory_warning", snapshot.static_mem_mb, warning_threshold_mb)

	if DebugConfig.MEMORY_VERBOSE:
		print("[MemMon] %s" % summary_text())

	return snapshot


func _count_nodes() -> int:
	var tree = get_tree()
	if not tree or not tree.root:
		return 0
	return _count_recursive(tree.root)


func _count_recursive(node: Node) -> int:
	var count: int = 1
	for child in node.get_children():
		count += _count_recursive(child)
	return count


func _get_static_memory_mb() -> float:
	return Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)


func _get_video_memory_mb() -> float:
	return Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0)
