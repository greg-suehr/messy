extends Node
class_name PerformanceMonitor

## PerformanceMonitor — Lightweight tagged stopwatch for frame-level profiling.
##
## Autoload alias: PerfMon
##
## Usage:
##   PerfMon.begin_scope("pathfinding")
##   ... expensive work ...
##   PerfMon.end_scope("pathfinding")
##
## Or use the scoped helper (auto-ends when the returned object is freed):
##   var _s = PerfMon.scope("pathfinding")
##   ... work ...
##   # scope ends when _s goes out of scope
##
## All sampling is gated behind DebugConfig.PROFILING_ENABLED.
## Press F11 (configurable in DebugConfig) to dump a CSV snapshot.

# =============================================================================
# SIGNALS
# =============================================================================

## Emitted every SAMPLE_INTERVAL frames with the latest scope averages.
## payload: { scope_name: { avg_usec, max_usec, last_usec, sample_count } }
signal profiling_updated(data: Dictionary)

## Emitted when a scope exceeds DebugConfig.PERF_WARN_THRESHOLD_USEC.
signal scope_warning(scope_name: String, elapsed_usec: int)

# =============================================================================
# INTERNAL STATE
# =============================================================================

# Per-scope data:
#   { scope_name: { history: PackedInt64Array, cursor: int, active_start: int,
#                   max_usec: int, total_usec: int, sample_count: int } }
var _scopes: Dictionary = {}

# Frame counter for periodic signal emission
var _frame_counter: int = 0

# Snapshot of latest averages for overlay consumption
var latest_snapshot: Dictionary = {}

# =============================================================================
# PUBLIC API
# =============================================================================

func begin_scope(scope_name: String) -> void:
	if not DebugConfig.PROFILING_ENABLED:
		return
	_ensure_scope(scope_name)
	_scopes[scope_name].active_start = Time.get_ticks_usec()


func end_scope(scope_name: String) -> void:
	if not DebugConfig.PROFILING_ENABLED:
		return
	if not _scopes.has(scope_name):
		return
	var data = _scopes[scope_name]
	if data.active_start < 0:
		return  # end without begin — ignore silently

	var elapsed: int = Time.get_ticks_usec() - data.active_start
	data.active_start = -1

	# Record into rolling history
	var idx: int = data.cursor % data.history.size()
	data.history[idx] = elapsed
	data.cursor += 1
	data.sample_count += 1
	data.total_usec += elapsed
	if elapsed > data.max_usec:
		data.max_usec = elapsed

	# Warn on spikes
	if DebugConfig.PERF_WARN_THRESHOLD_USEC > 0 and elapsed > DebugConfig.PERF_WARN_THRESHOLD_USEC:
		push_warning("[PerfMon] Scope '%s' took %d us (threshold: %d us)" % [
			scope_name, elapsed, DebugConfig.PERF_WARN_THRESHOLD_USEC])
		emit_signal("scope_warning", scope_name, elapsed)


## Returns a ScopeGuard that auto-calls end_scope when freed.
## Assign to a local var: var _s = PerfMon.scope("name")
func scope(scope_name: String) -> ScopeGuard:
	begin_scope(scope_name)
	return ScopeGuard.new(self, scope_name)


## Returns the rolling average for a scope in microseconds, or -1 if unknown.
func get_avg_usec(scope_name: String) -> float:
	if not _scopes.has(scope_name):
		return -1.0
	var data = _scopes[scope_name]
	var count: int = mini(data.cursor, data.history.size())
	if count == 0:
		return 0.0
	var total: int = 0
	for i in range(count):
		total += data.history[i]
	return float(total) / float(count)


## Returns the all-time max for a scope in microseconds, or -1.
func get_max_usec(scope_name: String) -> int:
	if not _scopes.has(scope_name):
		return -1
	return _scopes[scope_name].max_usec


## Returns the last recorded value for a scope in microseconds, or -1.
func get_last_usec(scope_name: String) -> int:
	if not _scopes.has(scope_name):
		return -1
	var data = _scopes[scope_name]
	if data.cursor == 0:
		return -1
	var idx: int = (data.cursor - 1) % data.history.size()
	return data.history[idx]


## Returns all scope names currently tracked.
func get_scope_names() -> Array[String]:
	var names: Array[String] = []
	for key in _scopes.keys():
		names.append(key)
	return names


## Resets all recorded data for every scope.
func reset_all() -> void:
	_scopes.clear()
	latest_snapshot.clear()


## Resets a single scope.
func reset_scope(scope_name: String) -> void:
	_scopes.erase(scope_name)
	latest_snapshot.erase(scope_name)


## Dumps all scope data to a CSV file. Called automatically on F11.
func dump_csv(path: String = "") -> String:
	if path.is_empty():
		var timestamp = Time.get_datetime_string_from_system().replace(":", "-")
		path = "user://perf_dump_%s.csv" % timestamp

	var file = FileAccess.open(path, FileAccess.WRITE)
	if not file:
		push_error("[PerfMon] Failed to open CSV path: %s" % path)
		return ""

	file.store_csv_line(PackedStringArray([
		"scope", "avg_usec", "max_usec", "last_usec", "sample_count"
	]))

	for scope_name in _scopes.keys():
		var avg = get_avg_usec(scope_name)
		var max_val = get_max_usec(scope_name)
		var last_val = get_last_usec(scope_name)
		var count = _scopes[scope_name].sample_count
		file.store_csv_line(PackedStringArray([
			scope_name,
			"%.1f" % avg,
			str(max_val),
			str(last_val),
			str(count)
		]))

	file.close()
	print("[PerfMon] CSV dumped to: %s" % path)
	return path

# =============================================================================
# ENGINE CALLBACKS
# =============================================================================

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	if not DebugConfig.PROFILING_ENABLED:
		return

	_frame_counter += 1
	if _frame_counter >= DebugConfig.PROFILING_SAMPLE_INTERVAL:
		_frame_counter = 0
		_emit_snapshot()


func _input(event: InputEvent) -> void:
	if not DebugConfig.PROFILING_ENABLED:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == DebugConfig.PROFILING_DUMP_KEY:
			var path = dump_csv()
			if path:
				SignalBus.publish("ui.popup", {
					"message": "Perf CSV saved: %s" % path,
					"position": Vector2.ZERO,
					"type": "info"
				})
			get_viewport().set_input_as_handled()

# =============================================================================
# INTERNALS
# =============================================================================

func _ensure_scope(scope_name: String) -> void:
	if _scopes.has(scope_name):
		return
	_scopes[scope_name] = {
		"history": PackedInt64Array(),
		"cursor": 0,
		"active_start": -1,
		"max_usec": 0,
		"total_usec": 0,
		"sample_count": 0,
	}
	_scopes[scope_name].history.resize(DebugConfig.PROFILING_HISTORY_SIZE)
	_scopes[scope_name].history.fill(0)


func _emit_snapshot() -> void:
	var snapshot: Dictionary = {}
	for scope_name in _scopes.keys():
		var avg = get_avg_usec(scope_name)
		var max_val = get_max_usec(scope_name)
		var last_val = get_last_usec(scope_name)
		snapshot[scope_name] = {
			"avg_usec": avg,
			"max_usec": max_val,
			"last_usec": last_val,
			"sample_count": _scopes[scope_name].sample_count,
		}
	latest_snapshot = snapshot
	emit_signal("profiling_updated", snapshot)

# =============================================================================
# SCOPE GUARD (RAII-style auto end)
# =============================================================================

class ScopeGuard extends RefCounted:
	var _monitor: Node
	var _scope_name: String

	func _init(monitor: Node, scope_name: String) -> void:
		_monitor = monitor
		_scope_name = scope_name

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE:
			if is_instance_valid(_monitor):
				_monitor.end_scope(_scope_name)
