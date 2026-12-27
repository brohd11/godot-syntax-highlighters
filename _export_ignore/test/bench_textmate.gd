extends SceneTree
## Times the TextMate highlighter on 2,000 lines, with this package's script for the same format next
## to it where there is one. Not a test, so not named like one.
##     godot --headless --path . --script res://addons/_lib/syntax_highlighters/_export_ignore/test/bench_textmate.gd [-- <grammar.json> <file> [<grammar.json> <file> ...]]
## Without arguments it runs our GDScript grammar on our own code.

const Logic = preload("res://addons/_lib/syntax_highlighters/src/textmate/textmate_logic.gd")
const Registry = preload("res://addons/_lib/syntax_highlighters/src/textmate/registry.gd")
const Dispatcher = preload("res://addons/_lib/syntax_highlighters/src/text/dispatcher.gd")
const Palette = preload("res://addons/_lib/syntax_highlighters/src/text/palette.gd")

const SAMPLE = "res://addons/_lib/syntax_highlighters/src/textmate/tokenizer.gd"
const LINES = 2000
const VIEW = 50


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		args = [Registry.GDSCRIPT_GRAMMAR, SAMPLE]
	print("%-24s %-10s %10s %14s %14s %12s" % ["file", "by", "us/line", "50 lines (ms)", "to end (ms)", "edit (ms)"])
	for i in range(0, args.size() - 1, 2):
		_bench(args[i], args[i + 1])
	quit()


func _bench(grammar_path:String, path:String) -> void:
	var source := FileAccess.get_file_as_string(path).split("\n")
	var lines := PackedStringArray()
	while lines.size() < LINES:
		lines.append_array(source)
	lines.resize(LINES)
	var edit := TextEdit.new()
	edit.text = "\n".join(lines)

	var logic := Logic.new()
	logic.grammar = Registry.new().add_file(grammar_path)
	_measure(path.get_file(), "native" if logic._tokenizer.is_native() else "textmate", logic, edit)
	var script = Dispatcher.get_highlighter(path)
	if script != null:
		_measure(path.get_file(), "script", script, edit)
	edit.free()


func _measure(file:String, by:String, logic, edit:TextEdit) -> void:
	logic.setup(edit, Palette.new())
	var first := _view(logic, 0)
	logic.clear_cache()
	var to_end := _view(logic, LINES - VIEW)
	logic.clear_cache()
	var start := Time.get_ticks_usec()
	for line in LINES:
		logic.get_line_highlighting(line)
	var all := Time.get_ticks_usec() - start
	# The end is in view while a line at the top changes.
	edit.insert_text(" ", 1, 0)
	var after_edit := _view(logic, LINES - VIEW)
	edit.remove_text(1, 0, 1, 1)
	print("%-24s %-10s %10.1f %14.2f %14.1f %12.2f" % [file.left(24), by, float(all) / LINES, first, to_end, after_edit])


## Milliseconds for the lines of one screen.
func _view(logic, from:int) -> float:
	var start := Time.get_ticks_usec()
	for line in range(from, from + VIEW):
		logic.get_line_highlighting(line)
	return (Time.get_ticks_usec() - start) / 1000.0
