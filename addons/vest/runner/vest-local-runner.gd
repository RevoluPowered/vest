extends "res://addons/vest/runner/vest-base-runner.gd"
class_name VestLocalRunner

var _result_buffer: VestResult.Suite
var log_file: String = ""
var _log_offset: int = 0

## Run a test script
func run_script(script: Script, only_mode: int = Vest.__.ONLY_DEFAULT) -> VestResult.Suite:
	var _result_buffer = VestResult.Suite.new()
	if not script:
		return null

	var test_instance = script.new()
	if not test_instance is VestTest:
		test_instance.free()
		return null
	var test := test_instance as VestTest

	var suite = await test._get_suite()

	var run_only := false
	match only_mode:
		Vest.__.ONLY_DISABLED: run_only = false
		Vest.__.ONLY_AUTO: run_only = suite.has_only()
		Vest.__.ONLY_ENABLED: run_only = true

	await test._begin(test_instance)
	_result_buffer = await _run_suite(_result_buffer, suite, test, run_only)
	await test._finish(test)

	test.free()

	return _result_buffer

## Run test scripts matching glob
## [br][br]
## See [method String.match]
func run_glob(glob: String, only_mode: int = Vest.__.ONLY_DEFAULT) -> VestResult.Suite:
	_result_buffer = VestResult.Suite.new()
	_result_buffer.suite = VestDefs.Suite.new()
	_result_buffer.suite.name = "Glob suite \"%s\"" % [glob]

	# Gather suites
	var suites := [] as Array[VestDefs.Suite]
	var test_instances := [] as Array[VestTest]
	var has_only = false

	for test_file in Vest.glob(glob):
		var test := _load_test(test_file)
		if not test: continue

		var subsuite := await test._get_suite()
		test_instances.append(test)
		suites.append(subsuite)
		has_only = has_only or subsuite.has_only()

	# Figure out only mode
	var run_only := false
	match only_mode:
		Vest.__.ONLY_DISABLED: run_only = false
		Vest.__.ONLY_AUTO: run_only = has_only
		Vest.__.ONLY_ENABLED: run_only = true

	# Run suites
	for i in range(suites.size()):
		var suite_result := VestResult.Suite.new()
		_result_buffer.subsuites.append(suite_result)

		var response := await _run_suite(suite_result, suites[i], test_instances[i], run_only)
		if not response:
			_result_buffer.subsuites.erase(suite_result)

	# Cleanup
	for test in test_instances:
		test.free()

	return _result_buffer

func _load_test(path: String) -> VestTest:
	var script := load(path)
	if not script or not script is Script:
		return null

	var test_instance = (script as Script).new()
	if not test_instance is VestTest:
		return null

	return test_instance as VestTest

func _run_case(case: VestDefs.Case, test_instance: VestTest, run_only: bool, is_parent_only: bool = false) -> VestResult.Case:
	if run_only and not case.is_only and not is_parent_only:
		return null

	_mark_log_position()
	await test_instance._begin(case)
	await case.callback.call()
	await test_instance._finish(case)
	_check_log_for_errors(test_instance)

	on_partial_result.emit(_result_buffer)

	return test_instance._get_result()

func _mark_log_position() -> void:
	if log_file.is_empty():
		return
	var fa := FileAccess.open(log_file, FileAccess.READ)
	if fa:
		fa.seek_end()
		_log_offset = fa.get_position()

func _check_log_for_errors(test_instance: VestTest) -> void:
	if log_file.is_empty():
		return
	var fa := FileAccess.open(log_file, FileAccess.READ)
	if not fa:
		return
	if fa.get_length() <= _log_offset:
		return
	fa.seek(_log_offset)
	var new_content := fa.get_buffer(fa.get_length() - _log_offset).get_string_from_utf8()
	var errors := _parse_gdscript_errors(new_content)
	if not errors.is_empty():
		var msg := "\n".join(errors)
		test_instance.fail("push_error during test:\n" + msg)
		for err in errors:
			print_rich("[color=red]VEST ERROR:[/color] %s — in [b]%s[/b]" % [err, test_instance._result.case.description])

## Parse log content and return only errors with a GDScript backtrace or SCRIPT ERROR.
## Filters out pure engine/renderer errors (null material, RID, etc.) that are
## false positives in headless mode.
static func _parse_gdscript_errors(content: String) -> PackedStringArray:
	var errors: PackedStringArray = []
	var lines := content.split("\n")
	var i := 0
	while i < lines.size():
		var line := lines[i].strip_edges()
		if line.begins_with("SCRIPT ERROR:"):
			errors.append(line)
			i += 1
		elif line.begins_with("ERROR:"):
			# Look ahead: does this error block have a GDScript backtrace?
			var has_backtrace := false
			var j := i + 1
			while j < lines.size():
				var next := lines[j].strip_edges()
				if next.is_empty() or next.begins_with("ERROR:") or next.begins_with("SCRIPT ERROR:") or next.begins_with("WARNING:"):
					break
				if next.contains("GDScript backtrace"):
					has_backtrace = true
					break
				j += 1
			if has_backtrace:
				errors.append(line)
			i = j
		else:
			i += 1
	return errors

func _run_suite(result: VestResult.Suite, suite: VestDefs.Suite, test_instance: VestTest, run_only: bool, is_parent_only: bool = false) -> VestResult.Suite:
	if run_only and not suite.has_only() and not is_parent_only:
		return null

	result.suite = suite

	await test_instance._begin(suite)

	for subsuite in suite.suites:
		var suite_result := VestResult.Suite.new()
		suite_result = await _run_suite(suite_result, subsuite, test_instance, run_only, is_parent_only or suite.is_only)
		if suite_result != null:
			result.subsuites.append(suite_result)

	for case in suite.cases:
		var case_result := await _run_case(case, test_instance, run_only, is_parent_only or suite.is_only)
		if case_result != null:
			result.cases.append(case_result)

	await test_instance._finish(suite)

	return result
