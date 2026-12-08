class_name MapGenerator
extends RefCounted
## The encounter choice at each step of a run.
##
## Patch 0.114 replaced ten patches of procedural placement rules with the
## doc's new model: "At the start of a run, the system selects one of six
## predefined *Paths*, which determines the pair of choices offered to the
## player at each step." The six paths are transcribed from the sheet's
## Encounter Choices tab into `data/encounters/act1_paths.json`.
##
## Everything the old rules used to enforce — #1 Combat, #10 Boss, Rest only at
## #5 and #9, two Elites with a gap, a Shop before the boss — is now a property
## OF the authored paths rather than code, and `test_map_generator.gd` checks
## the shipped paths against those invariants instead of checking a generator.
## That means the designer can change the shape of a run in the sheet without
## a code change, and a path that breaks an invariant fails the build.

## The path is chosen once per run and remembered on the RunState. A run that
## predates 0.114 (or any run whose path was never rolled) picks one the first
## time it asks for options, so an in-flight save keeps working.
static func path_for(db: ContentDB, run: RunState,
		rng: RandomNumberGenerator, recent: Array = []) -> Dictionary:
	var paths := db.all_paths(run.act)
	if paths.is_empty():
		return {}
	if run.path_id != &"":
		for path: Dictionary in paths:
			if StringName(str(path.id)) == run.path_id:
				return path
	# The last two runs' paths are closed (PathPicker, designer 1.26). The bots pass
	# nothing, so they keep drawing from all six.
	var ids: Array = paths.map(func(p: Dictionary) -> String: return str(p.id))
	run.path_id = PathPicker.pick(ids, recent, rng)
	for path: Dictionary in paths:
		if StringName(str(path.id)) == run.path_id:
			return path
	return paths[0]


static func next_options(db: ContentDB, run: RunState,
		rng: RandomNumberGenerator, recent: Array = []) -> Array[Dictionary]:
	var encounter := run.stop()
	var path := path_for(db, run, rng, recent)
	var options: Array[Dictionary] = []
	var types := _types_at(path, encounter)
	var open := open_rooms(db, path, run, encounter)
	for slot in types.size():
		if open.is_empty() or open.has(slot):
			options.append({"type": types[slot], "slot": slot})
	# The Elevator (Act II story): every room of this stop is rewritten.
	if not run.room_override.is_empty() and int(run.room_override.get("stop", 0)) == encounter:
		for option in options:
			option["type"] = StringName(str(run.room_override.type))
	if options.is_empty():
		# No path data at all: the run still has to be playable, so fall back
		# to the two fixed encounters and plain combat in between.
		options.append({"type": _fallback_type(encounter)})
	# The shop counter still drives the "have I been offered a shop" reading
	# other screens use; it is bookkeeping now, not a placement rule.
	for option in options:
		if option.type == &"shop":
			run.shop_offers += 1
	return options


## The pair of types a path offers at `stop` (1-based): the floorplan map draws the
## whole path, not just the stop the player is on (build 1.29).
static func pair_at(path: Dictionary, stop: int) -> Array[StringName]:
	return _types_at(path, stop)


## The path with this id, or an empty one.
static func path_by_id(db: ContentDB, id: StringName) -> Dictionary:
	for act in range(1, RunState.LAST_ACT + 1):
		for path: Dictionary in db.all_paths(act):
			if StringName(str(path.id)) == id:
				return path
	return {}


## The rooms of `stop` a corridor reaches from the room taken at the stop before
## (Act II's floor, build 1.35), as slot indices. Empty means every room is
## open: a path with no graph (Act I), the first stop, or a history that cannot
## say which room was taken.
static func open_rooms(db: ContentDB, path: Dictionary, run: RunState, stop: int) -> Array:
	var graph := db.get_graph(StringName(str(path.get("graph", ""))))
	if graph.is_empty() or stop <= 1:
		return []
	var links: Array = graph.links
	if stop - 2 >= links.size():
		return []
	var taken := room_taken(path, run, stop - 1)
	var row: Array = links[stop - 2]
	if taken < 0 or taken >= row.size():
		return []
	return row[taken]


## The slot taken at `stop` of the current act, or -1. The run records it; an
## older history is read by type, which a stop never repeats.
static func room_taken(path: Dictionary, run: RunState, stop: int) -> int:
	var index := RunState.ACT_LENGTH * (run.act - 1) + stop - 1
	if index < 0 or index >= run.history.size():
		return -1
	if index < run.rooms.size() and run.rooms[index] >= 0:
		return run.rooms[index]
	return _types_at(path, stop).find(run.history[index])


## The encounter types offered at `encounter` (1-based) on `path`.
static func _types_at(path: Dictionary, encounter: int) -> Array[StringName]:
	var out: Array[StringName] = []
	if path.is_empty():
		return out
	var steps: Array = path.get("encounters", [])
	if encounter < 1 or encounter > steps.size():
		return out
	for name in steps[encounter - 1]:
		out.append(StringName(str(name)))
	return out


static func _fallback_type(encounter: int) -> StringName:
	if encounter >= 10:
		return &"boss"
	return &"combat"
