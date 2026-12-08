class_name SlotMachine
extends RefCounted
## The player's slot machine: 3 reels to start (per the design doc),
## upgradeable to MAX_REELS. Reels resolve left to right.

const START_REELS := 3
const MAX_REELS := 6   # doc v0.19 (was 8)

var reels: Array[Reel] = []


func _init() -> void:
	for i in START_REELS:
		reels.append(Reel.new())


## `forced` lands the reels on exactly those symbols (a scripted fight, the
## tutorial) without touching the dice; empty means a real spin.
func spin(rng: RandomNumberGenerator, forced: Array = []) -> SpinResult:
	var symbols: Array[StringName] = []
	if forced.size() == reels.size():
		for symbol in forced:
			symbols.append(StringName(str(symbol)))
		return SpinResult.new(symbols)
	for reel in reels:
		symbols.append(reel.spin(rng))
	return SpinResult.new(symbols)


## Adds a default reel. Returns false when the machine is already at MAX_REELS.
func add_reel() -> bool:
	if reels.size() >= MAX_REELS:
		return false
	reels.append(Reel.new())
	return true


func apply_sticker(reel_index: int, slot_index: int, suit: StringName) -> void:
	reels[reel_index].set_symbol(slot_index, suit)


## Every (reel, slot) a sticker has changed from the reel's own symbol.
func stickered_slots() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for reel_index in reels.size():
		var symbols := reels[reel_index].symbols
		for slot_index in mini(symbols.size(), Reel.DEFAULT_SYMBOLS.size()):
			if symbols[slot_index] != Reel.DEFAULT_SYMBOLS[slot_index]:
				out.append(Vector2i(reel_index, slot_index))
	return out


## The Shredder: one sticker comes off and its slot goes back to the reel's own
## symbol. False when the machine wears none.
func remove_random_sticker(rng: RandomNumberGenerator) -> bool:
	var stickered := stickered_slots()
	if stickered.is_empty():
		return false
	var pick := stickered[rng.randi_range(0, stickered.size() - 1)]
	reels[pick.x].set_symbol(pick.y, Reel.DEFAULT_SYMBOLS[pick.y])
	return true
