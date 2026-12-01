extends GutTest
## Build 1.33: the body face everywhere is the bold, white-with-a-black-border one the
## ability cards used (designer: swap the basic font in every location).


func _theme() -> Theme:
	return NeonTheme.build(NeonPalette.for_act(&"casino"))


func test_the_default_face_is_the_bold_one() -> void:
	var theme := _theme()
	assert_true(theme.default_font is FontVariation)
	var face := theme.default_font as FontVariation
	assert_eq(int(face.variation_opentype.get(2003265652, 0)), NeonTheme.BODY_WEIGHT)
	assert_eq(NeonTheme.BODY_WEIGHT, 800)


func test_every_body_text_control_gets_the_black_border() -> void:
	var theme := _theme()
	for type_name in NeonTheme.OUTLINED_TYPES:
		assert_eq(theme.get_constant("outline_size", type_name), NeonTheme.OUTLINE_SIZE, type_name)
		assert_eq(theme.get_color("font_outline_color", type_name), NeonTheme.OUTLINE_COLOUR, type_name)


func test_the_display_faces_keep_their_own_look() -> void:
	var theme := _theme()
	assert_eq(theme.get_constant("outline_size", "SubtitleLabel"), 0, "the display face has no black border")
	assert_ne(theme.get_constant("outline_size", "TitleLabel"), NeonTheme.OUTLINE_SIZE, "the script titles keep their glow")


func test_the_ability_card_face_is_the_same_weight() -> void:
	var card := AbilityCard.body_font() as FontVariation
	assert_eq(int(card.variation_opentype.get(2003265652, 0)), NeonTheme.BODY_WEIGHT)
