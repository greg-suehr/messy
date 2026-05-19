extends Node
## SaveManager - Stub for save/load handling.
##
## This is a minimal stub registered as an autoload so the TitleScreen can
## probe `has_saves()` and populate (or grey-out) menu entries. Real save
## serialization will land in a follow-up task — see `tasks/` for the queued
## "save/load handling" work item. Until then:
##
##   - has_saves() returns false (Continue button is always disabled)
##   - get_save_list() returns []  (Load Game submenu renders empty state)
##   - load_game / load_most_recent return false (caller stays on title)
##   - delete_save / save_game are no-ops returning false
##
## When implementing for real, prefer to keep these signatures stable so the
## TitleScreen code does not need to change.

# Return true once at least one slot exists on disk.
func has_saves() -> bool:
	return false


# Each entry should be a Dictionary with these keys when implemented:
#   slot_name: String, day: int, timestamp: String, is_autosave: bool
func get_save_list() -> Array:
	return []


func load_game(_slot_name: String) -> bool:
	push_warning("SaveManager: load_game stubbed — no save system yet")
	return false


func load_most_recent() -> bool:
	push_warning("SaveManager: load_most_recent stubbed — no save system yet")
	return false


func delete_save(_slot_name: String) -> bool:
	push_warning("SaveManager: delete_save stubbed — no save system yet")
	return false


func save_game(_slot_name: String = "") -> bool:
	push_warning("SaveManager: save_game stubbed — no save system yet")
	return false
