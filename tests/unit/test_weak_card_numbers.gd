extends GutTest
## Double Down under Weak printed 11 twice: its Weak figures are 18 -> 14 and
## 14 -> 11, and the old one-number-at-a-time swap rewrote the 14 it had just
## written. The figures are now replaced in one pass over the original text.

var _db: ContentDB


func before_each() -> void:
	_db = ContentDB.new()
	assert_true(_db.load_all("res://data"), str(_db.errors))


func test_a_figure_that_becomes_another_figures_base_is_not_swapped_twice() -> void:
	var text := AbilityCard._replace_numbers("Deal 14 damage. Cash In: Deal 18 instead.", {14: 11, 18: 14})
	assert_eq(AbilityCard._plain_text(text), "Deal 11 damage. Cash In: Deal 14 instead.")


func test_digits_inside_a_tag_are_left_alone() -> void:
	var text := AbilityCard._replace_numbers("[color=#6ee06e]7[/color] and 7", {7: 5})
	assert_eq(text, "[color=#6ee06e][color=#e06e6e]5[/color][/color] and [color=#e06e6e]5[/color]")


func test_longer_numbers_are_not_cut_up() -> void:
	assert_eq(AbilityCard._plain_text(AbilityCard._replace_numbers("Deal 100 and 10", {10: 7})), "Deal 100 and 7")


func test_double_down_under_weak_shows_two_different_numbers() -> void:
	var sim := CombatSim.new(_db, {"hero": "ace", "abilities": ["double_down"],
		"enemies": ["bouncer"], "seed": 7})
	sim.begin_round()
	sim.hero.apply_status(&"weak", 2)
	var state: AbilityState = sim.abilities[0]
	var previews := {}
	for base: int in AbilityCard.damage_amounts(state.def):
		previews[base] = sim.preview_damage(base, state, true)
	assert_eq(previews[14], 11)
	assert_eq(previews[18], 14)
	var text := AbilityCard._plain_text(AbilityCard._replace_numbers(state.def.description, previews))
	assert_eq(text, "Deal 11 damage. Cash In: Deal 14 instead.")
