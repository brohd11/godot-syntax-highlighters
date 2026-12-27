extends SceneTree
## What our GDScript grammar makes of code.
## Headless: godot --headless --path . --script res://addons/_lib/syntax_highlighters/_export_ignore/test/textmate_gdscript_test.gd

const Tokenizer = preload("res://addons/_lib/syntax_highlighters/src/textmate/tokenizer.gd")
const Registry = preload("res://addons/_lib/syntax_highlighters/src/textmate/registry.gd")
const ScopeMap = preload("res://addons/_lib/syntax_highlighters/src/textmate/scope_map.gd")
const Palette = preload("res://addons/_lib/syntax_highlighters/src/text/palette.gd")

## Code, then text in it with the slot all of it has to have, looked for from left to right. "" is plain.
const CASES = [
	["# a TODO b", "# a ", "comment", "TODO", "warning", " b", "comment"],
	["## doc", "## doc", "doc_comment"],
	["#region x", "#region x", "comment"],
	["x = 1 # y", "x ", "", "1", "number", "# y", "comment"],
	["'#' + \"'\"", "'#'", "string", "+", "symbol", "\"'\"", "string"],
	["\"a\\\"b\\n\" c", "\"a", "string", "\\\"", "symbol", "b", "string", "\\n", "symbol", "\"", "string", "c", ""],
	["r\"\\d\\\" x\" y", "r\"\\d\\\" x\"", "string", "y", ""],
	["&\"a\" ^\"b/c\"", "&\"a\"", "string_name", "^\"b/c\"", "node_path"],
	["\"%s at %.2f, 100% of {x}\"", "%s", "symbol", " at ", "string", "%.2f", "symbol", ", 100% of ", "string", "{x}", "symbol"],
	["$A/B.c", "$A/B", "node_reference", ".", "symbol", "c", "variable"],
	["$\"A b\".x", "$\"A b\"", "node_reference", "x", "variable"],
	["%Name.x = %\"B\"", "%Name", "node_reference", "%\"B\"", "node_reference"],
	["return %Name", "return", "control_flow", "%Name", "node_reference"],
	["a % b %c", "%", "symbol", "b", "", "%", "symbol", "c", ""],
	["(a) %b", "%", "symbol", "b", ""],
	["@export_range(0, 1) var speed: float = .5", "@export_range", "annotation", "0", "number", "var", "keyword", "speed", "variable", "float", "tag", ".5", "number"],
	["@onready var a", "@onready", "annotation", "var", "keyword", "a", "variable"],
	["static var b", "static var", "keyword", "b", "variable"],
	["	var local := x", "var", "keyword", "local", "", ":=", "symbol", "x", ""],
	["const A_B = 0x1F + 0b1_0 + 1e-3 + 1_000.5", "const", "keyword", "A_B", "variable", "0x1F", "number", "0b1_0", "number", "1e-3", "number", "1_000.5", "number"],
	["static func do_it(a: Node2D) -> void:", "static func", "keyword", "do_it", "function_def", "a", "", "Node2D", "user_type", "->", "symbol", "void", "tag"],
	["var f = func(): pass", "func", "keyword", "pass", "control_flow"],
	["class_name MyThing extends Node", "class_name", "keyword", "MyThing", "user_type", "extends", "keyword", "Node", "user_type"],
	["enum Mode { ONE, TWO }", "enum", "keyword", "Mode", "user_type", "{", "symbol", "ONE", ""],
	["signal done(a)", "signal", "keyword", "done", "variable"],
	["if a and not b in c:", "if", "control_flow", "a", "", "and", "keyword", "not", "keyword", "in", "keyword"],
	["x.match(\"a\")", "match", "function"],
	["self.a.b(c)", "self", "keyword", "a", "variable", "b", "function", "c", ""],
	["print(foo(1))", "print", "global_function", "foo", "function"],
	["x.print()", "print", "function"],
	["Vector2(1, 2).x", "Vector2", "tag", "x", "variable"],
	["Outer.Inner.VALUE", "Outer", "user_type", "Inner", "user_type", "VALUE", "variable"],
	["await preload(\"x\")", "await", "keyword", "preload", "global_function"],
	["a1 = true if PI else null", "a1", "", "true", "keyword", "if", "control_flow", "PI", "keyword", "null", "keyword"],
	["iffy = format", "iffy", "", "format", ""],
]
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


static func _run() -> void:
	var grammar := Registry.with_builtin().for_extension("gd")
	var map := ScopeMap.new()
	var tokenizer := Tokenizer.create(grammar.data, grammar.externals, map.slot_ids())
	var names := map.slot_names()

	for case:Array in CASES:
		var code:String = case[0]
		var slots := slots_of(tokenizer, names, code, Tokenizer.STATE_ROOT)
		same(tokenizer.end_state, Tokenizer.STATE_ROOT, "nothing stays open after: " + code)
		var from := 0
		for i in range(1, case.size(), 2):
			var at := code.find(case[i], from)
			check(at != -1, "test text not in the code: %s, %s" % [code, case[i]])
			from = at + case[i].length()
			var got := {}
			for column in range(at, from):
				if code[column] != " ":
					got[slots[column]] = true
			same(got.keys(), [case[i + 1]], "%s  ->  %s" % [code, case[i]])

	var state := Tokenizer.STATE_ROOT
	for line in [['var a = """x', "string"], ["# not a comment", "string"], ['" "" \\"""', "string"], ['y""" + b', ""]]:
		var slots := slots_of(tokenizer, names, line[0], state)
		state = tokenizer.end_state
		same(slots[-1], line[1], "triple string over lines: " + line[0])
	same(tokenizer.warnings, PackedStringArray(), "nothing in the grammar is skipped")

	var palette := Palette.new()
	for name in names:
		check(name == ScopeMap.INHERIT or palette.get(name) is Color, "the palette has a color for: " + name)
	output.append("TextMate GDScript grammar: %d checks, %d failures" % [checks, failures])


## The slot name of every column.
static func slots_of(tokenizer:Tokenizer, names:PackedStringArray, code:String, state:int) -> PackedStringArray:
	var spans := tokenizer.tokenize_line(code, state, false)
	var out := PackedStringArray()
	for i in range(0, spans.size(), 2):
		var end:int = spans[i + 2] if i + 2 < spans.size() else code.length()
		for column in range(spans[i], end):
			out.append(names[spans[i + 1]])
	return out
