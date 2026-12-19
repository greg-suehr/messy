extends Node2D
class_name CornerMarkersUI
## CornerMarkersUI - Draws the polygon-vertex markers on the GameBoard.
##
## Faint dot at every polygon corner; lights up in a Box's colour when that
## Box is currently snapped to the corner (task 39 visual cue). Lives as a
## child of GameBoard so the local→world transform matches the boxes.
##
## This is a *pure consumer* of BoxOrbitController's public API:
##   - get_corner_positions()    : where to draw
##   - get_corner_snap_radius()  : how big to draw the highlight
##   - get_box_at_corner(idx)    : which box (if any) is lit on each corner
##
## We never reach into Box internals — the snapped-box colour comes from
## `box.thing_type.color`, which is the public source of truth (Box's
## `_base_color` is the same value, but underscore-private by convention).

const FAINT_DOT_RADIUS := 5.0
const FAINT_DOT_COLOR := Color(1, 1, 1, 0.15)
const FAINT_RING_COLOR := Color(1, 1, 1, 0.08)
const FAINT_RING_WIDTH := 1.0
const LIT_RING_WIDTH := 2.0
const LIT_FILL_ALPHA := 0.7
const LIT_RING_ALPHA := 0.9
const LIT_FILL_RADIUS_SCALE := 0.85
const RING_SEGMENTS_FAINT := 24
const RING_SEGMENTS_LIT := 28

var _controller: BoxOrbitController = null


func setup(controller: BoxOrbitController) -> void:
	"""Wire the markers to an orbit controller. Idempotent — safe to call
	again if the controller is swapped (test harnesses, hot-reload)."""
	_controller = controller
	z_index = -5  # Behind boxes


func _process(_delta: float) -> void:
	# Corner positions can shift any frame (board resize, slot count change,
	# orbit margin tweak). Cheap enough to redraw unconditionally; the math
	# itself runs once per frame inside the controller anyway.
	if _controller != null:
		queue_redraw()


func _draw() -> void:
	if _controller == null:
		return
	var corners := _controller.get_corner_positions()
	if corners.is_empty():
		return
	var snap_r := _controller.get_corner_snap_radius()
	for i in range(corners.size()):
		# Convert world to local so the draw_* calls (which live in local
		# space) land at `corners[i]` in world space regardless of where the
		# parent GameBoard sits.
		var local := to_local(corners[i])
		var lit_box := _controller.get_box_at_corner(i)
		if lit_box != null and is_instance_valid(lit_box) and lit_box.thing_type != null:
			_draw_lit_corner(local, snap_r, lit_box.thing_type.color)
		else:
			_draw_faint_corner(local, snap_r)


func _draw_lit_corner(local: Vector2, snap_r: float, color: Color) -> void:
	var fill := color
	fill.a = LIT_FILL_ALPHA
	draw_circle(local, snap_r * LIT_FILL_RADIUS_SCALE, fill)
	var ring := color
	ring.a = LIT_RING_ALPHA
	draw_arc(local, snap_r, 0.0, TAU, RING_SEGMENTS_LIT, ring, LIT_RING_WIDTH, true)


func _draw_faint_corner(local: Vector2, snap_r: float) -> void:
	draw_circle(local, FAINT_DOT_RADIUS, FAINT_DOT_COLOR)
	draw_arc(local, snap_r, 0.0, TAU, RING_SEGMENTS_FAINT, FAINT_RING_COLOR, FAINT_RING_WIDTH, true)
