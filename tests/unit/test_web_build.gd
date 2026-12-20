extends GutTest
## Choices that only apply to the web build (Compatibility renderer, in a browser).

const InputSetupScript := preload("res://src/core/input_setup.gd")
const SettingsScript := preload("res://src/core/settings.gd")


func test_web_sneak_avoids_ctrl() -> void:
	# Ctrl+W closes a browser tab, and W is "move forward".
	assert_does_not_have(InputSetupScript.sneak_keys(true), KEY_CTRL)
	assert_has(InputSetupScript.sneak_keys(true), KEY_C)


func test_desktop_sneak_keeps_ctrl_first() -> void:
	assert_eq(InputSetupScript.sneak_keys(false), [KEY_CTRL, KEY_C])


func test_web_pause_has_a_key_the_browser_does_not_take() -> void:
	var keys := InputSetupScript.pause_keys(true)
	assert_eq(keys[0], KEY_P, "the first key is the one a glyph would show")
	assert_has(keys, KEY_ESCAPE)


func test_desktop_pause_is_unchanged() -> void:
	assert_eq(InputSetupScript.pause_keys(false), [KEY_ESCAPE])


func test_msaa_is_4x_at_1080p() -> void:
	assert_eq(SettingsScript.compatibility_msaa(Vector2i(1920, 1080), 1.0), Viewport.MSAA_4X)


func test_msaa_drops_to_2x_on_large_canvases() -> void:
	assert_eq(SettingsScript.compatibility_msaa(Vector2i(2940, 1604), 1.0), Viewport.MSAA_2X)
	assert_eq(SettingsScript.compatibility_msaa(Vector2i(3840, 2160), 1.0), Viewport.MSAA_2X)


func test_msaa_counts_the_render_scale() -> void:
	# 4K at half scale renders 1080p's worth of pixels.
	assert_eq(SettingsScript.compatibility_msaa(Vector2i(3840, 2160), 0.5), Viewport.MSAA_4X)


func test_web_export_preset_suits_github_pages() -> void:
	var cfg := ConfigFile.new()
	assert_eq(cfg.load("res://export_presets.cfg"), OK)
	assert_eq(cfg.get_value("preset.0", "platform"), "Web")
	# GitHub Pages cannot send the cross-origin isolation headers a threaded build needs.
	assert_false(cfg.get_value("preset.0.options", "variant/thread_support"))
	assert_true(FileAccess.file_exists(cfg.get_value("preset.0.options", "html/custom_html_shell")))
