extends GutTest
## Act II's accordion doors (designer's mock, patch 1.33): parked, quiet and
## thin at the screen edges, twitching shut on Ace every few seconds, unfolding
## across the screen on a ride, stickers squeezed in their folds.


func test_the_doors_park_thin_at_the_edges() -> void:
	assert_almost_eq(ElevatorRules.parked_fraction(false), 0.03, 0.002, "3% a side on a screen")
	assert_almost_eq(ElevatorRules.parked_fraction(true), 0.0174, 0.002, "less on the map")
	assert_lt(ElevatorRules.parked_fraction(true), ElevatorRules.parked_fraction(false))


func test_the_idle_twitch_rests_most_of_the_cycle() -> void:
	for t in [0.0, 0.2, 0.5, 0.69, 0.97, 1.0]:
		assert_almost_eq(ElevatorRules.twitch(t), 0.0, 0.001, "parked at %s" % t)
	assert_almost_eq(ElevatorRules.twitch(0.79), 1.0, 0.001, "fully in at the bump")
	assert_lt(ElevatorRules.twitch(0.82), 1.0, "bounces back off Ace")
	assert_lt(ElevatorRules.twitch(0.91), 0.0, "overshoots outward a hair")


func test_the_twitch_is_continuous() -> void:
	var previous := ElevatorRules.twitch(0.0)
	for i in range(1, 501):
		var value := ElevatorRules.twitch(float(i) / 500.0)
		assert_lt(absf(value - previous), 0.06, "no jump at %d" % i)
		previous = value


func test_the_safety_edge_flashes_amber_only_at_the_bump() -> void:
	assert_almost_eq(ElevatorRules.flash(0.5), 0.0, 0.001)
	assert_almost_eq(ElevatorRules.flash(0.84), 1.0, 0.001)
	assert_almost_eq(ElevatorRules.flash(0.98), 0.0, 0.001)


func test_a_ride_closes_fully_and_opens_back_to_parked() -> void:
	assert_almost_eq(ElevatorRules.closing(0.0), 0.0, 0.001)
	assert_almost_eq(ElevatorRules.closing(1.0), 1.0, 0.001)
	assert_lt(ElevatorRules.closing(0.3), 0.3, "the doors pick up speed")
	assert_almost_eq(ElevatorRules.opening(0.0), 1.0, 0.001)
	assert_almost_eq(ElevatorRules.opening(1.0), 0.0, 0.001)
	assert_lt(ElevatorRules.opening(0.3), 0.7, "and ease out")


func test_the_knock_comes_back_to_shut() -> void:
	assert_almost_eq(ElevatorRules.knock(0.0), 0.0, 0.001)
	assert_gt(ElevatorRules.knock(0.4), 0.0)
	assert_almost_eq(ElevatorRules.knock(1.0), 0.0, 0.001)


func test_the_door_width_runs_from_parked_to_half_the_screen() -> void:
	var parked := ElevatorRules.parked_fraction(false)
	assert_almost_eq(ElevatorRules.door_fraction(parked, 0.0), parked, 0.0001)
	assert_almost_eq(ElevatorRules.door_fraction(parked, 1.0), 0.5, 0.0001, "shut means they meet")


func test_the_ride_is_two_seconds() -> void:
	assert_almost_eq(ElevatorRules.CLOSE_SEC + ElevatorRules.SHUT_SEC + ElevatorRules.OPEN_SEC, 2.05, 0.001)


func test_stickers_are_the_four_suits_plus_the_office_ones() -> void:
	var kinds: Array = []
	for sticker: Dictionary in ElevatorRules.STICKERS:
		kinds.append(sticker.kind)
		assert_true(sticker.side in ["left", "right"])
		# Inside the door's own sheet when it is shut.
		assert_between(float(sticker.x), 0.0, ElevatorRules.SHEET_W - 40.0)
		assert_between(float(sticker.y), 0.0, ElevatorRules.SHEET_H - 40.0)
	for suit in ["spade", "heart", "club", "diamond"]:
		assert_has(kinds, "suit_" + suit)
	assert_has(kinds, "hate_my_job")


func test_the_idle_twitch_comes_every_ten_seconds_and_lasts_five_seconds_of_cycle() -> void:
	assert_eq(ElevatorRules.IDLE_PERIOD, 10.0)
	assert_eq(ElevatorRules.cycle_at(0.0), 0.0)
	assert_eq(ElevatorRules.cycle_at(4.9), 0.0, "quiet for the first five seconds")
	assert_almost_eq(ElevatorRules.cycle_at(7.5), 0.5, 0.001)
	assert_gt(ElevatorRules.twitch(ElevatorRules.cycle_at(8.95)), 0.9, "the bump lands late in the cycle")
	assert_almost_eq(ElevatorRules.cycle_at(10.0), 0.0, 0.001, "and the clock wraps")
