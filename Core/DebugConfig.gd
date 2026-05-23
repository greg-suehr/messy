extends Node
class_name DebugConfig

## DebugConfig — Central gate for debug and profiling features.
##
## Autoload alias: DebugConfig
## All profiling instrumentation checks PROFILING_ENABLED before doing work,
## so export builds pay zero cost for sampling.

# =============================================================================
# PROFILING
# =============================================================================

## Master switch for PerformanceMonitor / MemoryMonitor sampling.
## Set to false before export builds to eliminate overhead entirely.
const PROFILING_ENABLED: bool = true

## How many frames between MemoryMonitor samples (higher = less overhead).
const PROFILING_SAMPLE_INTERVAL: int = 30

## How many frames of history PerformanceMonitor keeps per scope for rolling
## averages. Larger windows smooth the numbers but use more memory.
const PROFILING_HISTORY_SIZE: int = 120

## Key that dumps a CSV snapshot of all profiling data.
const PROFILING_DUMP_KEY: Key = KEY_F11

# =============================================================================
# OVERLAY
# =============================================================================

## Show the performance panel inside GameDebugOverlay (F7).
const SHOW_PERF_OVERLAY: bool = true

## How many "most expensive scopes" the overlay displays.
const PERF_OVERLAY_TOP_N: int = 5

## Key that toggles the debug overlay.
const DEBUG_OVERLAY_KEY: Key = KEY_F7

# =============================================================================
# LOGGING
# =============================================================================

## Print PerformanceMonitor scope warnings when a single scope exceeds this
## threshold (microseconds). 0 = disabled.
const PERF_WARN_THRESHOLD_USEC: int = 16_000  # ~1 frame at 60 FPS

## Verbose memory logging every sample interval.
const MEMORY_VERBOSE: bool = false
