@tool
extends PanelContainer

## Persistent status indicator that auto-runs tests after script reloads.
## Shows pass/fail count in the bottom-right corner of the editor.

const DEBOUNCE_SEC := 20.0

var _timer: Timer
var _label: Label
var _icon: TextureRect
var _running := false

func _ready() -> void:
	z_index = 100

	# Dark semi-transparent background
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.15, 0.15, 0.15, 0.9)
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	add_theme_stylebox_override("panel", style)

	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = DEBOUNCE_SEC
	_timer.timeout.connect(_on_timer_timeout)
	add_child(_timer)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)

	_icon = TextureRect.new()
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(16, 16)
	hbox.add_child(_icon)

	_label = Label.new()
	_label.text = "tests: --"
	hbox.add_child(_label)

	var run_btn := Button.new()
	run_btn.text = "Run Now"
	run_btn.flat = true
	run_btn.pressed.connect(_on_run_now_pressed)
	hbox.add_child(run_btn)

	add_child(hbox)


func handle_resource_saved(resource: Resource) -> void:
	if not resource is Script:
		return
	_timer.start(DEBOUNCE_SEC)


func _on_run_now_pressed() -> void:
	_timer.stop()
	if not _running:
		_run_tests()


func _on_timer_timeout() -> void:
	if _running:
		return
	_run_tests()


func _run_tests() -> void:
	_running = true
	_label.text = "running..."
	_label.remove_theme_color_override("font_color")
	_icon.texture = null

	var runner := VestDaemonRunner.new()
	var glob_pattern: String = Vest.__.LocalSettings.test_glob
	if glob_pattern.is_empty() or glob_pattern == "res://*.test.gd":
		glob_pattern = "res://addons/map_generator/test/*.test.gd"

	var results: VestResult.Suite = await runner.run_glob(glob_pattern)
	_running = false

	if results == null:
		_label.text = "ERR"
		_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.0))
		return

	var passed := _count_recursive(results, VestResult.TEST_PASS)
	var failed := _count_recursive(results, VestResult.TEST_FAIL)
	var total := results.size()

	_label.text = "%d/%d" % [passed, total]

	if failed > 0:
		_icon.texture = Vest.Icons.result_fail
		_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	else:
		_icon.texture = Vest.Icons.result_pass
		_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3))


## Recursively count all cases with a given status across the entire suite tree.
static func _count_recursive(suite: VestResult.Suite, status: int) -> int:
	var count := 0
	for c: VestResult.Case in suite.cases:
		if c.status == status:
			count += 1
	for s: VestResult.Suite in suite.subsuites:
		count += _count_recursive(s, status)
	return count
