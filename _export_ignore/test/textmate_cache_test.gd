extends SceneTree
## Colors after edits have to be those of a fresh highlighter, without going over the whole text again.
## Headless: godot --headless --path . --script res://addons/_lib/syntax_highlighters/_export_ignore/test/textmate_cache_test.gd

const Highlighter = preload("res://addons/_lib/syntax_highlighters/src/textmate/textmate_syntax_highlighter.gd")
const Logic = Highlighter.Logic
const Registry = preload("res://addons/_lib/syntax_highlighters/src/textmate/registry.gd")
const Palette = Highlighter.Palette
static var checks := 0
static var failures := 0
static var output:Array[String] = []


# quit() lives only here so run_tests() is safe to call from the editor console.
func _initialize() -> void:
	_run_headless.call_deferred()


func _run_headless() -> void:
	var res = run_tests()
	print("
".join(res.output))
	quit(0 if res.result == 0 else 1)


## Returns {result: failure count, output: report lines}.
static func run_tests() -> Dictionary:
	checks = 0
	failures = 0
	output = []
	_run()
	return {"result": failures, "output": output}


static func check(condition:bool, label:String) -> void:
	checks += 1
	if not condition:
		failures += 1
		output.append("FAIL: " + label)


static func same(actual:Variant, expected:Variant, label:String) -> void:
	check(actual == expected, "%s
    expected: %s
    actual:   %s" % [label, expected, actual])


static func make(edit:TextEdit) -> Logic:
	var logic := Logic.new()
	logic.grammar = Registry.with_builtin().for_extension("gd")
	logic.setup(edit, Palette.new())
	return logic


static func colors(logic:Logic, line:int) -> Dictionary:
	return logic.get_line_highlighting(line)


static func _run() -> void:
	_run_basics()
	_run_reuse()
	_run_random()
	_run_highlighter()
	output.append("TextMate line states: %d checks, %d failures" % [checks, failures])


static func _run_basics() -> void:
	var palette := Palette.new()
	var edit := TextEdit.new()
	edit.text = "a\nb\nc"
	var logic := make(edit)
	check(colors(logic, 2).is_empty(), "plain text is left to the control")
	edit.set_line(0, '"""')
	same(colors(logic, 2), {0: {"color": palette.string}}, "opening a string recolors the lines below")
	edit.insert_text('"""\n', 1, 0)
	check(colors(logic, 3).is_empty(), "closing it restores them")
	edit.text = '"""\nx'
	same(colors(logic, 1), {0: {"color": palette.string}}, "replacing the whole text")

	var long := "1".repeat(logic.max_line_length + 1)
	edit.text = '"""\n' + long + "\nx"
	check(colors(logic, 1).is_empty(), "a very long line stays plain")
	same(colors(logic, 2), {0: {"color": palette.string}}, "and passes the state on")

	logic.scope_map.slots["string"] = "number"
	logic.scope_map = logic.scope_map
	same(colors(logic, 2), {0: {"color": palette.number}}, "changed scope map")
	logic.grammar = null
	check(colors(logic, 2).is_empty(), "no grammar")
	edit.free()


## Lines gone over, counted on the GDScript tokenizer.
static func _run_reuse() -> void:
	var lines := PackedStringArray()
	for i in 500:
		lines.append('var a%d = """%d' % [i, i] if i % 2 == 0 else 'x""" + 1')
	var edit := TextEdit.new()
	edit.text = "\n".join(lines)
	var logic := make(edit)
	if logic._tokenizer.is_native():
		edit.free()
		return
	var cost := func(line:int) -> int:
		var before := logic._tokenizer._stamp
		colors(logic, line)
		return logic._tokenizer._stamp - before
	check(cost.call(499) >= 500, "the first look at the end goes over everything")
	same(cost.call(499), 1, "the second does not")
	edit.insert_text("b", 2, 0)
	check(cost.call(499) <= 3, "typing at the top")
	edit.insert_text("\n\n\n", 2, 0)
	check(cost.call(502) <= 6, "new lines at the top")
	edit.remove_text(2, 0, 5, 0)
	check(cost.call(499) <= 3, "removing them")
	edit.insert_text('"""', 0, 0)
	colors(logic, 5)
	edit.remove_text(0, 0, 0, 3)
	check(cost.call(499) <= 8, "opening a string and closing it again")
	edit.free()


static func _run_random() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pieces := ['"""', "'''", '"', "x", "\n", "\n\n", '\n"""\n', "# c\n", "func a():\n\tpass\n", " ", "$A/B", "\\"]
	var edit := TextEdit.new()
	var other := TextEdit.new()
	var fresh := make(other)
	for trial in 25:
		var start := PackedStringArray()
		for i in 40:
			start.append(pieces[rng.randi() % pieces.size()])
		edit.text = "".join(start)
		var logic := make(edit)
		var wrong := ""
		for step in 60:
			var line := rng.randi() % edit.get_line_count()
			var column := rng.randi() % (edit.get_line(line).length() + 1)
			var what := rng.randi() % 7
			match what:
				0, 1, 2:
					edit.insert_text(pieces[rng.randi() % pieces.size()], line, column)
				3:
					var to := mini(line + rng.randi() % 4, edit.get_line_count() - 1)
					var end := edit.get_line(to).length()
					edit.remove_text(line, column, to, end)
				4:
					edit.set_line(line, pieces[rng.randi() % pieces.size()].replace("\n", ""))
				5:
					edit.insert_line_at(line, '"""')
				6:
					if edit.get_line_count() > 2:
						edit.remove_line_at(line)
			if rng.randi() % 5 == 0:
				edit.undo()
			# Mostly some lines, so that states get out of step where they can.
			other.text = edit.text
			fresh.clear_cache()
			var looks:Array = range(edit.get_line_count()) if step % 10 == 9 else []
			for look in rng.randi() % 3:
				looks.append(rng.randi() % edit.get_line_count())
			if rng.randi() % 3 == 0:
				looks.append(edit.get_line_count() - 1)
			for at:int in looks:
				if colors(logic, at) != colors(fresh, at) and wrong.is_empty():
					wrong = "step %d (%d), line %d of %s" % [step, what, at, edit.text.c_escape()]
		check(wrong.is_empty(), "random edits, trial %d: %s" % [trial, wrong])
	edit.free()
	other.free()


static func _run_highlighter() -> void:
	var edit := TextEdit.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(edit)
	edit.text = "# hi\nfunc a():"
	var highlighter := Highlighter.new()
	edit.syntax_highlighter = highlighter
	check(highlighter.get_line_syntax_highlighting(0).is_empty(), "highlighter without a grammar")
	highlighter.grammar = Registry.with_builtin().for_extension("gd")
	same(highlighter.get_line_syntax_highlighting(0), {0: {"color": highlighter.palette.comment}}, "highlighter with one")
	var palette := Palette.new()
	palette.comment = Color.RED
	highlighter.palette = palette
	same(highlighter.get_line_syntax_highlighting(0), {0: {"color": Color.RED}}, "changed palette")
	edit.set_line(0, '"""')
	same(highlighter.get_line_syntax_highlighting(1), {0: {"color": palette.string}}, "edits reach it")
	same(highlighter.get_warnings().size(), 0, "nothing in our grammar is skipped")
	edit.free()
