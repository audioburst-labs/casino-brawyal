extends ScreenBase
## Run over. Show a summary and return to the menu.


func _ready() -> void:
	build_screen("THE HOUSE WINS", "res://assets/backgrounds/bg_main_menu.png")
	_title_label.theme_type_variation = &"BannerLabel"
	var where := "encounter %d of 10" % Game.run.current_stop()
	if Game.run.act >= 2:
		where = "Act %d, %s" % [Game.run.act, where]
	add_info_label("Ace fell at %s.\nCoins gathered: %d\nSeed: %d" % [
		where, Game.run.coins, Game.run.seed_value], 26)
	add_continue_button("Return to Menu",
		func() -> void: Game.goto_screen("res://scenes/screens/main_menu.tscn"))
