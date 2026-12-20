extends GutTest
## Pause menu: the controls page lists every control with a glyph for the pad and the keyboard.


func test_pause_menu_controls_page_lists_every_control() -> void:
	var pm: PauseMenu = load("res://src/ui/pause_menu.tscn").instantiate()
	add_child_autofree(pm)
	pm.open()
	pm._show_page(&"controls")
	var page: Control = pm._pages[&"controls"]
	assert_true(page.visible)
	assert_eq(pm._pad_icons.size(), PauseMenu.CONTROLS.size())
	for icon in pm._pad_icons:
		assert_false(icon.glyph.is_empty())
	pm.close()
